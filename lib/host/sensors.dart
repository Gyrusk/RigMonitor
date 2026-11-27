import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../shared/snapshot.dart';
import 'lhm.dart';

/// Health of each sensor source, shown on the PC so people know what is live.
class SourceState {
  const SourceState({
    this.windows = false,
    this.nvidia = false,
    this.lhm = false,
  });
  final bool windows;
  final bool nvidia;
  final bool lhm;
}

/// Parses one CSV row from
/// `nvidia-smi --query-gpu=<_nvidiaFields> --format=csv,noheader,nounits`.
GpuReading? parseNvidiaRow(String line) {
  final cells = line.split(',').map((cell) => cell.trim()).toList();
  if (cells.length < 10 || cells[0].isEmpty) return null;
  double? n(int i) {
    final value = double.tryParse(cells[i]);
    return value != null && value.isFinite ? value : null;
  }

  return GpuReading(
    name: cells[0],
    tempC: n(1),
    load: n(2),
    clockMhz: n(3),
    memClockMhz: n(4),
    fanPercent: n(5),
    vramUsedMb: n(6),
    vramTotalMb: n(7),
    powerW: n(8),
    powerLimitW: n(9),
  );
}

const _nvidiaFields =
    'name,temperature.gpu,utilization.gpu,clocks.gr,clocks.mem,fan.speed,'
    'memory.used,memory.total,power.draw,power.limit';

/// Samples all sources once per second and merges them into [RigSnapshot]s.
class SensorHub {
  SensorHub({required this.hostName});

  final String hostName;
  static const _native = MethodChannel('rigmon/sensors');
  final _lhm = LhmClient();
  final _snapshots = StreamController<RigSnapshot>.broadcast();
  final sources = ValueNotifier<SourceState>(const SourceState());
  final latest = ValueNotifier<RigSnapshot?>(null);

  Timer? _timer;
  Process? _nvidia;
  StreamSubscription<String>? _nvidiaLines;
  GpuReading? _gpu;
  DateTime? _gpuAt;
  LhmReadings? _lhmReadings;
  DateTime _nextLhm = DateTime.fromMillisecondsSinceEpoch(0);
  int _lhmMisses = 0;
  String? _cpuName;
  ({int inBytes, int outBytes, DateTime at})? _lastNet;
  bool _disposed = false;
  int _nvidiaRestarts = 0;

  Stream<RigSnapshot> get snapshots => _snapshots.stream;

  Future<void> start() async {
    try {
      _cpuName = await _native.invokeMethod<String>('cpuName');
    } catch (_) {}
    unawaited(_startNvidia());
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  Future<void> _startNvidia() async {
    if (_disposed) return;
    try {
      final process = await Process.start('nvidia-smi', [
        '--query-gpu=$_nvidiaFields',
        '--format=csv,noheader,nounits',
        '-lms',
        '1000',
      ]);
      _nvidia = process;
      unawaited(process.stderr.drain<void>());
      _nvidiaLines = process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
            final reading = parseNvidiaRow(line);
            if (reading != null) {
              _gpu = reading;
              _gpuAt = DateTime.now();
              _nvidiaRestarts = 0;
            }
          });
      await process.exitCode;
    } catch (_) {
      // nvidia-smi missing: no NVIDIA driver. Other sources still work.
    }
    _nvidia = null;
    if (_disposed) return;
    // Back off: 2 s, 4 s … up to a minute between restarts.
    _nvidiaRestarts++;
    final wait = Duration(seconds: (1 << _nvidiaRestarts.clamp(1, 6)));
    await Future<void>.delayed(wait);
    unawaited(_startNvidia());
  }

  Future<void> _tick() async {
    if (_disposed) return;
    final now = DateTime.now();
    Map<Object?, Object?>? native;
    try {
      native = await _native.invokeMethod<Map<Object?, Object?>>('sample');
    } catch (_) {}

    if (!now.isBefore(_nextLhm)) {
      final readings = await _lhm.read();
      if (readings == null || readings.isEmpty) {
        _lhmMisses++;
        _lhmReadings = null;
        // Check again every few seconds once it stops answering.
        _nextLhm = now.add(Duration(seconds: _lhmMisses > 2 ? 5 : 1));
      } else {
        _lhmMisses = 0;
        _lhmReadings = readings;
        _nextLhm = now;
      }
    }

    double? d(String key) => (native?[key] as num?)?.toDouble();
    double? down, up;
    final inBytes = (native?['netIn'] as num?)?.toInt();
    final outBytes = (native?['netOut'] as num?)?.toInt();
    if (inBytes != null && outBytes != null) {
      final last = _lastNet;
      if (last != null) {
        final seconds = now.difference(last.at).inMicroseconds / 1e6;
        if (seconds > 0.2) {
          down = ((inBytes - last.inBytes) / seconds).clamp(0, 1e11).toDouble();
          up = ((outBytes - last.outBytes) / seconds).clamp(0, 1e11).toDouble();
        }
      }
      _lastNet = (inBytes: inBytes, outBytes: outBytes, at: now);
    }

    final gpuFresh =
        _gpuAt != null && now.difference(_gpuAt!) < const Duration(seconds: 5);
    final lhm = _lhmReadings;
    var gpu = gpuFresh ? _gpu! : const GpuReading();
    if (lhm != null) {
      gpu = gpu.copyWith(
        tempC: gpu.tempC ?? lhm.gpuTempC,
        hotspotC: lhm.gpuHotspotC,
        fanPercent: gpu.fanPercent ?? lhm.gpuFanPercent,
      );
    }
    final cores = [
      for (final c in (native?['coreLoads'] as List?) ?? const [])
        (c as num).toDouble(),
    ];

    final snapshot = RigSnapshot(
      at: now,
      host: hostName,
      cpu: CpuReading(
        name: _cpuName,
        tempC: lhm?.cpuTempC,
        load: d('cpuLoad'),
        clockMhz: d('cpuClockMhz'),
        powerW: lhm?.cpuPowerW,
        coreLoads: cores,
      ),
      gpu: gpu,
      ramUsedMb: d('ramUsedMb'),
      ramTotalMb: d('ramTotalMb'),
      netDownBps: down,
      netUpBps: up,
      fans: lhm?.fans ?? const [],
      sources: {
        if (native != null) 'windows',
        if (gpuFresh) 'nvidia',
        if (lhm != null) 'lhm',
      },
    );
    sources.value = SourceState(
      windows: native != null,
      nvidia: gpuFresh,
      lhm: lhm != null,
    );
    latest.value = snapshot;
    if (!_snapshots.isClosed) _snapshots.add(snapshot);
  }

  Future<void> dispose() async {
    _disposed = true;
    _timer?.cancel();
    await _nvidiaLines?.cancel();
    _nvidia?.kill();
    _lhm.close();
    await _snapshots.close();
  }
}

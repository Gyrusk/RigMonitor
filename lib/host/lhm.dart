import 'dart:convert';
import 'dart:io';

import '../shared/snapshot.dart';

/// Readings taken from LibreHardwareMonitor's `/data.json` sensor tree.
class LhmReadings {
  const LhmReadings({
    this.cpuTempC,
    this.cpuPowerW,
    this.gpuTempC,
    this.gpuHotspotC,
    this.gpuFanPercent,
    this.fans = const [],
  });

  final double? cpuTempC;
  final double? cpuPowerW;
  final double? gpuTempC;
  final double? gpuHotspotC;
  final double? gpuFanPercent;
  final List<FanReading> fans;

  bool get isEmpty =>
      cpuTempC == null &&
      cpuPowerW == null &&
      gpuTempC == null &&
      gpuHotspotC == null &&
      fans.isEmpty;

  /// Walks the node tree. Sensor leaves carry `SensorId` such as
  /// `/amdcpu/0/temperature/2` and a `Value` like `"61.4 °C"`.
  static LhmReadings parse(Object? root) {
    final sensors = <_Sensor>[];
    void walk(Object? node) {
      if (node is! Map) return;
      final id = node['SensorId'];
      if (id is String) {
        final value =
            _number(node['RawValue']) ?? _number(node['Value']);
        if (value != null) {
          sensors.add(
            _Sensor(
              id.toLowerCase(),
              (node['Text'] as String? ?? '').trim(),
              (node['Type'] as String? ?? _typeFromId(id)).toLowerCase(),
              value,
            ),
          );
        }
      }
      final children = node['Children'];
      if (children is List) children.forEach(walk);
    }

    walk(root);
    bool cpu(_Sensor s) =>
        s.id.contains('cpu/') && !s.id.contains('gpu');
    bool gpu(_Sensor s) => s.id.startsWith('/gpu');

    final cpuTemps = sensors
        .where((s) => cpu(s) && s.type == 'temperature')
        .toList();
    final gpuTemps = sensors
        .where((s) => gpu(s) && s.type == 'temperature')
        .toList();
    final fans = <FanReading>[
      for (final s in sensors.where(
        (s) => s.type == 'fan' && s.value > 0 && s.value < 20000,
      ))
        FanReading(s.text.isEmpty ? 'Fan' : s.text, rpm: s.value),
    ];

    return LhmReadings(
      cpuTempC: _pick(cpuTemps, const [
        'package',
        'tctl/tdie',
        'tdie',
        'tctl',
        'core max',
        'core average',
        'ccd1',
      ])?.value,
      cpuPowerW: _pick(
        sensors.where((s) => cpu(s) && s.type == 'power').toList(),
        const ['package', 'cpu cores', 'core'],
      )?.value,
      gpuTempC: _pick(gpuTemps, const ['gpu core', 'core', 'edge'])?.value,
      gpuHotspotC: _pick(gpuTemps, const ['hot spot', 'hotspot'],
          fallback: false)?.value,
      gpuFanPercent: _pick(
        sensors.where((s) => gpu(s) && s.type == 'control').toList(),
        const ['fan'],
      )?.value,
      fans: fans,
    );
  }

  static _Sensor? _pick(
    List<_Sensor> sensors,
    List<String> preferred, {
    bool fallback = true,
  }) {
    for (final want in preferred) {
      for (final s in sensors) {
        if (s.text.toLowerCase().contains(want)) return s;
      }
    }
    return fallback && sensors.isNotEmpty ? sensors.first : null;
  }

  static String _typeFromId(String id) {
    final parts = id.split('/');
    return parts.length >= 2 ? parts[parts.length - 2] : '';
  }

  static double? _number(Object? value) {
    if (value is num) return value.toDouble();
    if (value is! String) return null;
    final match = RegExp(r'-?\d+(?:[.,]\d+)?').firstMatch(value);
    if (match == null) return null;
    final parsed = double.tryParse(match.group(0)!.replaceAll(',', '.'));
    return parsed != null && parsed.isFinite ? parsed : null;
  }
}

class _Sensor {
  const _Sensor(this.id, this.text, this.type, this.value);
  final String id;
  final String text;
  final String type;
  final double value;
}

/// Polls LibreHardwareMonitor's web server on this PC only.
class LhmClient {
  LhmClient({this.port = 8085});
  final int port;
  final _client = HttpClient()
    ..connectionTimeout = const Duration(milliseconds: 600)
    ..findProxy = ((_) => 'DIRECT');

  Future<LhmReadings?> read() async {
    try {
      final request = await _client
          .getUrl(Uri.parse('http://127.0.0.1:$port/data.json'))
          .timeout(const Duration(milliseconds: 800));
      final response = await request.close().timeout(
        const Duration(milliseconds: 800),
      );
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        return null;
      }
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 1));
      if (text.length > 4 * 1024 * 1024) return null;
      return LhmReadings.parse(jsonDecode(text));
    } catch (_) {
      return null;
    }
  }

  void close() => _client.close(force: true);
}

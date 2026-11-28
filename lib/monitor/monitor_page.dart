import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/instruments.dart';
import '../shared/snapshot.dart';
import '../shared/theme.dart';
import 'alerts.dart';
import 'monitor_client.dart';
import 'settings_page.dart';

const _screen = MethodChannel('rigmon/screen');

class MonitorPage extends StatefulWidget {
  const MonitorPage({super.key, required this.client, required this.onForgotten});
  final MonitorClient client;
  final VoidCallback onForgotten;

  @override
  State<MonitorPage> createState() => _MonitorPageState();
}

class _MonitorPageState extends State<MonitorPage> with WidgetsBindingObserver {
  late final StreamSubscription<RigSnapshot> _sub;
  RigSnapshot? _last;
  final _history = <HistoryPoint>[];
  List<HistoryPoint> _historyView = const [];
  final _cpuAlarm = ThresholdAlarm();
  final _gpuAlarm = ThresholdAlarm();
  double? _cpuPeak;
  double? _gpuPeak;

  MonitorClient get client => widget.client;
  AlertSettings get alerts => client.store.alerts;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sub = client.snapshots.listen(_onSample);
    client.state.addListener(_onState);
    unawaited(client.run());
    _keepScreenOn(true);
    _applyDisplay();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(client.run());
      _keepScreenOn(true);
      _applyDisplay();
    }
  }

  /// Landscape lock goes full screen like an instrument panel.
  void _applyDisplay() {
    if (alerts.landscape) {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      SystemChrome.setPreferredOrientations(const []);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  void _keepScreenOn(bool on) {
    _screen.invokeMethod<void>('keepOn', on).catchError((Object _) {});
  }

  void _onState() {
    if (client.state.value == LinkState.revoked) widget.onForgotten();
    if (mounted) setState(() {});
  }

  void _onSample(RigSnapshot s) {
    final now = DateTime.now();
    _history.add(HistoryPoint(now, s.cpu.tempC, s.gpu.tempC));
    final cutoff = now.subtract(const Duration(seconds: 130));
    while (_history.isNotEmpty && _history.first.at.isBefore(cutoff)) {
      _history.removeAt(0);
    }
    if (s.cpu.tempC != null) _cpuPeak = math.max(_cpuPeak ?? 0, s.cpu.tempC!);
    if (s.gpu.tempC != null) _gpuPeak = math.max(_gpuPeak ?? 0, s.gpu.tempC!);
    if (alerts.enabled) {
      final tripped = _cpuAlarm.update(s.cpu.tempC, alerts.cpuC) | _gpuAlarm.update(s.gpu.tempC, alerts.gpuC);
      if (tripped) {
        HapticFeedback.heavyImpact();
        Future<void>.delayed(const Duration(milliseconds: 180), HapticFeedback.heavyImpact);
      }
    } else {
      _cpuAlarm.reset();
      _gpuAlarm.reset();
    }
    setState(() {
      _last = s;
      _historyView = List.unmodifiable(_history);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    client.state.removeListener(_onState);
    _sub.cancel();
    _keepScreenOn(false);
    SystemChrome.setPreferredOrientations(const []);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  Future<void> _openSettings() async {
    final forgotten = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => SettingsPage(client: client)),
    );
    if (forgotten == true) {
      widget.onForgotten();
      return;
    }
    _cpuAlarm.reset();
    _gpuAlarm.reset();
    _applyDisplay();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = _last;
    final alarm = [
      if (_gpuAlarm.active && s?.gpu.tempC != null) 'GPU',
      if (_cpuAlarm.active && s?.cpu.tempC != null) 'CPU',
    ];
    final header = _Header(
      name: s?.host ?? client.store.host?.name ?? 'PC',
      state: client.state.value,
      endpoint: client.store.host?.endpoint,
      noCpuSensor: s != null && !s.sources.contains('lhm'),
      alarm: alarm,
      onSettings: _openSettings,
    );
    final cpu = _Component(
      readout: (size) => TempReadout(label: 'CPU', value: s?.cpu.tempC, limit: alerts.cpuC, peak: _cpuPeak, size: size),
      rows: _cpuRows(s),
    );
    final gpu = _Component(
      readout: (size) => TempReadout(label: 'GPU', value: s?.gpu.tempC, limit: alerts.gpuC, peak: _gpuPeak, size: size),
      rows: _gpuRows(s),
    );
    final side = _Side(
      snapshot: s,
      state: client.state.value,
      history: _historyView,
      alerts: alerts,
    );

    return Scaffold(
      body: Stack(
        children: [
          // Landscape draws under the punch-hole, edge to edge.
          SafeArea(
            left: !alerts.landscape,
            right: !alerts.landscape,
            child: LayoutBuilder(
              builder: (context, box) {
                final landscape = box.maxWidth > box.maxHeight * 1.15;
                if (landscape) {
                  return Padding(
                    // The window covers the punch-hole; only a slim margin
                    // keeps text off the panel's rounded edge.
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        header,
                        const SizedBox(height: 14),
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(flex: 5, child: cpu),
                              const SizedBox(width: 40),
                              Expanded(flex: 5, child: gpu),
                              const SizedBox(width: 40),
                              Expanded(flex: 6, child: side),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        _Footer(snapshot: s),
                      ],
                    ),
                  );
                }
                return ListView(
                  padding: const EdgeInsets.fromLTRB(22, 6, 22, 28),
                  children: [
                    header,
                    const SizedBox(height: 22),
                    SizedBox(
                      height: math.min(380, box.maxWidth * 0.95),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: cpu),
                          const SizedBox(width: 28),
                          Expanded(child: gpu),
                        ],
                      ),
                    ),
                    const SizedBox(height: 28),
                    SizedBox(height: 220, child: side),
                    const SizedBox(height: 18),
                    _Footer(snapshot: s),
                  ],
                );
              },
            ),
          ),
          // A hairline of red across the top edge while anything is over its limit.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              height: alarm.isEmpty ? 0 : 3,
              color: Rig.hot,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _cpuRows(RigSnapshot? s) {
    final cpu = s?.cpu;
    return [
      SpecRow('Load', cpu?.load?.round().toString(), unit: '%'),
      SpecRow('Clock', cpu?.clockMhz == null ? null : (cpu!.clockMhz! / 1000).toStringAsFixed(2), unit: 'GHz'),
      if (cpu?.powerW != null)
        SpecRow('Power', cpu!.powerW!.round().toString(), unit: 'W')
      else
        SpecRow('Threads', cpu == null || cpu.coreLoads.isEmpty ? null : '${cpu.coreLoads.length}'),
      SpecRow('Memory', s?.ramUsedMb == null ? null : '${formatGb(s!.ramUsedMb)} / ${formatGb(s.ramTotalMb)}', unit: 'GB'),
    ];
  }

  List<Widget> _gpuRows(RigSnapshot? s) {
    final gpu = s?.gpu;
    final fan = s?.fans.isNotEmpty == true ? s!.fans.first : null;
    return [
      SpecRow('Load', gpu?.load?.round().toString(), unit: '%'),
      if (gpu?.powerW != null)
        SpecRow('Power', gpu!.powerW!.round().toString(), unit: 'W')
      else
        SpecRow('Clock', gpu?.clockMhz?.round().toString(), unit: 'MHz'),
      if (gpu?.hotspotC != null)
        SpecRow('Hot spot', '${gpu!.hotspotC!.round()}°')
      else if (gpu?.fanPercent != null)
        SpecRow('Fan', gpu!.fanPercent!.round().toString(), unit: '%')
      else if (fan?.rpm != null)
        SpecRow(fan!.name, fan.rpm!.round().toString(), unit: 'rpm')
      else if (gpu?.powerW != null)
        SpecRow('Clock', gpu?.clockMhz?.round().toString(), unit: 'MHz')
      else
        const SpecRow('Fan', null),
      SpecRow('Video memory', gpu?.vramUsedMb == null ? null : '${formatGb(gpu!.vramUsedMb)} / ${formatGb(gpu.vramTotalMb)}', unit: 'GB'),
    ];
  }
}

/// One component's column: the big temperature, then a short spec sheet.
class _Component extends StatelessWidget {
  const _Component({required this.readout, required this.rows});
  final Widget Function(double size) readout;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final rowSize = box.maxHeight < 300 ? 14.0 : 15.0;
      final rowsHeight = rows.length * rowSize * 1.56 + 4;
      // Readout height ≈ 30 + 1.18 × size; keep it clear of the rows.
      final byHeight = (box.maxHeight - rowsHeight - 30 - 18) / 1.18;
      final size = math.max(48.0, math.min(byHeight, box.maxWidth * 0.62)).clamp(48.0, 168.0);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          readout(size),
          const Spacer(),
          for (final r in rows)
            r is SpecRow ? SpecRow(r.label, r.value, unit: r.unit, size: rowSize) : r,
        ],
      );
    },
  );
}

/// Right-hand column: the rolling temperature graph.
class _Side extends StatelessWidget {
  const _Side({required this.snapshot, required this.state, required this.history, required this.alerts});
  final RigSnapshot? snapshot;
  final LinkState state;
  final List<HistoryPoint> history;
  final AlertSettings alerts;

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text('Last 2 minutes', style: Rig.caption()),
        ),
        Expanded(
          child: s == null
              ? _Waiting(state: state)
              : LayoutBuilder(
                  builder: (context, b) => HistoryGraph(
                    points: history,
                    cpuLimit: alerts.cpuC,
                    gpuLimit: alerts.gpuC,
                    height: b.maxHeight,
                  ),
                ),
        ),
      ],
    );
  }
}

/// Bottom band: every CPU thread as a hairline bar, network on the right.
class _Footer extends StatelessWidget {
  const _Footer({required this.snapshot});
  final RigSnapshot? snapshot;

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    Widget rate(IconData icon, double? v) {
      final parts = formatRate(v).split(' ');
      return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, size: 14, color: Rig.mute),
          const SizedBox(width: 4),
          Text(parts.first, style: Rig.figure(15, color: v == null ? Rig.faint : Rig.ink)),
          if (parts.length > 1) ...[
            const SizedBox(width: 3),
            Text(parts.last, style: Rig.caption(Rig.mute, 12)),
          ],
        ],
      );
    }

    return SizedBox(
      height: 24,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            flex: 10,
            child: CoreStrip(loads: s?.cpu.coreLoads ?? const [], height: 22),
          ),
          const SizedBox(width: 40),
          Expanded(
            flex: 6,
            child: Semantics(
              label: 'Network',
              value: 'down ${formatRate(s?.netDownBps)}, up ${formatRate(s?.netUpBps)}',
              excludeSemantics: true,
              child: Row(
                children: [
                  rate(Icons.south_rounded, s?.netDownBps),
                  const SizedBox(width: 18),
                  rate(Icons.north_rounded, s?.netUpBps),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.name,
    required this.state,
    required this.endpoint,
    required this.noCpuSensor,
    required this.alarm,
    required this.onSettings,
  });
  final String name;
  final LinkState state;
  final String? endpoint;
  final bool noCpuSensor;
  final List<String> alarm;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    var (color, text, pulse) = switch (state) {
      LinkState.live => (Rig.accent, 'Live', true),
      LinkState.stale => (Rig.warm, 'Delayed', false),
      LinkState.connecting => (Rig.mute, 'Connecting to ${endpoint ?? 'the PC'}', true),
      LinkState.offline => (Rig.hot, 'Can’t reach ${endpoint ?? 'the PC'}. Retrying', true),
      LinkState.revoked => (Rig.hot, 'Removed on the PC', false),
      LinkState.idle => (Rig.faint, 'Idle', false),
    };
    if (alarm.isNotEmpty) {
      (color, text, pulse) = (Rig.hot, '${alarm.join(' and ')} over limit', true);
    }
    return SizedBox(
      height: 40,
      child: Row(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: Text(
              name,
              style: Rig.figure(17, weight: FontWeight.w600).copyWith(letterSpacing: 0.2),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            flex: 3,
            child: Row(
              children: [
                LiveDot(color: color, pulsing: pulse),
                const SizedBox(width: 6),
                Flexible(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(text, style: Rig.caption(color, 14), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
                if (noCpuSensor && alarm.isEmpty && state == LinkState.live) ...[
                  const SizedBox(width: 14),
                  Flexible(
                    child: Text(
                      'No CPU temperature sensor',
                      style: Rig.caption(Rig.faint, 14),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: 'Alerts and pairing',
            onPressed: onSettings,
            icon: const Icon(Icons.tune_rounded, color: Rig.mute, size: 22),
          ),
        ],
      ),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.state});
  final LinkState state;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    child: Text(
      state == LinkState.offline
          ? 'Open Rig Monitor on the PC and keep both on the same Wi-Fi.'
          : 'Waiting for the first reading.',
      style: Rig.caption(Rig.mute, 15).copyWith(height: 1.45),
    ),
  );
}

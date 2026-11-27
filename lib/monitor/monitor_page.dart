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
    return Scaffold(
      // Landscape draws under the punch-hole: the camera sits in the margin
      // beside the dials instead of costing a whole strip of screen.
      body: SafeArea(
        left: !alerts.landscape,
        right: !alerts.landscape,
        child: LayoutBuilder(
          builder: (context, box) {
            final landscape = box.maxWidth > box.maxHeight * 1.15;
            final header = _Header(
              name: s?.host ?? client.store.host?.name ?? 'PC',
              state: client.state.value,
              sources: s?.sources ?? const {},
              onSettings: _openSettings,
            );
            final banner = _AlarmBanner(
              cpu: _cpuAlarm.active ? s?.cpu.tempC : null,
              gpu: _gpuAlarm.active ? s?.gpu.tempC : null,
              alerts: alerts,
            );
            final gaugeSize = landscape
                ? math.min(box.maxHeight * 0.62, box.maxWidth * 0.24)
                : math.min((box.maxWidth - 44) / 2, 230.0);
            final gauges = Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                RingGauge(
                  label: 'CPU',
                  value: s?.cpu.tempC,
                  limit: alerts.cpuC,
                  peak: _cpuPeak,
                  size: gaugeSize,
                  detail: s?.cpu.clockMhz == null ? null : '${(s!.cpu.clockMhz! / 1000).toStringAsFixed(2)} GHz',
                ),
                RingGauge(
                  label: 'GPU',
                  value: s?.gpu.tempC,
                  limit: alerts.gpuC,
                  peak: _gpuPeak,
                  size: gaugeSize,
                  detail: s?.gpu.hotspotC != null
                      ? 'HOT ${s!.gpu.hotspotC!.round()}°'
                      : s?.gpu.clockMhz == null
                      ? null
                      : '${s!.gpu.clockMhz!.round()} MHz',
                ),
              ],
            );
            final tiles = _Tiles(snapshot: s);
            final graph = HistoryGraph(
              points: _historyView,
              cpuLimit: alerts.cpuC,
              gpuLimit: alerts.gpuC,
              height: landscape ? math.max(90, box.maxHeight - 420) : 140,
            );
            final cores = s == null || s.cpu.coreLoads.isEmpty
                ? const SizedBox.shrink()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Text('THREADS · ${s.cpu.coreLoads.length}', style: Rig.label()),
                          const Spacer(),
                          if (s.cpu.name != null)
                            Flexible(
                              child: Text(
                                _shortCpu(s.cpu.name!),
                                style: Rig.label(Rig.faint).copyWith(letterSpacing: 0.4),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      CoreStrip(loads: s.cpu.coreLoads, height: 36),
                    ],
                  );

            if (landscape) {
              return _Landscape(
                box: box,
                header: header,
                banner: banner,
                snapshot: s,
                alerts: alerts,
                cpuPeak: _cpuPeak,
                gpuPeak: _gpuPeak,
                history: _historyView,
              );
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                header,
                banner,
                const SizedBox(height: 6),
                gauges,
                const SizedBox(height: 18),
                tiles,
                const SizedBox(height: 20),
                cores,
                const SizedBox(height: 22),
                graph,
                if (s == null) ...[
                  const SizedBox(height: 18),
                  _Waiting(state: client.state.value, endpoint: client.store.host?.endpoint),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Sideways dashboard for a phone stand: dials on the left, readings and the
/// rolling graph on the right, everything on one screen with no scrolling.
class _Landscape extends StatelessWidget {
  const _Landscape({
    required this.box,
    required this.header,
    required this.banner,
    required this.snapshot,
    required this.alerts,
    required this.cpuPeak,
    required this.gpuPeak,
    required this.history,
  });

  final BoxConstraints box;
  final Widget header;
  final Widget banner;
  final RigSnapshot? snapshot;
  final AlertSettings alerts;
  final double? cpuPeak;
  final double? gpuPeak;
  final List<HistoryPoint> history;

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    const pad = 16.0;
    final leftWidth = (box.maxWidth - pad * 3) * 0.5;
    final gauge = math.min((leftWidth - 12) / 2, box.maxHeight - 56 - pad - 48);
    return Padding(
      padding: const EdgeInsets.fromLTRB(pad, 4, pad, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: leftWidth,
            child: Column(
              children: [
                header,
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      RingGauge(
                        label: 'CPU',
                        value: s?.cpu.tempC,
                        limit: alerts.cpuC,
                        peak: cpuPeak,
                        size: gauge,
                        detail: s?.cpu.clockMhz == null ? null : '${(s!.cpu.clockMhz! / 1000).toStringAsFixed(2)} GHz',
                      ),
                      RingGauge(
                        label: 'GPU',
                        value: s?.gpu.tempC,
                        limit: alerts.gpuC,
                        peak: gpuPeak,
                        size: gauge,
                        detail: s?.gpu.hotspotC != null
                            ? 'HOT ${s!.gpu.hotspotC!.round()}°'
                            : s?.gpu.clockMhz == null
                            ? null
                            : '${s!.gpu.clockMhz!.round()} MHz',
                      ),
                    ],
                  ),
                ),
                if (s != null && s.cpu.coreLoads.isNotEmpty)
                  CoreStrip(loads: s.cpu.coreLoads, height: 26),
              ],
            ),
          ),
          const SizedBox(width: pad),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 8),
                banner,
                _Tiles(snapshot: s, dense: true, columns: 3),
                const SizedBox(height: 12),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, b) => b.maxHeight < 70
                        ? const SizedBox.shrink()
                        : HistoryGraph(
                            points: history,
                            cpuLimit: alerts.cpuC,
                            gpuLimit: alerts.gpuC,
                            height: b.maxHeight - 22,
                          ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _shortCpu(String name) => name
    .replaceAll(RegExp(r'\b(AMD|Intel\(R\)|Core\(TM\)|with Radeon Graphics|Processor|CPU|@.*)\b', caseSensitive: false), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim()
    .toUpperCase();

class _Header extends StatelessWidget {
  const _Header({required this.name, required this.state, required this.sources, required this.onSettings});
  final String name;
  final LinkState state;
  final Set<String> sources;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final (color, text, pulse) = switch (state) {
      LinkState.live => (Rig.volt, 'LIVE', true),
      LinkState.stale => (Rig.warm, 'DELAYED', false),
      LinkState.connecting => (Rig.dim, 'CONNECTING', true),
      LinkState.offline => (Rig.hot, 'OFFLINE · RETRYING', true),
      LinkState.revoked => (Rig.hot, 'REMOVED', false),
      LinkState.idle => (Rig.faint, 'IDLE', false),
    };
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.toUpperCase(),
                  style: Rig.figure(20, weight: FontWeight.w900).copyWith(letterSpacing: 0.6),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Transform.translate(offset: const Offset(-5, 0), child: LiveDot(color: color, pulsing: pulse)),
                    Text(text, style: Rig.label(color)),
                    if (state == LinkState.live && !sources.contains('lhm')) ...[
                      const SizedBox(width: 10),
                      Text('NO CPU SENSOR', style: Rig.label(Rig.faint)),
                    ],
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Alerts and pairing',
            onPressed: onSettings,
            icon: const Icon(Icons.tune_rounded, color: Rig.dim),
          ),
        ],
      ),
    );
  }
}

class _AlarmBanner extends StatelessWidget {
  const _AlarmBanner({required this.cpu, required this.gpu, required this.alerts});
  final double? cpu;
  final double? gpu;
  final AlertSettings alerts;

  @override
  Widget build(BuildContext context) {
    final parts = [
      if (gpu != null) 'GPU ${gpu!.round()}° · LIMIT ${alerts.gpuC.round()}°',
      if (cpu != null) 'CPU ${cpu!.round()}° · LIMIT ${alerts.cpuC.round()}°',
    ];
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: parts.isEmpty
          ? const SizedBox(width: double.infinity)
          : Semantics(
              liveRegion: true,
              child: Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 6, bottom: 4),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(color: Rig.hot, borderRadius: BorderRadius.circular(6)),
                child: Row(
                  children: [
                    const Icon(Icons.local_fire_department_rounded, color: Rig.carbon, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        parts.join('   '),
                        style: Rig.label(Rig.carbon).copyWith(fontSize: 12, fontWeight: FontWeight.w900),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _Tiles extends StatelessWidget {
  const _Tiles({required this.snapshot, this.dense = false, this.columns});
  final RigSnapshot? snapshot;
  final bool dense;
  final int? columns;

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    final gpu = s?.gpu;
    final fan = gpu?.fanPercent;
    final otherFan = s?.fans.isNotEmpty == true ? s!.fans.first : null;
    final tiles = [
      StatTile(
        label: 'CPU LOAD',
        value: s?.cpu.load?.round().toString(),
        unit: '%',
        fraction: s?.cpu.load == null ? null : s!.cpu.load! / 100,
        note: s?.cpu.powerW == null ? null : '${s!.cpu.powerW!.round()} W',
      ),
      StatTile(
        label: 'GPU LOAD',
        value: gpu?.load?.round().toString(),
        unit: '%',
        fraction: gpu?.load == null ? null : gpu!.load! / 100,
        note: gpu?.hotspotC == null ? null : 'HOT ${gpu!.hotspotC!.round()}°',
      ),
      if (fan != null)
        StatTile(label: 'GPU FAN', value: fan.round().toString(), unit: '%', fraction: fan / 100)
      else if (otherFan == null && gpu?.powerW != null)
        // Laptops rarely expose fans; GPU power is the next most telling reading.
        StatTile(
          label: 'GPU POWER',
          value: gpu!.powerW!.round().toString(),
          unit: 'W',
          note: gpu.clockMhz == null ? null : '${gpu.clockMhz!.round()} MHz',
          fraction: gpu.powerW! / (gpu.powerLimitW ?? 140),
        )
      else
        StatTile(
          label: otherFan?.name.toUpperCase() ?? 'FAN',
          value: otherFan?.rpm?.round().toString(),
          unit: 'RPM',
          fraction: otherFan?.rpm == null ? null : otherFan!.rpm! / 6000,
          note: otherFan == null ? 'NOT EXPOSED' : null,
        ),
      StatTile(
        label: 'VRAM',
        value: formatGb(gpu?.vramUsedMb),
        unit: dense || gpu?.vramTotalMb == null ? 'GB' : '/ ${formatGb(gpu!.vramTotalMb)} GB',
        note: dense && gpu?.vramTotalMb != null ? '/${formatGb(gpu!.vramTotalMb)}' : null,
        fraction: gpu?.vramFraction,
      ),
      StatTile(
        label: 'RAM',
        value: formatGb(s?.ramUsedMb),
        unit: dense || s?.ramTotalMb == null ? 'GB' : '/ ${formatGb(s!.ramTotalMb)} GB',
        note: dense && s?.ramTotalMb != null ? '/${formatGb(s!.ramTotalMb)}' : null,
        fraction: s?.ramFraction,
      ),
      if (dense)
        StatTile(
          label: 'NET',
          value: s?.netDownBps == null ? null : formatRate(s!.netDownBps).split(' ').first,
          unit: s?.netDownBps == null ? '' : formatRate(s!.netDownBps).split(' ').last,
          note: s?.netUpBps == null ? null : '↑ ${formatRate(s!.netUpBps)}',
          // Log scale up to 1 Gb/s so ordinary traffic still moves the bar.
          fraction: s?.netDownBps == null
              ? null
              : (math.log(1 + s!.netDownBps! * 8) / math.log(1e9)).clamp(0.0, 1.0),
        )
      else
        _NetTile(down: s?.netDownBps, up: s?.netUpBps),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final columns = this.columns ?? (box.maxWidth > 560 ? 3 : 2);
        final gap = dense ? 8.0 : 10.0;
        final width = (box.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final t in tiles)
              SizedBox(
                width: width,
                child: t is StatTile && dense
                    ? StatTile(
                        label: t.label,
                        value: t.value,
                        unit: t.unit,
                        fraction: t.fraction,
                        note: t.note,
                        dense: true,
                      )
                    : t,
              ),
          ],
        );
      },
    );
  }
}

class _NetTile extends StatelessWidget {
  const _NetTile({required this.down, required this.up});
  final double? down;
  final double? up;

  @override
  Widget build(BuildContext context) {
    Widget line(IconData icon, double? v) {
      final text = formatRate(v).split(' ');
      return Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Icon(icon, size: 14, color: Rig.volt),
          const SizedBox(width: 4),
          Text(text.first, style: Rig.figure(19, color: v == null ? Rig.faint : Rig.ink)),
          if (text.length > 1) ...[
            const SizedBox(width: 3),
            Text(text.last, style: Rig.figure(11, color: Rig.dim, weight: FontWeight.w700).copyWith(letterSpacing: 0)),
          ],
        ],
      );
    }

    return Semantics(
      label: 'Network',
      value: 'down ${formatRate(down)}, up ${formatRate(up)}',
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: Rig.panel,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Rig.rule),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('NETWORK', style: Rig.label()),
            const SizedBox(height: 8),
            line(Icons.south_rounded, down),
            const SizedBox(height: 6),
            line(Icons.north_rounded, up),
          ],
        ),
      ),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.state, required this.endpoint});
  final LinkState state;
  final String? endpoint;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(border: Border.all(color: Rig.rule), borderRadius: BorderRadius.circular(8)),
    child: Text(
      state == LinkState.offline
          ? 'Cannot reach the PC at $endpoint. Open Rig Monitor on the PC and keep both on the same Wi-Fi. Retrying automatically.'
          : 'Connecting to $endpoint…',
      style: const TextStyle(color: Rig.dim, height: 1.4),
    ),
  );
}

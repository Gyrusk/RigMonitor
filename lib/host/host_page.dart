import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/instruments.dart';
import '../shared/protocol.dart';
import '../shared/snapshot.dart';
import '../shared/theme.dart';
import 'host_server.dart';
import 'sensors.dart';

class HostPage extends StatefulWidget {
  const HostPage({super.key, required this.hub, required this.server});
  final SensorHub hub;
  final HostServer server;

  @override
  State<HostPage> createState() => _HostPageState();
}

class _HostPageState extends State<HostPage> {
  List<String> _addresses = const [];
  String? _error;
  Timer? _clock;

  HostServer get server => widget.server;

  @override
  void initState() {
    super.initState();
    server.changes.addListener(_refresh);
    _start();
    // Countdown and "last seen" labels.
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _start() async {
    try {
      await server.start();
      final addresses = await server.addresses();
      if (mounted) setState(() => _addresses = addresses);
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Could not open port ${RigProtocol.tlsPort}. Is another copy of Rig Monitor running?');
      }
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _clock?.cancel();
    server.changes.removeListener(_refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ValueListenableBuilder<RigSnapshot?>(
        valueListenable: widget.hub.latest,
        builder: (context, s, _) => ListView(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 28),
          children: [
            Row(
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(color: Rig.volt, borderRadius: BorderRadius.circular(5)),
                  alignment: Alignment.center,
                  child: Container(width: 9, height: 9, decoration: const BoxDecoration(color: Rig.carbon, shape: BoxShape.circle)),
                ),
                const SizedBox(width: 10),
                Text('RIG MONITOR', style: Rig.label(Rig.ink).copyWith(fontSize: 13, letterSpacing: 2.4)),
                const Spacer(),
                LiveDot(color: server.running ? Rig.volt : Rig.hot, pulsing: server.running),
                Text(server.running ? 'HOSTING' : 'STOPPED', style: Rig.label(server.running ? Rig.volt : Rig.hot)),
              ],
            ),
            const SizedBox(height: 22),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                RingGauge(label: 'CPU', value: s?.cpu.tempC, limit: 90, size: 170,
                    detail: s?.cpu.load == null ? null : '${s!.cpu.load!.round()}% LOAD'),
                RingGauge(label: 'GPU', value: s?.gpu.tempC, limit: 85, size: 170,
                    detail: s?.gpu.load == null ? null : '${s!.gpu.load!.round()}% LOAD'),
              ],
            ),
            const SizedBox(height: 20),
            if (_error != null) ...[
              Text(_error!, style: const TextStyle(color: Rig.hot)),
              const SizedBox(height: 16),
            ],
            _PairCard(server: server, addresses: _addresses),
            const SizedBox(height: 16),
            _Sources(hub: widget.hub),
            const SizedBox(height: 16),
            _Phones(server: server),
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child, this.trailing});
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
    decoration: BoxDecoration(
      color: Rig.panel,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: Rig.rule),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [Expanded(child: Text(title, style: Rig.label())), ?trailing]),
        const SizedBox(height: 12),
        child,
      ],
    ),
  );
}

class _PairCard extends StatelessWidget {
  const _PairCard({required this.server, required this.addresses});
  final HostServer server;
  final List<String> addresses;

  @override
  Widget build(BuildContext context) {
    final code = server.pairingCode;
    final left = server.pairingExpires?.difference(DateTime.now());
    final port = server.boundPort == RigProtocol.tlsPort ? '' : ':${server.boundPort}';
    return _Card(
      title: 'PAIR A PHONE',
      trailing: code == null
          ? null
          : Text(
              '${left!.inMinutes}:${(left.inSeconds % 60).toString().padLeft(2, '0')}',
              style: Rig.figure(13, color: Rig.volt, weight: FontWeight.w700),
            ),
      child: code == null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Open Rig Monitor on your phone, on the same Wi-Fi. It finds this PC by itself, or type one of these addresses:',
                  style: TextStyle(color: Rig.dim, height: 1.4),
                ),
                const SizedBox(height: 10),
                for (final a in addresses)
                  SelectableText('$a$port', style: Rig.figure(17, weight: FontWeight.w700).copyWith(letterSpacing: 0.4)),
                if (addresses.isEmpty)
                  const Text('No private network address found. Connect to your home Wi-Fi or Ethernet.', style: TextStyle(color: Rig.warm)),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: server.running ? server.openPairing : null,
                  icon: const Icon(Icons.phonelink_ring_rounded),
                  label: const Text('Pair phone'),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Enter this code on the phone:', style: TextStyle(color: Rig.dim)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    SelectableText(code, style: Rig.figure(40, color: Rig.volt, weight: FontWeight.w900).copyWith(letterSpacing: 3)),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Copy code',
                      onPressed: () => Clipboard.setData(ClipboardData(text: code)),
                      icon: const Icon(Icons.copy_rounded, color: Rig.dim),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'PC identity  ${RigProtocol.shortFingerprint(server.fingerprint ?? '0' * 16)}',
                  style: Rig.figure(12, color: Rig.dim, weight: FontWeight.w600).copyWith(letterSpacing: 0.6),
                ),
                const SizedBox(height: 12),
                OutlinedButton(onPressed: server.closePairing, child: const Text('Cancel')),
              ],
            ),
    );
  }
}

class _Sources extends StatelessWidget {
  const _Sources({required this.hub});
  final SensorHub hub;

  static String? _lhmPath() {
    final exe = File(Platform.resolvedExecutable).parent.path;
    final candidates = [
      '$exe\\lhm\\LibreHardwareMonitor.exe',
      'W:\\RigMonitor\\.tooling\\lhm\\LibreHardwareMonitor.exe',
      '${Platform.environment['LOCALAPPDATA']}\\RigMonitor\\lhm\\LibreHardwareMonitor.exe',
    ];
    for (final path in candidates) {
      if (File(path).existsSync()) return path;
    }
    return null;
  }

  Future<void> _launchLhm(BuildContext context, String path) async {
    // Windows asks for administrator approval; LHM needs it for CPU sensors.
    await Process.run('powershell.exe', [
      '-NoProfile',
      '-Command',
      'Start-Process -FilePath \$args[0] -Verb RunAs',
      path,
    ]);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<SourceState>(
    valueListenable: hub.sources,
    builder: (context, state, _) {
      final lhm = _lhmPath();
      return _Card(
        title: 'SENSOR SOURCES',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Source(on: state.windows, name: 'Windows counters', detail: 'CPU load, clock and threads · RAM · network'),
            _Source(on: state.nvidia, name: 'NVIDIA driver', detail: 'GPU temperature, load, clocks, VRAM, power'),
            _Source(on: state.lhm, name: 'LibreHardwareMonitor', detail: 'CPU temperature and power · hot spot · fans'),
            if (!state.lhm) ...[
              const SizedBox(height: 10),
              const Text(
                'For CPU temperature, run LibreHardwareMonitor as administrator, then choose Options › Remote Web Server › Run. '
                'Rig Monitor reads it on this PC only (port 8085). If Windows asks about network access for it, you can decline.',
                style: TextStyle(color: Rig.dim, height: 1.45, fontSize: 13),
              ),
              if (lhm != null) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: () => _launchLhm(context, lhm),
                    icon: const Icon(Icons.admin_panel_settings_outlined, color: Rig.volt),
                    label: const Text('Start LibreHardwareMonitor'),
                  ),
                ),
              ],
            ],
          ],
        ),
      );
    },
  );
}

class _Source extends StatelessWidget {
  const _Source({required this.on, required this.name, required this.detail});
  final bool on;
  final String name;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: on ? Rig.volt : Rig.faint, shape: BoxShape.circle),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: TextStyle(fontWeight: FontWeight.w700, color: on ? Rig.ink : Rig.dim)),
              Text(detail, style: const TextStyle(color: Rig.faint, fontSize: 12)),
            ],
          ),
        ),
        Text(on ? 'LIVE' : 'OFF', style: Rig.label(on ? Rig.volt : Rig.faint)),
      ],
    ),
  );
}

class _Phones extends StatelessWidget {
  const _Phones({required this.server});
  final HostServer server;

  String _seen(DateTime? at) {
    if (at == null) return 'Not connected yet';
    final d = DateTime.now().difference(at);
    if (d.inMinutes < 1) return 'Seen just now';
    if (d.inHours < 1) return 'Seen ${d.inMinutes} min ago';
    if (d.inDays < 1) return 'Seen ${d.inHours} h ago';
    return 'Seen ${d.inDays} d ago';
  }

  @override
  Widget build(BuildContext context) {
    final phones = server.store.phones;
    return _Card(
      title: 'PAIRED PHONES',
      child: phones.isEmpty
          ? const Text('None yet.', style: TextStyle(color: Rig.dim))
          : Column(
              children: [
                for (final p in phones)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(Icons.smartphone_rounded, color: server.isStreaming(p.id) ? Rig.volt : Rig.dim, size: 20),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(p.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text(
                                server.isStreaming(p.id) ? 'Streaming now' : _seen(p.lastSeen),
                                style: TextStyle(color: server.isStreaming(p.id) ? Rig.volt : Rig.faint, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () => server.forget(p.id),
                          style: TextButton.styleFrom(foregroundColor: Rig.hot),
                          child: const Text('Forget'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/brand.dart';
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
        builder: (context, s, _) => LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= 760;
            final readings = _Readings(snapshot: s);
            final details = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error != null) ...[
                  Text(_error!, style: Rig.caption(Rig.hot, 14).copyWith(height: 1.45)),
                  const SizedBox(height: 20),
                ],
                _Pairing(server: server, addresses: _addresses),
                const _Rule(),
                _Phones(server: server),
                const _Rule(),
                _Sources(hub: widget.hub),
              ],
            );
            return ListView(
              padding: const EdgeInsets.fromLTRB(28, 22, 28, 32),
              children: [
                Row(
                  children: [
                    const Wordmark(size: 20),
                    const Spacer(),
                    LiveDot(color: server.running ? Rig.accent : Rig.hot, pulsing: server.running),
                    const SizedBox(width: 6),
                    Text(server.running ? 'Hosting' : 'Stopped', style: Rig.caption(server.running ? Rig.accent : Rig.hot, 14)),
                  ],
                ),
                const SizedBox(height: 34),
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: readings),
                      const SizedBox(width: 56),
                      Expanded(child: details),
                    ],
                  )
                else ...[
                  readings,
                  const SizedBox(height: 40),
                  details,
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Readings extends StatelessWidget {
  const _Readings({required this.snapshot});
  final RigSnapshot? snapshot;

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    Widget column(String label, double? temp, double limit, double? load) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TempReadout(label: label, value: temp, limit: limit, size: 76),
        const SizedBox(height: 8),
        SpecRow('Load', load?.round().toString(), unit: '%', size: 14),
      ],
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: column('CPU', s?.cpu.tempC, 90, s?.cpu.load)),
        const SizedBox(width: 32),
        Expanded(child: column('GPU', s?.gpu.tempC, 85, s?.gpu.load)),
      ],
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 26),
    child: Divider(),
  );
}

class _Title extends StatelessWidget {
  const _Title(this.text, {this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(child: Text(text, style: Rig.figure(17, weight: FontWeight.w600).copyWith(letterSpacing: -0.1))),
        ?trailing,
      ],
    ),
  );
}

class _Pairing extends StatelessWidget {
  const _Pairing({required this.server, required this.addresses});
  final HostServer server;
  final List<String> addresses;

  @override
  Widget build(BuildContext context) {
    final code = server.pairingCode;
    final left = server.pairingExpires?.difference(DateTime.now());
    final port = server.boundPort == RigProtocol.tlsPort ? '' : ':${server.boundPort}';
    final body = Rig.caption(Rig.mute, 14).copyWith(height: 1.5);
    if (code == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Title('Pair a phone'),
          Text(
            'Open Rig Monitor on a phone on the same Wi-Fi. It finds this PC by itself, or you can type its address.',
            style: body,
          ),
          const SizedBox(height: 14),
          for (final a in addresses)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: SelectableText('$a$port', style: Rig.figure(18, weight: FontWeight.w400)),
            ),
          if (addresses.isEmpty)
            Text('No private network address found. Connect to your home Wi-Fi or Ethernet.', style: Rig.caption(Rig.warm, 14)),
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: server.running ? server.openPairing : null,
              child: const Text('Pair phone'),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Title(
          'Enter this code on the phone',
          trailing: Text(
            '${left!.inMinutes}:${(left.inSeconds % 60).toString().padLeft(2, '0')}',
            style: Rig.figure(14, color: Rig.mute),
          ),
        ),
        Row(
          children: [
            SelectableText(code, style: Rig.figure(44, color: Rig.accent, weight: FontWeight.w300).copyWith(letterSpacing: 3)),
            const Spacer(),
            IconButton(
              tooltip: 'Copy code',
              onPressed: () => Clipboard.setData(ClipboardData(text: code)),
              icon: const Icon(Icons.copy_rounded, color: Rig.mute, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'PC identity ${RigProtocol.shortFingerprint(server.fingerprint ?? '0' * 16)}',
          style: Rig.figure(13, color: Rig.mute).copyWith(letterSpacing: 0.3),
        ),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            style: TextButton.styleFrom(foregroundColor: Rig.ink, padding: EdgeInsets.zero),
            onPressed: server.closePairing,
            child: const Text('Cancel'),
          ),
        ),
      ],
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
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Title('Sensors'),
          _Source(on: state.windows, name: 'Windows', detail: 'CPU load and clock, memory, network'),
          _Source(on: state.nvidia, name: 'NVIDIA driver', detail: 'GPU temperature, load, power, memory'),
          _Source(on: state.lhm, name: 'LibreHardwareMonitor', detail: 'CPU temperature and power, hot spot, fans'),
          if (!state.lhm) ...[
            const SizedBox(height: 12),
            Text(
              'For CPU temperature, run LibreHardwareMonitor as administrator, then choose Options › Remote Web Server › Run. '
              'Rig Monitor reads it on this PC only (port 8085). If Windows asks about network access for it, you can decline.',
              style: Rig.caption(Rig.mute, 13).copyWith(height: 1.5),
            ),
            if (lhm != null) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  onPressed: () => _launchLhm(context, lhm),
                  child: const Text('Start LibreHardwareMonitor'),
                ),
              ),
            ],
          ],
        ],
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
  Widget build(BuildContext context) => Semantics(
    label: '$name, ${on ? 'live' : 'off'}',
    excludeSemantics: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: on ? Rig.accent : Rig.faint, shape: BoxShape.circle),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: Rig.caption(on ? Rig.ink : Rig.mute, 14).copyWith(fontWeight: FontWeight.w500)),
                const SizedBox(height: 2),
                Text(detail, style: Rig.caption(Rig.faint, 12.5)),
              ],
            ),
          ),
          Text(on ? 'Live' : 'Off', style: Rig.caption(on ? Rig.accent : Rig.faint, 13)),
        ],
      ),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Title('Phones'),
        if (phones.isEmpty)
          Text('No phones paired yet.', style: Rig.caption(Rig.mute, 14))
        else
          for (final p in phones)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.label, style: Rig.caption(Rig.ink, 15).copyWith(fontWeight: FontWeight.w500)),
                        const SizedBox(height: 2),
                        Text(
                          server.isStreaming(p.id) ? 'Streaming now' : _seen(p.lastSeen),
                          style: Rig.caption(server.isStreaming(p.id) ? Rig.accent : Rig.faint, 13),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => server.forget(p.id),
                    style: TextButton.styleFrom(foregroundColor: Rig.mute),
                    child: const Text('Forget'),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

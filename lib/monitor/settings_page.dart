import 'package:material_ui/material_ui.dart';

import '../shared/protocol.dart';
import '../shared/theme.dart';
import 'monitor_client.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.client});
  final MonitorClient client;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  MonitorStore get store => widget.client.store;
  late AlertSettings _alerts = store.alerts;

  Future<void> _set(AlertSettings next) async {
    setState(() => _alerts = next);
    store.alerts = next;
    await store.save();
  }

  Future<void> _forget() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Rig.raised,
        title: Text('Forget ${store.host?.name ?? 'this PC'}?'),
        content: const Text('The phone stops monitoring and the PC removes this pairing. You can pair again with a new code.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Rig.hot, minimumSize: const Size(0, 44)),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Forget PC'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await widget.client.forget();
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final host = store.host;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Rig.carbon,
        surfaceTintColor: Colors.transparent,
        title: Text('ALERTS & PAIRING', style: Rig.label(Rig.ink).copyWith(fontSize: 13)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Temperature alerts', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('Red banner and a double buzz when a reading stays over its limit.', style: TextStyle(color: Rig.dim)),
            value: _alerts.enabled,
            onChanged: (on) => _set(_alerts.copyWith(enabled: on)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Lock to landscape', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('Full-screen sideways dashboard for a phone stand beside the monitor.', style: TextStyle(color: Rig.dim)),
            value: _alerts.landscape,
            onChanged: (on) => _set(_alerts.copyWith(landscape: on)),
          ),
          const SizedBox(height: 18),
          _Limit(
            label: 'GPU LIMIT',
            value: _alerts.gpuC,
            enabled: _alerts.enabled,
            onChanged: (v) => _set(_alerts.copyWith(gpuC: v)),
          ),
          const SizedBox(height: 18),
          _Limit(
            label: 'CPU LIMIT',
            value: _alerts.cpuC,
            enabled: _alerts.enabled,
            onChanged: (v) => _set(_alerts.copyWith(cpuC: v)),
          ),
          const SizedBox(height: 32),
          const Divider(),
          const SizedBox(height: 24),
          Text('PAIRED PC', style: Rig.label()),
          const SizedBox(height: 12),
          if (host != null) ...[
            Text(host.name.toUpperCase(), style: Rig.figure(22, weight: FontWeight.w900).copyWith(letterSpacing: 0.5)),
            const SizedBox(height: 8),
            _Row('ADDRESS', host.endpoint),
            _Row('IDENTITY', RigProtocol.shortFingerprint(host.fingerprint)),
            const SizedBox(height: 6),
            const Text(
              'The identity should match the one shown in Rig Monitor on the PC. The connection is encrypted and pinned to it.',
              style: TextStyle(color: Rig.dim, height: 1.4, fontSize: 13),
            ),
            const SizedBox(height: 20),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _forget,
                icon: const Icon(Icons.link_off_rounded, color: Rig.hot),
                label: const Text('Forget this PC'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Limit extends StatelessWidget {
  const _Limit({required this.label, required this.value, required this.enabled, required this.onChanged});
  final String label;
  final double value;
  final bool enabled;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(label, style: Rig.label()),
          const Spacer(),
          Text('${value.round()}', style: Rig.figure(30, color: enabled ? Rig.ink : Rig.faint)),
          Text(' °C', style: Rig.figure(14, color: Rig.hot, weight: FontWeight.w700)),
        ],
      ),
      Slider(
        value: value,
        min: 60,
        max: 100,
        divisions: 40,
        label: '${value.round()} °C',
        onChanged: enabled ? onChanged : null,
      ),
    ],
  );
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        SizedBox(width: 92, child: Text(label, style: Rig.label(Rig.faint))),
        Expanded(
          child: SelectableText(value, style: Rig.figure(14, weight: FontWeight.w600).copyWith(letterSpacing: 0.5)),
        ),
      ],
    ),
  );
}

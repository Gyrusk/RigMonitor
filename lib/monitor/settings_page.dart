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
        title: Text('Forget ${store.host?.name ?? 'this PC'}?', style: Rig.figure(20, weight: FontWeight.w600)),
        content: Text(
          'The phone stops monitoring and the PC removes this pairing. You can pair again with a new code.',
          style: Rig.caption(Rig.mute, 15).copyWith(height: 1.45),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Rig.ink),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Rig.hot),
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
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 8, 28, 36),
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Back',
                      onPressed: () => Navigator.maybePop(context),
                      icon: const Icon(Icons.arrow_back_rounded, color: Rig.ink),
                    ),
                    const SizedBox(width: 4),
                    Text('Settings', style: Rig.figure(22, weight: FontWeight.w600).copyWith(letterSpacing: -0.3)),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 20),
                      _Toggle(
                        title: 'Temperature alerts',
                        body: 'A red edge and a double buzz when a reading stays over its limit.',
                        value: _alerts.enabled,
                        onChanged: (on) => _set(_alerts.copyWith(enabled: on)),
                      ),
                      _Limit(
                        label: 'GPU limit',
                        value: _alerts.gpuC,
                        enabled: _alerts.enabled,
                        onChanged: (v) => _set(_alerts.copyWith(gpuC: v)),
                      ),
                      _Limit(
                        label: 'CPU limit',
                        value: _alerts.cpuC,
                        enabled: _alerts.enabled,
                        onChanged: (v) => _set(_alerts.copyWith(cpuC: v)),
                      ),
                      const SizedBox(height: 18),
                      _Toggle(
                        title: 'Landscape, full screen',
                        body: 'For a phone stand beside the monitor.',
                        value: _alerts.landscape,
                        onChanged: (on) => _set(_alerts.copyWith(landscape: on)),
                      ),
                      const SizedBox(height: 28),
                      const Divider(),
                      const SizedBox(height: 28),
                      if (host != null) ...[
                        Text(host.name, style: Rig.figure(22, weight: FontWeight.w600).copyWith(letterSpacing: -0.2)),
                        const SizedBox(height: 14),
                        _Row('Address', host.endpoint),
                        _Row('Identity', RigProtocol.shortFingerprint(host.fingerprint)),
                        const SizedBox(height: 10),
                        Text(
                          'The identity should match the one Rig Monitor shows on the PC. The connection is encrypted and pinned to it.',
                          style: Rig.caption(Rig.mute, 14).copyWith(height: 1.5),
                        ),
                        const SizedBox(height: 18),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: Rig.hot,
                              padding: EdgeInsets.zero,
                              alignment: Alignment.centerLeft,
                            ),
                            onPressed: _forget,
                            child: const Text('Forget this PC'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle({required this.title, required this.body, required this.value, required this.onChanged});
  final String title;
  final String body;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Rig.caption(Rig.ink, 16).copyWith(fontWeight: FontWeight.w500)),
                  const SizedBox(height: 3),
                  Text(body, style: Rig.caption(Rig.mute, 14).copyWith(height: 1.4)),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    ),
  );
}

class _Limit extends StatelessWidget {
  const _Limit({required this.label, required this.value, required this.enabled, required this.onChanged});
  final String label;
  final double value;
  final bool enabled;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    duration: const Duration(milliseconds: 160),
    opacity: enabled ? 1 : 0.4,
    child: Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          SizedBox(width: 84, child: Text(label, style: Rig.caption(Rig.mute, 14))),
          Expanded(
            child: Slider(
              value: value,
              min: 60,
              max: 100,
              divisions: 40,
              label: '${value.round()} °C',
              onChanged: enabled ? onChanged : null,
            ),
          ),
          SizedBox(
            width: 56,
            child: Text(
              '${value.round()}°',
              textAlign: TextAlign.right,
              style: Rig.figure(24, weight: FontWeight.w300),
            ),
          ),
        ],
      ),
    ),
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
        SizedBox(width: 92, child: Text(label, style: Rig.caption(Rig.mute, 14))),
        Expanded(child: SelectableText(value, style: Rig.figure(15).copyWith(letterSpacing: 0.3))),
      ],
    ),
  );
}

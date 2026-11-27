import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/protocol.dart';
import '../shared/theme.dart';
import 'monitor_client.dart';

class PairPage extends StatefulWidget {
  const PairPage({
    super.key,
    required this.client,
    required this.onPaired,
    this.message,
    this.label = 'Android phone',
  });
  final MonitorClient client;
  final String label;
  final VoidCallback onPaired;
  final String? message;

  @override
  State<PairPage> createState() => _PairPageState();
}

class _PairPageState extends State<PairPage> {
  final _address = TextEditingController();
  final _code = TextEditingController();
  List<DiscoveredHost> _found = const [];
  DiscoveredHost? _chosen;
  bool _scanning = false;
  bool _busy = false;
  late String? _message = widget.message;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  @override
  void dispose() {
    _address.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    if (_scanning) return;
    setState(() => _scanning = true);
    try {
      final found = await widget.client.discover();
      if (!mounted) return;
      setState(() {
        _found = found;
        if (found.length == 1 && _address.text.isEmpty) _choose(found.single);
      });
    } catch (_) {
      // No broadcast permission or network; typing the address still works.
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  void _choose(DiscoveredHost host) {
    _chosen = host;
    _address.text = host.port == RigProtocol.tlsPort ? host.host : '${host.host}:${host.port}';
  }

  Future<void> _pair() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await widget.client.pair(_address.text, _code.text, label: widget.label);
      HapticFeedback.mediumImpact();
      widget.onPaired();
    } on FormatException catch (e) {
      if (mounted) setState(() => _message = e.message);
    } catch (_) {
      if (mounted) setState(() => _message = 'Pairing failed. Check the code and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
              children: [
                const _Wordmark(),
                const SizedBox(height: 36),
                Text('Your rig,\nat a glance.', style: Rig.figure(44, weight: FontWeight.w900).copyWith(height: 1.02)),
                const SizedBox(height: 14),
                const Text(
                  'Live temperatures and load from your PC over your own Wi-Fi. Nothing leaves your network.',
                  style: TextStyle(color: Rig.dim, fontSize: 15, height: 1.45),
                ),
                const SizedBox(height: 32),
                _Step(
                  n: '01',
                  title: 'Open Rig Monitor on the PC',
                  body: 'Click Pair phone. A 9-character code appears for three minutes.',
                ),
                const SizedBox(height: 22),
                _Step(
                  n: '02',
                  title: 'Choose your PC',
                  trailing: _scanning
                      ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : TextButton(onPressed: _scan, child: const Text('Scan again')),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final host in _found)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _HostChip(
                            host: host,
                            selected: _chosen?.host == host.host,
                            onTap: () => setState(() => _choose(host)),
                          ),
                        ),
                      TextField(
                        controller: _address,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        style: Rig.figure(17, weight: FontWeight.w600).copyWith(letterSpacing: 0.4),
                        decoration: InputDecoration(
                          labelText: _found.isEmpty ? 'PC ADDRESS, E.G. 192.168.1.20' : 'OR TYPE AN ADDRESS',
                        ),
                        onChanged: (_) => setState(() => _chosen = null),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                _Step(
                  n: '03',
                  title: 'Enter the code',
                  child: TextField(
                    controller: _code,
                    textCapitalization: TextCapitalization.characters,
                    autocorrect: false,
                    enableSuggestions: false,
                    style: Rig.figure(26, weight: FontWeight.w800).copyWith(letterSpacing: 4),
                    inputFormatters: [_CodeFormatter()],
                    decoration: const InputDecoration(labelText: 'PAIRING CODE', hintText: '7KQ-M2X-P9D'),
                    onSubmitted: (_) => _pair(),
                  ),
                ),
                const SizedBox(height: 26),
                FilledButton(
                  onPressed: _busy ? null : _pair,
                  child: _busy
                      ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Rig.carbon))
                      : const Text('Pair and start monitoring'),
                ),
                if (_message != null) ...[
                  const SizedBox(height: 16),
                  Semantics(
                    liveRegion: true,
                    child: Text(_message!, style: const TextStyle(color: Rig.hot, height: 1.4)),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Wordmark extends StatelessWidget {
  const _Wordmark();

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(color: Rig.volt, borderRadius: BorderRadius.circular(5)),
        alignment: Alignment.center,
        child: Container(width: 10, height: 10, decoration: const BoxDecoration(color: Rig.carbon, shape: BoxShape.circle)),
      ),
      const SizedBox(width: 10),
      Text('RIG MONITOR', style: Rig.label(Rig.ink).copyWith(fontSize: 13, letterSpacing: 2.4)),
    ],
  );
}

class _Step extends StatelessWidget {
  const _Step({required this.n, required this.title, this.body, this.child, this.trailing});
  final String n;
  final String title;
  final String? body;
  final Widget? child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(width: 38, child: Text(n, style: Rig.figure(15, color: Rig.volt, weight: FontWeight.w800))),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                ?trailing,
              ],
            ),
            if (body != null) ...[
              const SizedBox(height: 4),
              Text(body!, style: const TextStyle(color: Rig.dim, height: 1.4)),
            ],
            if (child != null) ...[const SizedBox(height: 12), child!],
          ],
        ),
      ),
    ],
  );
}

class _HostChip extends StatelessWidget {
  const _HostChip({required this.host, required this.selected, required this.onTap});
  final DiscoveredHost host;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? Rig.raised : Rig.panel,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(6),
      side: BorderSide(color: selected ? Rig.volt : Rig.rule, width: selected ? 2 : 1.5),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(Icons.desktop_windows_rounded, color: selected ? Rig.volt : Rig.dim, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(host.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text(host.host, style: Rig.figure(12, color: Rig.dim, weight: FontWeight.w600).copyWith(letterSpacing: 0.3)),
                ],
              ),
            ),
            if (selected) const Icon(Icons.check_rounded, color: Rig.volt),
          ],
        ),
      ),
    ),
  );
}

/// Upper-cases and inserts dashes as the code is typed: `7KQ-M2X-P9D`.
class _CodeFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final raw = newValue.text.toUpperCase().replaceAll(RegExp('[^0-9A-Z]'), '');
    final clipped = raw.length > 9 ? raw.substring(0, 9) : raw;
    final buffer = StringBuffer();
    for (var i = 0; i < clipped.length; i++) {
      if (i == 3 || i == 6) buffer.write('-');
      buffer.write(clipped[i]);
    }
    final text = buffer.toString();
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}

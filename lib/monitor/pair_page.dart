import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/brand.dart';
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
      if (mounted) setState(() => _message = 'Pairing failed. Check the code on the PC and try again.');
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
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(28, 32, 28, 32),
              children: [
                const Wordmark(),
                const SizedBox(height: 56),
                Text(
                  'Your PC’s\ntemperatures,\non your phone.',
                  style: Rig.figure(38, weight: FontWeight.w300).copyWith(height: 1.08, letterSpacing: -1.2),
                ),
                const SizedBox(height: 16),
                Text(
                  'Read straight from your PC over your own Wi-Fi. Nothing leaves your network.',
                  style: Rig.caption(Rig.mute, 15).copyWith(height: 1.5),
                ),
                const SizedBox(height: 44),
                _Step(
                  n: 1,
                  title: 'On the PC, open Rig Monitor and click Pair phone',
                ),
                const SizedBox(height: 28),
                _Step(
                  n: 2,
                  title: 'Choose your PC',
                  trailing: _scanning
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 1.6)),
                        )
                      : TextButton(onPressed: _scan, child: const Text('Scan again')),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final host in _found)
                        _HostRow(
                          host: host,
                          selected: _chosen?.host == host.host,
                          onTap: () => setState(() => _choose(host)),
                        ),
                      TextField(
                        controller: _address,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        style: Rig.figure(17),
                        decoration: InputDecoration(
                          labelText: _found.isEmpty ? 'PC address, like 192.168.1.20' : 'Or type an address',
                        ),
                        onChanged: (_) => setState(() => _chosen = null),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                _Step(
                  n: 3,
                  title: 'Enter the code shown on the PC',
                  child: TextField(
                    controller: _code,
                    textCapitalization: TextCapitalization.characters,
                    autocorrect: false,
                    enableSuggestions: false,
                    style: Rig.figure(28, weight: FontWeight.w300).copyWith(letterSpacing: 4),
                    inputFormatters: [_CodeFormatter()],
                    decoration: const InputDecoration(labelText: 'Pairing code', hintText: '7KQ-M2X-P9D'),
                    onSubmitted: (_) => _pair(),
                  ),
                ),
                const SizedBox(height: 36),
                FilledButton(
                  onPressed: _busy ? null : _pair,
                  child: _busy
                      ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Rig.void_))
                      : const Text('Pair'),
                ),
                if (_message != null) ...[
                  const SizedBox(height: 16),
                  Semantics(
                    liveRegion: true,
                    child: Text(_message!, style: Rig.caption(Rig.hot, 14).copyWith(height: 1.45)),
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

class _Step extends StatelessWidget {
  const _Step({required this.n, required this.title, this.child, this.trailing});
  final int n;
  final String title;
  final Widget? child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 28,
        child: Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Text('$n', style: Rig.figure(16, color: Rig.accent)),
        ),
      ),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(title, style: Rig.caption(Rig.ink, 16).copyWith(fontWeight: FontWeight.w500, height: 1.35)),
                ),
                ?trailing,
              ],
            ),
            if (child != null) ...[const SizedBox(height: 6), child!],
          ],
        ),
      ),
    ],
  );
}

class _HostRow extends StatelessWidget {
  const _HostRow({required this.host, required this.selected, required this.onTap});
  final DiscoveredHost host;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: selected ? Rig.accent : Rig.faint, width: selected ? 5.5 : 1.5),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(child: Text(host.name, style: Rig.caption(Rig.ink, 16).copyWith(fontWeight: FontWeight.w600))),
            Text(host.host, style: Rig.figure(14, color: Rig.mute)),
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

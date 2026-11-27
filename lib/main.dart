import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'host/host_page.dart';
import 'host/host_server.dart';
import 'host/sensors.dart';
import 'monitor/monitor_client.dart';
import 'monitor/monitor_page.dart';
import 'monitor/pair_page.dart';
import 'shared/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(Rig.overlay);
  if (Platform.isWindows) {
    final name = Platform.localHostname;
    final hub = SensorHub(hostName: name);
    await hub.start();
    final store = HostStore(HostStore.defaultFile());
    try {
      await store.load();
    } catch (_) {
      // Unreadable state: start fresh; phones pair again.
    }
    final server = HostServer(store: store, snapshots: hub.snapshots, hostName: name);
    runApp(_Shell(child: HostPage(hub: hub, server: server)));
    return;
  }
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final store = await MonitorStore.open();
  runApp(_Shell(child: _PhoneRoot(client: MonitorClient(store))));
}

class _Shell extends StatelessWidget {
  const _Shell({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Rig Monitor',
    debugShowCheckedModeBanner: false,
    theme: Rig.theme(),
    darkTheme: Rig.theme(),
    themeMode: ThemeMode.dark,
    home: AnnotatedRegion<SystemUiOverlayStyle>(value: Rig.overlay, child: child),
  );
}

class _PhoneRoot extends StatefulWidget {
  const _PhoneRoot({required this.client});
  final MonitorClient client;

  @override
  State<_PhoneRoot> createState() => _PhoneRootState();
}

class _PhoneRootState extends State<_PhoneRoot> {
  static const _storage = MethodChannel('rigmon/storage');
  String _label = 'Android phone';
  String? _message;

  @override
  void initState() {
    super.initState();
    _storage.invokeMethod<String>('deviceName').then((name) {
      if (name != null && name.trim().isNotEmpty && mounted) {
        setState(() => _label = name.trim());
      }
    }).catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    final client = widget.client;
    // Swap screens outright: no cross-fade between pairing and monitoring.
    if (client.store.host == null) {
      return PairPage(
        key: const ValueKey('pair'),
        client: client,
        message: _message,
        label: _label,
        onPaired: () => setState(() => _message = null),
      );
    }
    return MonitorPage(
      key: ValueKey(client.store.host!.fingerprint),
      client: client,
      onForgotten: () => setState(() => _message = client.message.value),
    );
  }
}

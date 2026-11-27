import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rig_monitor/host/host_server.dart';
import 'package:rig_monitor/monitor/monitor_client.dart';
import 'package:rig_monitor/shared/protocol.dart';
import 'package:rig_monitor/shared/snapshot.dart';

// Reversible stand-in for DPAPI / Android Keystore.
Future<Uint8List> fakeProtect(Uint8List bytes, bool encrypt) async =>
    Uint8List.fromList(bytes.reversed.toList());

void main() {
  late Directory dir;
  late HostServer server;
  late StreamController<RigSnapshot> feed;
  late MonitorClient client;
  late Timer ticker;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('rigmon');
    feed = StreamController<RigSnapshot>.broadcast();
    final store = HostStore(File('${dir.path}/host.json'), protect: fakeProtect);
    server = HostServer(
      store: store,
      snapshots: feed.stream,
      hostName: 'TEST-PC',
      port: 0,
      discoveryPort: 0,
      allowLoopback: true,
    );
    await server.start();
    var n = 0;
    ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      feed.add(
        RigSnapshot(
          at: DateTime.now(),
          host: 'TEST-PC',
          cpu: CpuReading(tempC: 50.0 + n, load: 12),
          gpu: GpuReading(tempC: 60.0 + n++, vramUsedMb: 900, vramTotalMb: 8188),
          sources: const {'windows', 'nvidia'},
        ),
      );
    });
    final monitorStore = MonitorStore(File('${dir.path}/phone.json'));
    await monitorStore.load();
    client = MonitorClient(monitorStore, protect: fakeProtect, allowLoopback: true);
  });

  tearDown(() async {
    ticker.cancel();
    client.stop();
    await server.stop();
    await feed.close();
    await dir.delete(recursive: true);
  });

  test('pairs with the one-time code and streams pinned snapshots', () async {
    final code = server.openPairing();
    final saved = await client.pair(
      '127.0.0.1:${server.boundPort}',
      code.toLowerCase().replaceAll('-', ' '),
    );
    expect(saved.name, 'TEST-PC');
    expect(saved.fingerprint, server.fingerprint);
    expect(server.pairingOpen, isFalse, reason: 'code is single-use');
    expect(server.store.phones, hasLength(1));
    expect(server.store.phones.single.tokenHash, isNot(contains('.')));

    unawaited(client.run());
    final samples = await client.snapshots.take(3).toList().timeout(
      const Duration(seconds: 10),
    );
    expect(samples.first.host, 'TEST-PC');
    expect(samples.last.gpu.tempC, greaterThan(samples.first.gpu.tempC!));
    expect(samples.first.gpu.vramFraction, closeTo(900 / 8188, 1e-6));
    expect(client.state.value, LinkState.live);
  });

  test('rejects a wrong code and closes pairing after repeated misses', () async {
    server.openPairing();
    for (var i = 0; i < RigProtocol.maxPairingAttempts; i++) {
      await expectLater(
        client.pair('127.0.0.1:${server.boundPort}', '000-000-000'),
        throwsA(isA<FormatException>()),
      );
    }
    expect(server.pairingOpen, isFalse);
    expect(server.store.phones, isEmpty);
  });

  test('a forgotten phone is cut off and told it was removed', () async {
    final code = server.openPairing();
    await client.pair('127.0.0.1:${server.boundPort}', code);
    unawaited(client.run());
    await client.snapshots.first.timeout(const Duration(seconds: 10));
    await server.forget(server.store.phones.single.id);
    await _until(() => client.state.value == LinkState.revoked);
    expect(client.store.host, isNull);
  });

  test('identity and pairings survive a host restart', () async {
    final code = server.openPairing();
    await client.pair('127.0.0.1:${server.boundPort}', code);
    final reloaded = HostStore(File('${dir.path}/host.json'), protect: fakeProtect);
    await reloaded.load();
    expect(reloaded.phones.single.label, 'Android phone');
    final identity = await reloaded.identity();
    expect(RigProtocol.fingerprintFromPem(identity.certificate), server.fingerprint);
  });
}

Future<void> _until(bool Function() test) async {
  final end = DateTime.now().add(const Duration(seconds: 10));
  while (!test()) {
    if (DateTime.now().isAfter(end)) fail('timed out');
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

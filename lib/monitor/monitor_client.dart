import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../shared/protocol.dart';
import '../shared/snapshot.dart';

typedef Protector = Future<Uint8List> Function(Uint8List bytes, bool encrypt);

Future<Uint8List> _keystore(Uint8List bytes, bool encrypt) async {
  const channel = MethodChannel('rigmon/protection');
  final result = await channel.invokeMethod<Uint8List>(
    encrypt ? 'protect' : 'unprotect',
    bytes,
  );
  if (result == null || result.isEmpty) {
    throw StateError('Protected credential unavailable.');
  }
  return result;
}

class SavedHost {
  const SavedHost({
    required this.name,
    required this.host,
    required this.port,
    required this.fingerprint,
    required this.protectedToken,
  });
  final String name;
  final String host;
  final int port;
  final String fingerprint;
  final Uint8List protectedToken;

  String get endpoint => '$host:$port';

  SavedHost withAddress(String host, int port) => SavedHost(
    name: name,
    host: host,
    port: port,
    fingerprint: fingerprint,
    protectedToken: protectedToken,
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'host': host,
    'port': port,
    'fp': fingerprint,
    'token': base64Encode(protectedToken),
  };

  factory SavedHost.fromJson(Map<String, dynamic> json) => SavedHost(
    name: json['name'] as String,
    host: json['host'] as String,
    port: json['port'] as int,
    fingerprint: json['fp'] as String,
    protectedToken: base64Decode(json['token'] as String),
  );
}

class AlertSettings {
  const AlertSettings({
    this.cpuC = 90,
    this.gpuC = 85,
    this.enabled = true,
    this.landscape = true,
  });
  final double cpuC;
  final double gpuC;
  final bool enabled;

  /// Display preference: lock the monitor to landscape for a phone stand.
  final bool landscape;

  AlertSettings copyWith({
    double? cpuC,
    double? gpuC,
    bool? enabled,
    bool? landscape,
  }) => AlertSettings(
    cpuC: cpuC ?? this.cpuC,
    gpuC: gpuC ?? this.gpuC,
    enabled: enabled ?? this.enabled,
    landscape: landscape ?? this.landscape,
  );

  Map<String, dynamic> toJson() => {
    'cpu': cpuC,
    'gpu': gpuC,
    'on': enabled,
    'land': landscape,
  };

  factory AlertSettings.fromJson(Map<String, dynamic> json) => AlertSettings(
    cpuC: (json['cpu'] as num?)?.toDouble() ?? 90,
    gpuC: (json['gpu'] as num?)?.toDouble() ?? 85,
    enabled: json['on'] as bool? ?? true,
    landscape: json['land'] as bool? ?? true,
  );
}

/// Small JSON file in the app's no-backup directory.
class MonitorStore {
  MonitorStore(this.file);
  final File file;

  String deviceId = '';
  SavedHost? host;
  AlertSettings alerts = const AlertSettings();

  static Future<MonitorStore> open() async {
    const channel = MethodChannel('rigmon/storage');
    final dir = await channel.invokeMethod<String>('privateDirectory');
    final store = MonitorStore(
      File('${dir ?? Directory.systemTemp.path}/rig_monitor.json'),
    );
    await store.load();
    return store;
  }

  Future<void> load() async {
    if (await file.exists()) {
      try {
        final json =
            jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        deviceId = json['device'] as String? ?? '';
        host = json['host'] == null
            ? null
            : SavedHost.fromJson((json['host'] as Map).cast());
        alerts = AlertSettings.fromJson(
          (json['alerts'] as Map?)?.cast() ?? const {},
        );
      } catch (_) {
        // A damaged file means pairing again; never crash on start.
      }
    }
    if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(deviceId)) {
      deviceId = RigProtocol.randomId();
      await save();
    }
  }

  Future<void> save() async {
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(
      jsonEncode({
        'v': 1,
        'device': deviceId,
        'host': host?.toJson(),
        'alerts': alerts.toJson(),
      }),
      flush: true,
    );
    await temp.rename(file.path);
  }
}

class DiscoveredHost {
  const DiscoveredHost(this.name, this.host, this.port, this.fingerprint);
  final String name;
  final String host;
  final int port;
  final String? fingerprint;
}

enum LinkState { idle, connecting, live, stale, offline, revoked }

class MonitorClient {
  MonitorClient(
    this.store, {
    Protector? protect,
    this.allowLoopback = false,
    this.discoveryPort = RigProtocol.discoveryPort,
  }) : _protect = protect ?? _keystore;

  final MonitorStore store;
  final Protector _protect;
  final bool allowLoopback;
  final int discoveryPort;
  static const _timeout = Duration(seconds: 8);

  final state = ValueNotifier<LinkState>(LinkState.idle);
  final message = ValueNotifier<String?>(null);
  final _snapshots = StreamController<RigSnapshot>.broadcast();
  Stream<RigSnapshot> get snapshots => _snapshots.stream;

  HttpClient? _client;
  bool _running = false;
  Timer? _staleTimer;
  DateTime? lastSample;

  /// Broadcasts on the LAN for about 1.5 s and collects replying PCs.
  Future<List<DiscoveredHost>> discover({
    Duration wait = const Duration(milliseconds: 1500),
    InternetAddress? target,
  }) async {
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    socket.broadcastEnabled = true;
    final found = <String, DiscoveredHost>{};
    final sub = socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final packet = socket.receive();
      if (packet == null ||
          !RigProtocol.privateIpv4(packet.address, loopback: allowLoopback)) {
        return;
      }
      try {
        final json =
            jsonDecode(utf8.decode(packet.data)) as Map<String, dynamic>;
        if (json['rigmon'] != RigProtocol.version) return;
        final port = json['port'] as int;
        found[packet.address.address] = DiscoveredHost(
          (json['name'] as String? ?? 'PC').trim(),
          packet.address.address,
          port,
          json['fp'] as String?,
        );
      } catch (_) {}
    });
    final query = utf8.encode(RigProtocol.discoveryQuery);
    final to = target ?? InternetAddress('255.255.255.255');
    for (var i = 0; i < 3; i++) {
      try {
        socket.send(query, to, discoveryPort);
      } catch (_) {}
      await Future<void>.delayed(wait ~/ 3);
    }
    await sub.cancel();
    socket.close();
    return found.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  }

  /// Pairs with the PC. The certificate is accepted only for this request; it
  /// is pinned once both sides prove they know the one-time code.
  Future<SavedHost> pair(
    String address,
    String typedCode, {
    String label = 'Android phone',
  }) async {
    final code = RigProtocol.normaliseCode(typedCode);
    if (code == null) {
      throw const FormatException(
        'Enter the 9-character code shown on the PC, like 7KQ-M2X-P9D.',
      );
    }
    final endpoint = RigProtocol.endpoint(address, loopback: allowLoopback);
    final client = HttpClient(
      context: SecurityContext(withTrustedRoots: false)
        ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_2,
    )
      ..connectionTimeout = _timeout
      ..findProxy = ((_) => 'DIRECT');
    try {
      // Learn the certificate first, then pin it for the pairing request. The
      // proof is bound to it, so a swapped certificate cannot pass on the PC.
      final fingerprint = await _probe(endpoint);
      client.badCertificateCallback = (cert, host, port) =>
          host == endpoint.host &&
          port == endpoint.port &&
          RigProtocol.constantTimeEquals(
            fingerprint,
            RigProtocol.fingerprint(cert.der),
          );
      final request = await client
          .postUrl(
            Uri(
              scheme: 'https',
              host: endpoint.host,
              port: endpoint.port,
              path: '/v1/pair',
            ),
          )
          .timeout(_timeout);
      request.followRedirects = false;
      request.headers.contentType = ContentType.json;
      request.write(
        jsonEncode({
          'v': RigProtocol.version,
          'device': store.deviceId,
          'label': label,
          'proof': RigProtocol.pairProof(code, fingerprint, store.deviceId),
        }),
      );
      final response = await request.close().timeout(_timeout);
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw FormatException(switch (response.statusCode) {
          HttpStatus.unauthorized =>
            'That code did not match or has expired. Start pairing again on the PC.',
          HttpStatus.preconditionFailed =>
            'Update Rig Monitor on both devices to the same version.',
          _ => 'The PC refused the pairing request.',
        });
      }
      final body = await _readJson(response);
      final token = body['token'] as String;
      final confirm = body['confirm'] as String;
      if (!RigProtocol.constantTimeEquals(
        confirm,
        RigProtocol.hostProof(code, fingerprint, store.deviceId, token),
      )) {
        throw const FormatException(
          'The PC could not prove it showed that code. Pairing cancelled.',
        );
      }
      final saved = SavedHost(
        name: (body['name'] as String? ?? 'PC').trim(),
        host: endpoint.host,
        port: endpoint.port,
        fingerprint: fingerprint,
        protectedToken: await _protect(
          Uint8List.fromList(utf8.encode(token)),
          true,
        ),
      );
      store.host = saved;
      await store.save();
      return saved;
    } on HandshakeException {
      throw const FormatException(
        'The PC identity changed during pairing. Try again.',
      );
    } on SocketException {
      throw FormatException(
        'Could not reach the PC at ${endpoint.host}:${endpoint.port}. '
        'Check that Rig Monitor is open there and both are on the same Wi-Fi.',
      );
    } on TimeoutException {
      throw const FormatException('The PC did not answer in time.');
    } finally {
      client.close(force: true);
    }
  }

  /// Reads the certificate the PC presents, without sending anything.
  Future<String> _probe(({String host, int port}) endpoint) async {
    final socket = await SecureSocket.connect(
      endpoint.host,
      endpoint.port,
      context: SecurityContext(withTrustedRoots: false)
        ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_2,
      onBadCertificate: (_) => true,
      timeout: _timeout,
    );
    try {
      final cert = socket.peerCertificate;
      if (cert == null) {
        throw const FormatException('The PC did not present an identity.');
      }
      return RigProtocol.fingerprint(cert.der);
    } finally {
      socket.destroy();
    }
  }

  /// Keeps one live stream open, reconnecting with backoff. When the saved
  /// address stops answering it rediscovers the same PC by fingerprint.
  Future<void> run() async {
    if (_running) return;
    _running = true;
    var failures = 0;
    while (_running) {
      final host = store.host;
      if (host == null) {
        state.value = LinkState.idle;
        break;
      }
      state.value = failures == 0 ? LinkState.connecting : LinkState.offline;
      try {
        await _streamFrom(host, () => failures = 0);
      } on _Revoked {
        state.value = LinkState.revoked;
        message.value = 'The PC removed this phone. Pair again to reconnect.';
        store.host = null;
        await store.save();
        break;
      } catch (_) {
        // Fall through to retry.
      }
      if (!_running) break;
      failures++;
      state.value = LinkState.offline;
      if (failures >= 2) {
        try {
          final found = await discover(wait: const Duration(milliseconds: 900));
          final match = found
              .where((h) => h.fingerprint == host.fingerprint)
              .firstOrNull;
          if (match != null &&
              (match.host != host.host || match.port != host.port)) {
            store.host = host.withAddress(match.host, match.port);
            await store.save();
            continue;
          }
        } catch (_) {}
      }
      final wait = Duration(
        milliseconds: [500, 1000, 2000, 4000, 5000][failures.clamp(0, 4)],
      );
      await Future<void>.delayed(wait);
    }
    _running = false;
  }

  Future<void> _streamFrom(SavedHost host, void Function() onLive) async {
    final client = HttpClient(
      context: SecurityContext(withTrustedRoots: false)
        ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_2,
    )
      ..connectionTimeout = _timeout
      ..idleTimeout = const Duration(seconds: 5)
      ..findProxy = ((_) => 'DIRECT');
    client.badCertificateCallback = (cert, h, p) =>
        h == host.host &&
        p == host.port &&
        RigProtocol.constantTimeEquals(
          host.fingerprint,
          RigProtocol.fingerprint(cert.der),
        );
    _client = client;
    try {
      final token = utf8.decode(await _protect(host.protectedToken, false));
      final request = await client
          .postUrl(Uri(scheme: 'https', host: host.host, port: host.port, path: '/v1/stream'))
          .timeout(_timeout);
      request.followRedirects = false;
      request.headers.set('authorization', '${store.deviceId}.$token');
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode({'v': RigProtocol.version}));
      final response = await request.close().timeout(_timeout);
      if (response.statusCode == HttpStatus.unauthorized) {
        await response.drain<void>();
        throw const _Revoked();
      }
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw const FormatException('stream refused');
      }
      message.value = null;
      await for (final line in response
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .timeout(const Duration(seconds: 6))) {
        if (!_running) break;
        if (line.isEmpty || line.length > 64 * 1024) continue;
        final snapshot = RigSnapshot.fromJson(
          jsonDecode(line) as Map<String, dynamic>,
        );
        lastSample = DateTime.now();
        onLive();
        state.value = LinkState.live;
        _armStale();
        _snapshots.add(snapshot);
      }
    } finally {
      _client = null;
      client.close(force: true);
    }
  }

  void _armStale() {
    _staleTimer?.cancel();
    _staleTimer = Timer(const Duration(milliseconds: 3500), () {
      if (state.value == LinkState.live) state.value = LinkState.stale;
    });
  }

  void stop() {
    _running = false;
    _staleTimer?.cancel();
    _client?.close(force: true);
  }

  Future<void> forget() async {
    final host = store.host;
    stop();
    if (host != null) {
      // Best effort: tell the PC, then drop the local credential either way.
      try {
        final client = HttpClient(
          context: SecurityContext(withTrustedRoots: false),
        )..connectionTimeout = const Duration(seconds: 3);
        client.badCertificateCallback = (cert, h, p) =>
            RigProtocol.constantTimeEquals(
              host.fingerprint,
              RigProtocol.fingerprint(cert.der),
            );
        final token = utf8.decode(await _protect(host.protectedToken, false));
        final request = await client.postUrl(
          Uri(scheme: 'https', host: host.host, port: host.port, path: '/v1/unpair'),
        );
        request.headers.set('authorization', '${store.deviceId}.$token');
        request.write(jsonEncode({'v': RigProtocol.version}));
        await (await request.close().timeout(const Duration(seconds: 3)))
            .drain<void>();
        client.close(force: true);
      } catch (_) {}
    }
    store.host = null;
    await store.save();
    state.value = LinkState.idle;
  }

  Future<Map<String, dynamic>> _readJson(Stream<List<int>> chunks) async {
    final builder = BytesBuilder(copy: false);
    await for (final part in chunks.timeout(_timeout)) {
      if (builder.length + part.length > 64 * 1024) {
        throw const FormatException('Response too large.');
      }
      builder.add(part);
    }
    return jsonDecode(utf8.decode(builder.takeBytes())) as Map<String, dynamic>;
  }
}

class _Revoked implements Exception {
  const _Revoked();
}

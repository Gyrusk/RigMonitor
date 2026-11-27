import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../shared/protocol.dart';
import '../shared/snapshot.dart';

typedef Protector = Future<Uint8List> Function(Uint8List bytes, bool encrypt);

Future<Uint8List> _dpapi(Uint8List bytes, bool encrypt) async {
  const channel = MethodChannel('rigmon/protection');
  final result = await channel.invokeMethod<Uint8List>(
    encrypt ? 'protect' : 'unprotect',
    bytes,
  );
  if (result == null || result.isEmpty) {
    throw StateError('Protected key unavailable.');
  }
  return result;
}

class PairedPhone {
  PairedPhone({
    required this.id,
    required this.label,
    required this.tokenHash,
    required this.pairedAt,
    this.lastSeen,
  });
  final String id;
  final String label;
  final String tokenHash;
  final DateTime pairedAt;
  DateTime? lastSeen;

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'tokenHash': tokenHash,
    'pairedAt': pairedAt.millisecondsSinceEpoch,
    'lastSeen': lastSeen?.millisecondsSinceEpoch,
  };

  factory PairedPhone.fromJson(Map<String, dynamic> json) => PairedPhone(
    id: json['id'] as String,
    label: json['label'] as String,
    tokenHash: json['tokenHash'] as String,
    pairedAt: DateTime.fromMillisecondsSinceEpoch(json['pairedAt'] as int),
    lastSeen: json['lastSeen'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(json['lastSeen'] as int),
  );
}

/// State that survives restarts: the TLS identity (private key protected by
/// DPAPI for this Windows user) and paired phones (token hashes only).
class HostStore {
  HostStore(this.file, {Protector? protect}) : _protect = protect ?? _dpapi;
  final File file;
  final Protector _protect;

  String? certificate;
  Uint8List? protectedKey;
  final phones = <PairedPhone>[];

  static File defaultFile() {
    final base =
        Platform.environment['APPDATA'] ?? Directory.systemTemp.path;
    return File('$base${Platform.pathSeparator}RigMonitor'
        '${Platform.pathSeparator}host.json');
  }

  Future<void> load() async {
    if (!await file.exists()) return;
    final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    certificate = json['certificate'] as String?;
    final key = json['key'] as String?;
    protectedKey = key == null ? null : base64Decode(key);
    phones
      ..clear()
      ..addAll([
        for (final row in (json['phones'] as List?) ?? const [])
          PairedPhone.fromJson((row as Map).cast()),
      ]);
  }

  Future<void> _pending = Future.value();

  /// Saves are queued so two writers never race on the temp file.
  Future<void> save() => _pending = _pending
      .then((_) => _write())
      .catchError((Object _) {});

  Future<void> flush() => _pending;

  Future<void> _write() async {
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(
      jsonEncode({
        'v': 1,
        'certificate': certificate,
        'key': protectedKey == null ? null : base64Encode(protectedKey!),
        'phones': [for (final p in phones) p.toJson()],
      }),
      flush: true,
    );
    await temp.rename(file.path);
  }

  Future<({String certificate, Uint8List key})> identity() async {
    if (certificate == null || protectedKey == null) {
      final generated = await Isolate.run(() {
        final pair = CryptoUtils.generateRSAKeyPair(keySize: 2048);
        final privateKey = pair.privateKey as RSAPrivateKey;
        final publicKey = pair.publicKey as RSAPublicKey;
        final request = X509Utils.generateRsaCsrPem(
          {'CN': 'Rig Monitor host'},
          privateKey,
          publicKey,
        );
        return (
          certificate: X509Utils.generateSelfSignedCertificate(
            privateKey,
            request,
            3650,
            serialNumber: '1',
          ),
          key: CryptoUtils.encodeRSAPrivateKeyToPem(privateKey),
        );
      });
      certificate = generated.certificate;
      protectedKey = await _protect(
        Uint8List.fromList(utf8.encode(generated.key)),
        true,
      );
      await save();
    }
    return (
      certificate: certificate!,
      key: await _protect(protectedKey!, false),
    );
  }
}

/// TLS server the phone streams from, plus UDP discovery on the LAN.
class HostServer {
  HostServer({
    required this.store,
    required this.snapshots,
    required this.hostName,
    this.port = RigProtocol.tlsPort,
    this.discoveryPort = RigProtocol.discoveryPort,
    this.allowLoopback = false,
  });

  final HostStore store;
  final Stream<RigSnapshot> snapshots;
  final String hostName;
  final int port;
  final int discoveryPort;
  final bool allowLoopback;

  HttpServer? _server;
  RawDatagramSocket? _discovery;
  String? _fingerprint;
  String? _code;
  DateTime? _codeExpires;
  int _attempts = 0;
  final _streams = <String, int>{};

  /// Bumped whenever pairing state, phones or live streams change.
  final changes = ValueNotifier<int>(0);

  String? get fingerprint => _fingerprint;
  String? get pairingCode => pairingOpen ? _code : null;
  DateTime? get pairingExpires => pairingOpen ? _codeExpires : null;
  bool get pairingOpen =>
      _code != null && _codeExpires!.isAfter(DateTime.now());
  bool isStreaming(String phoneId) => (_streams[phoneId] ?? 0) > 0;
  bool get running => _server != null;

  Future<List<String>> addresses() async => [
    for (final network in await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    ))
      for (final address in network.addresses)
        if (RigProtocol.privateIpv4(address, loopback: allowLoopback))
          address.address,
  ];

  Future<void> start() async {
    if (_server != null) return;
    final identity = await store.identity();
    _fingerprint = RigProtocol.fingerprintFromPem(identity.certificate);
    final context = SecurityContext(withTrustedRoots: false)
      ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_2
      ..useCertificateChainBytes(utf8.encode(identity.certificate))
      ..usePrivateKeyBytes(identity.key);
    final server = await HttpServer.bindSecure(
      InternetAddress.anyIPv4,
      port,
      context,
      shared: false,
    );
    server.idleTimeout = const Duration(seconds: 30);
    _server = server;
    server.listen(_serve, onError: (_) {});
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
      );
      _discovery = socket;
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final packet = socket.receive();
        if (packet == null ||
            !RigProtocol.privateIpv4(packet.address, loopback: allowLoopback) ||
            utf8.decode(packet.data, allowMalformed: true) !=
                RigProtocol.discoveryQuery) {
          return;
        }
        socket.send(
          utf8.encode(
            jsonEncode({
              'rigmon': RigProtocol.version,
              'name': hostName,
              'port': server.port,
              'fp': _fingerprint,
            }),
          ),
          packet.address,
          packet.port,
        );
      });
    } on SocketException {
      // Discovery is a convenience; the phone can type the address instead.
    }
    _changed();
  }

  int get boundPort => _server?.port ?? port;

  String openPairing() {
    _code = RigProtocol.newPairingCode();
    _codeExpires = DateTime.now().add(RigProtocol.pairingWindow);
    _attempts = 0;
    _changed();
    return _code!;
  }

  void closePairing() {
    _code = null;
    _codeExpires = null;
    _changed();
  }

  Future<void> forget(String phoneId) async {
    store.phones.removeWhere((phone) => phone.id == phoneId);
    await store.save();
    _changed();
  }

  Future<void> stop() async {
    _discovery?.close();
    _discovery = null;
    final server = _server;
    _server = null;
    await server?.close(force: true);
    await store.flush();
    _changed();
  }

  void _changed() => changes.value++;

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    response.headers.contentType = ContentType.json;
    response.headers.set('cache-control', 'no-store');
    final remote = request.connectionInfo?.remoteAddress;
    final path = request.uri.path;
    try {
      if (remote == null ||
          !RigProtocol.privateIpv4(remote, loopback: allowLoopback) ||
          request.method != 'POST' ||
          !const ['/v1/pair', '/v1/stream', '/v1/unpair'].contains(path)) {
        response.statusCode = HttpStatus.notFound;
        await response.close();
        return;
      }
      final body = await _read(request);
      if (body['v'] != RigProtocol.version) {
        response.statusCode = HttpStatus.preconditionFailed;
        await response.close();
        return;
      }
      if (path == '/v1/pair') return await _pair(body, response);

      final parts = (request.headers.value('authorization') ?? '').split('.');
      final phone = parts.length == 2
          ? store.phones.where((p) => p.id == parts[0]).firstOrNull
          : null;
      if (phone == null ||
          !RigProtocol.constantTimeEquals(
            phone.tokenHash,
            RigProtocol.hashToken(parts[1]),
          )) {
        response.statusCode = HttpStatus.unauthorized;
        await response.close();
        return;
      }
      if (path == '/v1/unpair') {
        await forget(phone.id);
        response.write('{}');
        await response.close();
        return;
      }
      await _stream(phone, response);
    } catch (_) {
      try {
        response.statusCode = HttpStatus.badRequest;
        await response.close();
      } catch (_) {}
    }
  }

  Future<void> _pair(Map<String, dynamic> body, HttpResponse response) async {
    final device = body['device'] as String? ?? '';
    final label = (body['label'] as String? ?? 'Phone').trim();
    final proof = body['proof'] as String? ?? '';
    final code = _code;
    if (!pairingOpen ||
        code == null ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(device) ||
        label.isEmpty ||
        label.length > 60) {
      response.statusCode = HttpStatus.unauthorized;
      await response.close();
      return;
    }
    final expected = RigProtocol.pairProof(code, _fingerprint!, device);
    if (!RigProtocol.constantTimeEquals(expected, proof)) {
      _attempts++;
      if (_attempts >= RigProtocol.maxPairingAttempts) closePairing();
      response.statusCode = HttpStatus.unauthorized;
      await response.close();
      return;
    }
    final token = RigProtocol.randomToken();
    store.phones
      ..removeWhere((p) => p.id == device)
      ..add(
        PairedPhone(
          id: device,
          label: label,
          tokenHash: RigProtocol.hashToken(token),
          pairedAt: DateTime.now(),
        ),
      );
    await store.save();
    closePairing();
    response.write(
      jsonEncode({
        'name': hostName,
        'token': token,
        'confirm': RigProtocol.hostProof(code, _fingerprint!, device, token),
      }),
    );
    await response.close();
  }

  /// Newline-delimited JSON: one snapshot per second until the phone leaves.
  Future<void> _stream(PairedPhone phone, HttpResponse response) async {
    response.headers.contentType = ContentType('application', 'x-ndjson');
    response.bufferOutput = false;
    _streams[phone.id] = (_streams[phone.id] ?? 0) + 1;
    phone.lastSeen = DateTime.now();
    _changed();
    final done = Completer<void>();
    late final StreamSubscription<RigSnapshot> subscription;
    var saved = DateTime.now();
    subscription = snapshots.listen(
      (snapshot) async {
        try {
          response.write('${jsonEncode(snapshot.toJson())}\n');
          await response.flush();
          phone.lastSeen = snapshot.at;
          if (_server != null &&
              snapshot.at.difference(saved) > const Duration(minutes: 1)) {
            saved = snapshot.at;
            unawaited(store.save());
          }
        } catch (_) {
          if (!done.isCompleted) done.complete();
        }
      },
      onDone: () {
        if (!done.isCompleted) done.complete();
      },
    );
    // Revoked phones are cut off at once.
    final revoked = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!store.phones.any((p) => p.id == phone.id) && !done.isCompleted) {
        done.complete();
      }
    });
    unawaited(response.done.then((_) {}, onError: (_) {}).whenComplete(() {
      if (!done.isCompleted) done.complete();
    }));
    await done.future;
    revoked.cancel();
    await subscription.cancel();
    _streams[phone.id] = (_streams[phone.id] ?? 1) - 1;
    if (_server != null) unawaited(store.save());
    _changed();
    try {
      await response.close();
    } catch (_) {}
  }

  Future<Map<String, dynamic>> _read(Stream<List<int>> chunks) async {
    final builder = BytesBuilder(copy: false);
    await for (final part in chunks.timeout(const Duration(seconds: 10))) {
      if (builder.length + part.length > 16 * 1024) {
        throw const FormatException('Request too large.');
      }
      builder.add(part);
    }
    return jsonDecode(utf8.decode(builder.takeBytes())) as Map<String, dynamic>;
  }
}

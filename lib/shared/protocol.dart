import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Wire constants shared by the Windows host and the Android monitor.
abstract final class RigProtocol {
  static const version = 1;
  static const tlsPort = 37270;
  static const discoveryPort = 37271;
  static const discoveryQuery = 'RIGMON1?';
  static const pairingWindow = Duration(minutes: 3);
  static const maxPairingAttempts = 5;
  static const sampleInterval = Duration(seconds: 1);

  /// Crockford-style base32 without I, L, O, U so codes are easy to read aloud.
  static const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  /// A 45-bit one-time code shown on the PC, formatted as `XXX-XXX-XXX`.
  static String newPairingCode([Random? random]) {
    final source = random ?? Random.secure();
    final chars = List.generate(
      9,
      (_) => _alphabet[source.nextInt(_alphabet.length)],
    );
    return '${chars.sublist(0, 3).join()}-${chars.sublist(3, 6).join()}-'
        '${chars.sublist(6).join()}';
  }

  /// Normalises what a person typed: case, spaces, dashes and look-alikes.
  static String? normaliseCode(String input) {
    final cleaned = input
        .toUpperCase()
        .replaceAll(RegExp(r'[\s-]'), '')
        .replaceAll('O', '0')
        .replaceAll(RegExp('[IL]'), '1');
    if (cleaned.length != 9) return null;
    for (final unit in cleaned.split('')) {
      if (!_alphabet.contains(unit)) return null;
    }
    return '${cleaned.substring(0, 3)}-${cleaned.substring(3, 6)}-'
        '${cleaned.substring(6)}';
  }

  /// SHA-256 of a certificate's DER bytes, as lowercase hex.
  static String fingerprint(List<int> der) => sha256.convert(der).toString();

  static String fingerprintFromPem(String pem) => fingerprint(
    base64Decode(
      pem
          .split(RegExp(r'\r?\n'))
          .where((row) => row.isNotEmpty && !row.startsWith('---'))
          .join(),
    ),
  );

  /// Short form people can compare between both screens.
  static String shortFingerprint(String hex) {
    final upper = hex.toUpperCase();
    return [for (var i = 0; i < 16; i += 4) upper.substring(i, i + 4)].join(' ');
  }

  /// Proof from the phone that it knows the code *and* saw this host
  /// certificate. A man in the middle presents another certificate, so its
  /// relayed proof fails on the real PC.
  static String pairProof(String code, String fingerprint, String device) =>
      _mac(code, 'rigmon-pair|$fingerprint|$device');

  /// Proof from the PC that it knows the code, bound to the issued token.
  static String hostProof(
    String code,
    String fingerprint,
    String device,
    String token,
  ) => _mac(code, 'rigmon-host|$fingerprint|$device|$token');

  static String _mac(String key, String message) =>
      Hmac(sha256, utf8.encode(key)).convert(utf8.encode(message)).toString();

  static String hashToken(String token) =>
      sha256.convert(utf8.encode('rigmon-token|$token')).toString();

  static String randomToken() {
    final random = Random.secure();
    return base64UrlEncode(List.generate(32, (_) => random.nextInt(256)));
  }

  static String randomId() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static bool privateIpv4(InternetAddress address, {bool loopback = false}) {
    if (address.type != InternetAddressType.IPv4) return false;
    if (address.isLoopback) return loopback;
    final bytes = address.rawAddress;
    return bytes[0] == 10 ||
        bytes[0] == 192 && bytes[1] == 168 ||
        bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31;
  }

  /// Parses `a.b.c.d[:port]` typed on the phone into a private endpoint.
  static ({String host, int port}) endpoint(
    String input, {
    bool loopback = false,
  }) {
    final text = input.trim();
    final parsed = Uri.tryParse(
      'https://${text.contains(':') ? text : '$text:$tlsPort'}',
    );
    final address = parsed == null
        ? null
        : InternetAddress.tryParse(parsed.host);
    if (parsed == null ||
        address == null ||
        !privateIpv4(address, loopback: loopback) ||
        parsed.port < 1 ||
        parsed.port > 65535 ||
        parsed.userInfo.isNotEmpty ||
        parsed.path.isNotEmpty ||
        parsed.hasQuery ||
        parsed.hasFragment) {
      throw const FormatException(
        'Enter the private IPv4 address shown in Rig Monitor on the PC.',
      );
    }
    return (host: address.address, port: parsed.port);
  }

  static bool constantTimeEquals(String left, String right) {
    if (left.length != right.length) return false;
    var difference = 0;
    for (var i = 0; i < left.length; i++) {
      difference |= left.codeUnitAt(i) ^ right.codeUnitAt(i);
    }
    return difference == 0;
  }
}

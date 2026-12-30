import 'dart:convert';
import 'dart:typed_data';

import 'package:asn1lib/asn1lib.dart';
import 'package:pointycastle/export.dart';

import '../core/errors.dart';
import 'openapi_config.dart';

/// Pure-Dart implementation of the car APK's `SignUtils.java`:
/// sorts parameters (excluding `sign`) lexicographically, joins as `k=v&...`,
/// and signs the UTF-8 bytes with PKCS#1 v1.5 `SHA256withRSA` (Base64).
class OpenApiSigner {
  OpenApiSigner({String? privateKeyPkcs8Base64})
    : _rawKey = privateKeyPkcs8Base64 ?? OpenApiConfig.rsaPrivateKeyPkcs8Base64;

  final String _rawKey;
  RSAPrivateKey? _privateKey;

  /// ASN.1 DER DigestInfo prefix for SHA-256 (PKCS#1 v1.5).
  static const String _sha256OidHex = '0609608648016503040201';

  /// Builds the canonical signing string matching `SignUtils.getSignCheckContent`.
  static String buildContent(Map<String, String> params) {
    final keys = params.keys.where((k) => k != 'sign').toList()..sort();
    return [for (final key in keys) '$key=${params[key]}'].join('&');
  }

  /// Signs [params] and returns the Base64-encoded signature (no newlines).
  String sign(Map<String, String> params) {
    final key = _resolveKey();
    final content = buildContent(params);
    final signer = RSASigner(SHA256Digest(), _sha256OidHex)
      ..init(true, PrivateKeyParameter<RSAPrivateKey>(key));
    final sig = signer.generateSignature(
      Uint8List.fromList(utf8.encode(content)),
    );
    return base64Encode(sig.bytes);
  }

  RSAPrivateKey _resolveKey() {
    final cached = _privateKey;
    if (cached != null) return cached;
    final trimmed = _rawKey.trim();
    if (trimmed.isEmpty) {
      throw const ApiException(
        null,
        '缺少 OpenAPI 凭证，请使用 --dart-define-from-file=.env.openapi 或 scripts/run.sh 构建运行',
      );
    }
    return _privateKey = _parsePkcs8PrivateKey(trimmed);
  }

  /// Parses a Base64 PKCS#8 `PrivateKeyInfo` DER blob into [RSAPrivateKey].
  static RSAPrivateKey _parsePkcs8PrivateKey(String pkcs8Base64) {
    final cleaned = pkcs8Base64.replaceAll(RegExp(r'\s+'), '');
    final topLevel = ASN1Parser(base64Decode(cleaned)).nextObject();
    if (topLevel is! ASN1Sequence || topLevel.elements.length < 3) {
      throw const FormatException('Invalid PKCS#8 PrivateKeyInfo');
    }
    final keyOctet = topLevel.elements[2] as ASN1OctetString;
    final rsaSeq = ASN1Parser(keyOctet.contentBytes()).nextObject();
    if (rsaSeq is! ASN1Sequence || rsaSeq.elements.length < 6) {
      throw const FormatException('Invalid PKCS#1 RSAPrivateKey');
    }
    BigInt intAt(int i) => (rsaSeq.elements[i] as ASN1Integer).valueAsBigInteger;
    return RSAPrivateKey(
      intAt(1), // modulus (n)
      intAt(3), // privateExponent (d)
      intAt(4), // prime1 (p)
      intAt(5), // prime2 (q)
    );
  }
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../core/errors.dart';
import 'openapi_config.dart';

/// Zero-bloat pure-Dart implementation of the car APK's `SignUtils.java`:
/// sorts parameters (excluding `sign`) lexicographically, joins as `k=v&...`,
/// and signs the UTF-8 bytes with PKCS#1 v1.5 `SHA256withRSA` (Base64) using
/// CRT-accelerated `BigInt.modPow`.
class OpenApiSigner {
  OpenApiSigner({String? privateKeyPkcs8Base64})
    : _rawKey = privateKeyPkcs8Base64 ?? OpenApiConfig.rsaPrivateKeyPkcs8Base64;

  final String _rawKey;
  _RsaPrivateKey? _privateKey;

  /// ASN.1 DER DigestInfo prefix for SHA-256 (PKCS#1 v1.5, RFC 8017 §9.2).
  static final Uint8List _sha256DigestInfoPrefix = Uint8List.fromList(const [
    0x30, 0x31, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86,
    0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x01, 0x05,
    0x00, 0x04, 0x20,
  ]);

  /// Builds the canonical signing string matching `SignUtils.getSignCheckContent`.
  static String buildContent(Map<String, String> params) {
    final keys = params.keys.where((k) => k != 'sign').toList()..sort();
    final buffer = StringBuffer();
    for (var i = 0; i < keys.length; i++) {
      if (i > 0) buffer.write('&');
      final key = keys[i];
      buffer
        ..write(key)
        ..write('=')
        ..write(params[key]);
    }
    return buffer.toString();
  }

  /// Signs [params] and returns the Base64-encoded signature (no newlines).
  String sign(Map<String, String> params) {
    final key = _resolveKey();
    final content = buildContent(params);
    final hash = sha256.convert(utf8.encode(content)).bytes;

    final k = key.byteLength;
    final tLen = _sha256DigestInfoPrefix.length + hash.length;
    final psLen = k - tLen - 3;
    if (psLen < 8) {
      throw const FormatException('RSA key too short for SHA-256 PKCS#1 v1.5');
    }

    final em = Uint8List(k);
    em[0] = 0x00;
    em[1] = 0x01;
    em.fillRange(2, 2 + psLen, 0xFF);
    em[2 + psLen] = 0x00;
    em.setRange(3 + psLen, 3 + psLen + _sha256DigestInfoPrefix.length, _sha256DigestInfoPrefix);
    em.setRange(3 + psLen + _sha256DigestInfoPrefix.length, k, hash);

    final m = _bytesToBigInt(em);
    final s = key.signRaw(m);
    return base64Encode(_bigIntToBytes(s, k));
  }

  _RsaPrivateKey _resolveKey() {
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

  /// Parses a Base64 PKCS#8 `PrivateKeyInfo` DER blob into [_RsaPrivateKey].
  static _RsaPrivateKey _parsePkcs8PrivateKey(String pkcs8Base64) {
    final cleaned = pkcs8Base64.replaceAll(RegExp(r'\s+'), '');
    final top = _DerReader(base64Decode(cleaned)).readTag(0x30);
    final topReader = _DerReader(top);
    topReader.readTag(0x02); // version
    topReader.readTag(0x30); // algorithmIdentifier
    final keyOctets = topReader.readTag(0x04); // privateKey OCTET STRING

    final rsaSeq = _DerReader(keyOctets).readTag(0x30);
    final rsa = _DerReader(rsaSeq);
    rsa.readTag(0x02); // version
    final n = _bytesToBigInt(rsa.readTag(0x02));
    rsa.readTag(0x02); // publicExponent (e)
    final d = _bytesToBigInt(rsa.readTag(0x02));
    final p = _bytesToBigInt(rsa.readTag(0x02));
    final q = _bytesToBigInt(rsa.readTag(0x02));
    final dP = rsa.hasMore
        ? _bytesToBigInt(rsa.readTag(0x02))
        : d % (p - BigInt.one);
    final dQ = rsa.hasMore
        ? _bytesToBigInt(rsa.readTag(0x02))
        : d % (q - BigInt.one);
    final qInv = rsa.hasMore
        ? _bytesToBigInt(rsa.readTag(0x02))
        : q.modInverse(p);
    return _RsaPrivateKey(n: n, p: p, q: q, dP: dP, dQ: dQ, qInv: qInv);
  }

  static BigInt _bytesToBigInt(Uint8List bytes) {
    var result = BigInt.zero;
    for (var i = 0; i < bytes.length; i++) {
      result = (result << 8) | BigInt.from(bytes[i]);
    }
    return result;
  }

  static Uint8List _bigIntToBytes(BigInt value, int length) {
    final out = Uint8List(length);
    var v = value;
    for (var i = length - 1; i >= 0; i--) {
      out[i] = (v & _byteMask).toInt();
      v >>= 8;
    }
    return out;
  }

  static final BigInt _byteMask = BigInt.from(0xFF);
}

class _RsaPrivateKey {
  _RsaPrivateKey({
    required this.n,
    required this.p,
    required this.q,
    required this.dP,
    required this.dQ,
    required this.qInv,
  }) : byteLength = (n.bitLength + 7) >> 3;

  final BigInt n;
  final BigInt p;
  final BigInt q;
  final BigInt dP;
  final BigInt dQ;
  final BigInt qInv;
  final int byteLength;

  BigInt signRaw(BigInt m) {
    final m1 = (m % p).modPow(dP, p);
    final m2 = (m % q).modPow(dQ, q);
    var h = ((m1 - m2) * qInv) % p;
    if (h.isNegative) h += p;
    return m2 + q * h;
  }
}

/// Minimal ASN.1 DER cursor for PKCS#8 / PKCS#1 RSA private keys.
class _DerReader {
  _DerReader(this._bytes);

  final Uint8List _bytes;
  int _pos = 0;

  bool get hasMore => _pos < _bytes.length;

  Uint8List readTag(int expectedTag) {
    if (_pos >= _bytes.length || _bytes[_pos] != expectedTag) {
      throw FormatException(
        'Invalid DER: expected tag 0x${expectedTag.toRadixString(16)} at $_pos',
      );
    }
    _pos++;
    final length = _readLength();
    if (_pos + length > _bytes.length) {
      throw const FormatException('Invalid DER: truncated value');
    }
    final slice = Uint8List.sublistView(_bytes, _pos, _pos + length);
    _pos += length;
    return slice;
  }

  int _readLength() {
    if (_pos >= _bytes.length) {
      throw const FormatException('Invalid DER: missing length');
    }
    final first = _bytes[_pos++];
    if ((first & 0x80) == 0) return first;
    final count = first & 0x7F;
    if (count == 0 || count > 4 || _pos + count > _bytes.length) {
      throw const FormatException('Invalid DER: unsupported length');
    }
    var len = 0;
    for (var i = 0; i < count; i++) {
      len = (len << 8) | _bytes[_pos++];
    }
    return len;
  }
}

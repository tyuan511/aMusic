import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../core/errors.dart';
import 'openapi_config.dart';
import 'openapi_signer.dart';

/// Persistent device identity sent inside the OpenAPI `device` field.
class DeviceProfile {
  DeviceProfile({
    required this.deviceId,
    this.os = OpenApiConfig.os,
    this.osver = '14',
    this.appver = OpenApiConfig.appVer,
    this.channel = OpenApiConfig.channel,
    this.sdkVer = OpenApiConfig.sdkVer,
    this.brand = 'netease',
    this.model = 'car',
  });

  final String deviceId;
  final String os;
  final String osver;
  final String appver;
  final String channel;
  final String sdkVer;
  final String brand;
  final String model;

  static final Random _random = Random.secure();
  String? _cachedDeviceHeaderJson;

  factory DeviceProfile.generate() {
    final id = List.generate(
      16,
      (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join().toUpperCase();
    return DeviceProfile(deviceId: id);
  }

  factory DeviceProfile.fromJson(Map<String, dynamic> json) => DeviceProfile(
    deviceId: (json['deviceId'] as String?)?.isNotEmpty == true
        ? json['deviceId'] as String
        : DeviceProfile.generate().deviceId,
    os: json['os'] as String? ?? OpenApiConfig.os,
    osver: json['osver'] as String? ?? '14',
    appver: json['appver'] as String? ?? OpenApiConfig.appVer,
    channel: json['channel'] as String? ?? OpenApiConfig.channel,
    sdkVer: json['sdkVer'] as String? ?? OpenApiConfig.sdkVer,
    brand: json['brand'] as String? ?? 'netease',
    model: json['model'] as String? ?? 'car',
  );

  Map<String, dynamic> toJson() => {
    'deviceId': deviceId,
    'os': os,
    'osver': osver,
    'appver': appver,
    'channel': channel,
    'sdkVer': sdkVer,
    'brand': brand,
    'model': model,
  };

  /// Cached JSON payload sent on every OpenAPI call (fields are immutable).
  String toDeviceHeaderJson() => _cachedDeviceHeaderJson ??= jsonEncode({
    'channel': channel,
    'deviceId': deviceId,
    'deviceType': OpenApiConfig.deviceType,
    'appVer': appver,
    'os': os,
    'osVer': osver,
    'brand': brand,
    'model': model,
    'clientIp': '1.1.1.1',
    'sdkVer': sdkVer,
  });
}

/// Persisted OpenAPI token pair (anonymous or signed-in user).
class OpenApiTokens {
  const OpenApiTokens({
    required this.accessToken,
    this.refreshToken,
    this.expireTimeMs = 0,
    this.isAnonymous = true,
  });

  final String accessToken;
  final String? refreshToken;
  final int expireTimeMs;
  final bool isAnonymous;

  bool get isEmpty => accessToken.isEmpty;

  /// Treat token as expired 60 s early to avoid edge-of-window failures.
  bool get isExpired {
    if (expireTimeMs <= 0) return false;
    return DateTime.now().millisecondsSinceEpoch >= expireTimeMs - 60 * 1000;
  }

  Map<String, dynamic> toJson() => {
    'accessToken': accessToken,
    if (refreshToken != null) 'refreshToken': refreshToken,
    'expireTimeMs': expireTimeMs,
    'isAnonymous': isAnonymous,
  };

  static OpenApiTokens? fromJson(Map<String, dynamic>? json) {
    if (json == null) return null;
    final token = json['accessToken'] as String?;
    if (token == null || token.isEmpty) return null;
    return OpenApiTokens(
      accessToken: token,
      refreshToken: json['refreshToken'] as String?,
      expireTimeMs: (json['expireTimeMs'] as num?)?.toInt() ?? 0,
      isAnonymous: json['isAnonymous'] as bool? ?? true,
    );
  }
}

/// Pure stdlib `dart:io` HTTP client for the official NetEase Cloud Music car
/// OpenAPI stack (`https://openapi.music.163.com/openapi/...`).
///
/// Mirrors the APK's OkHttp interceptor chain:
/// * `hd/o.java`: injects `appId`, `signType`, `timestamp`, `bizContent`,
///   `device`, optional `accessToken`, and `sign` (`SHA256withRSA`).
/// * `hd/h.java` + `UserInterceptor.java`: auto anonymous token, refresh on
///   expiry or `1406`/`1408`.
/// * `hd/r.java`: 10 s timeout, no retry on streaming paths, exponential
///   backoff on idempotent paths.
class OpenApiClient {
  OpenApiClient({
    required this.device,
    OpenApiTokens? initialTokens,
    this.onTokensChanged,
    this.onSessionExpired,
    OpenApiSigner? signer,
    HttpClient? httpClient,
  }) : _tokens = initialTokens,
       _signer = signer ?? OpenApiSigner(),
       _http =
           httpClient ??
           (HttpClient()
             ..connectionTimeout = _timeout
             ..idleTimeout = const Duration(seconds: 30)
             ..autoUncompress = true
             ..maxConnectionsPerHost = 8);

  static const Duration _timeout = Duration(seconds: 10);
  static const String _userAgent =
      'NeteaseMusic/${OpenApiConfig.appVer}(${OpenApiConfig.versionCode});${OpenApiConfig.os}';

  final DeviceProfile device;
  final void Function(OpenApiTokens? tokens)? onTokensChanged;
  void Function()? onSessionExpired;
  final OpenApiSigner _signer;
  final HttpClient _http;

  OpenApiTokens? _tokens;
  int _serverTimeOffsetMs = 0;
  Completer<void>? _tokenLock;

  /// Streaming and non-idempotent paths that must never be retried (`hd/r.java`).
  static const Set<String> _noRetryPaths = {
    '/openapi/music/basic/batch/song/playurl/get',
    '/openapi/music/basic/song/detail/get/v2',
    '/openapi/music/basic/song/playurl/get/v2',
    '/openapi/music/basic/play/data/record',
    '/openapi/music/basic/oauth2/login/anonymous',
  };

  OpenApiTokens? get tokens => _tokens;

  bool get hasUserToken => _tokens != null && !_tokens!.isAnonymous;

  int get nowMs => DateTime.now().millisecondsSinceEpoch + _serverTimeOffsetMs;

  void _setTokens(OpenApiTokens? next) {
    _tokens = next;
    onTokensChanged?.call(next);
  }

  /// Stores a user token pair returned by QR login.
  void setUserToken({
    required String accessToken,
    String? refreshToken,
    int? expireTimeMs,
  }) {
    _setTokens(
      OpenApiTokens(
        accessToken: accessToken,
        refreshToken: refreshToken,
        expireTimeMs: expireTimeMs ?? 0,
        isAnonymous: false,
      ),
    );
  }

  /// Drops the current tokens (sign-out). The next request lazily fetches an
  /// anonymous token.
  void clearTokens() => _setTokens(null);

  /// Refreshes the current token using `refreshToken`, or falls back to
  /// anonymous login when no refresh token works.
  Future<bool> refreshOrAcquireToken({
    bool force = false,
    bool allowAnonymousFallback = true,
  }) async {
    if (_tokenLock != null) {
      await _tokenLock!.future;
      if (!force && _tokens != null && !_tokens!.isExpired) return true;
    }
    final lock = Completer<void>();
    _tokenLock = lock;
    try {
      if (!force && _tokens != null && !_tokens!.isExpired) return true;

      final wasUser = hasUserToken;
      final refresh = _tokens?.refreshToken;
      if (refresh != null && refresh.isNotEmpty) {
        final refreshed = await _tryRefresh(refresh);
        if (refreshed) return true;
      }

      if (wasUser && !allowAnonymousFallback) {
        return false;
      }

      await _anonymousLogin();
      return !wasUser;
    } finally {
      _tokenLock = null;
      lock.complete();
    }
  }

  /// Explicitly refreshes the user token. Returns `false` if unavailable or
  /// rejected.
  Future<bool> refreshUserToken() async {
    final refresh = _tokens?.refreshToken;
    if (!hasUserToken || refresh == null || refresh.isEmpty) return false;
    return _tryRefresh(refresh);
  }

  Future<bool> _tryRefresh(String refreshToken) async {
    try {
      final body = await _postRaw(
        '/openapi/music/basic/user/oauth2/token/refresh/v2',
        {
          'clientId': OpenApiConfig.appId,
          'clientSecret': OpenApiConfig.appSecret,
          'refreshToken': refreshToken,
        },
        includeToken: false,
      );
      final code = (body['code'] as num?)?.toInt();
      if (code != 200) return false;
      final data = body['data'];
      if (data is! Map) return false;
      final token = data['accessToken'] as String?;
      if (token == null || token.isEmpty) return false;
      final nextRefresh = data['refreshToken'] as String? ?? refreshToken;
      final expireMs = _parseExpireTimeMs(data);
      _setTokens(
        OpenApiTokens(
          accessToken: token,
          refreshToken: nextRefresh,
          expireTimeMs: expireMs,
          isAnonymous: _tokens?.isAnonymous ?? false,
        ),
      );
      return true;
    } on AppException {
      return false;
    }
  }

  Future<void> _anonymousLogin() async {
    final body = await _postRaw(
      '/openapi/music/basic/oauth2/login/anonymous',
      {'clientId': OpenApiConfig.appId},
      includeToken: false,
    );
    final code = (body['code'] as num?)?.toInt();
    if (code != 200) {
      final msg = body['message'] ?? body['msg'];
      throw ApiException.fromCode(code, msg?.toString());
    }
    final data = body['data'];
    if (data is! Map) {
      throw const ApiException(null, '获取匿名令牌失败');
    }
    final token = data['accessToken'] as String?;
    if (token == null || token.isEmpty) {
      throw const ApiException(null, '获取匿名令牌失败');
    }
    _setTokens(
      OpenApiTokens(
        accessToken: token,
        refreshToken: data['refreshToken'] as String?,
        expireTimeMs: _parseExpireTimeMs(data),
        isAnonymous: true,
      ),
    );
  }

  int _parseExpireTimeMs(Map<dynamic, dynamic> data) {
    final abs = (data['expiresTime'] as num?)?.toInt();
    if (abs != null && abs > 1000000000000) return abs;
    final rel = (data['expireTime'] as num?)?.toInt();
    if (rel != null && rel > 0) {
      return rel > 1000000000000 ? rel : nowMs + rel * 1000;
    }
    return 0;
  }

  /// Sends a signed POST request to [path] with [bizParams] JSON-encoded into
  /// `bizContent`. Handles lazy token init and `1406`/`1408` replay.
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> bizParams, {
    bool requireToken = true,
  }) async {
    if (requireToken &&
        (_tokens == null || _tokens!.isEmpty || _tokens!.isExpired)) {
      await refreshOrAcquireToken();
    }

    var body = await _postRaw(path, bizParams, includeToken: requireToken);
    final code = (body['code'] as num?)?.toInt();

    if (requireToken && (code == 1406 || code == 1408)) {
      final wasUser = hasUserToken;
      await refreshOrAcquireToken(force: true);
      if (wasUser && !hasUserToken) {
        onSessionExpired?.call();
      }
      body = await _postRaw(path, bizParams, includeToken: requireToken);
    }

    return body;
  }

  Future<Map<String, dynamic>> _postRaw(
    String path,
    Map<String, dynamic> bizParams, {
    required bool includeToken,
  }) async {
    final maxAttempts = _noRetryPaths.contains(path) ? 1 : 3;
    AppException? lastError;

    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      if (attempt > 0) {
        final delaySec = min(1 << (attempt - 1), 10);
        await Future<void>.delayed(Duration(seconds: delaySec));
      }

      final params = <String, String>{
        'appId': OpenApiConfig.appId,
        'signType': 'RSA_SHA256',
        'timestamp': '$nowMs',
        'bizContent': jsonEncode(bizParams),
        'device': device.toDeviceHeaderJson(),
      };
      final token = _tokens?.accessToken;
      if (includeToken && token != null && token.isNotEmpty) {
        params['accessToken'] = token;
      }
      params['sign'] = _signer.sign(params);

      final encoded = _encodeForm(params);
      final uri = Uri.parse('${OpenApiConfig.host}$path');

      try {
        final request = await _http.postUrl(uri).timeout(_timeout);
        request.followRedirects = true;
        request.maxRedirects = 3;
        request.headers
          ..set(HttpHeaders.acceptHeader, '*/*')
          ..set(HttpHeaders.acceptEncodingHeader, 'gzip')
          ..set(HttpHeaders.userAgentHeader, _userAgent)
          ..set(
            HttpHeaders.contentTypeHeader,
            'application/x-www-form-urlencoded; charset=utf-8',
          );
        final payloadBytes = utf8.encode(encoded);
        request.contentLength = payloadBytes.length;
        request.add(payloadBytes);
        final response = await request.close().timeout(_timeout);
        final status = response.statusCode;
        final text = await response.transform(utf8.decoder).join().timeout(_timeout);
        _syncServerTime(response.headers.value(HttpHeaders.dateHeader));
        if (status >= 500) {
          lastError = ServerUnreachableException('网易云服务器异常 ($status)');
          continue;
        }
        return _decode(text, status);
      } on TimeoutException {
        lastError = const ServerUnreachableException('网络连接超时，请检查网络');
      } on SocketException {
        lastError = const ServerUnreachableException('无法连接网易云音乐服务器');
      } on HttpException {
        lastError = const ServerUnreachableException('无法连接网易云音乐服务器');
      } on HandshakeException {
        lastError = const ServerUnreachableException('无法连接网易云音乐服务器');
      } on AppException {
        rethrow;
      } on Object {
        lastError = const ServerUnreachableException('网络请求失败，请检查网络');
      }
    }
    throw lastError ?? const ServerUnreachableException('网络请求失败，请检查网络');
  }

  static String _encodeForm(Map<String, String> params) {
    final buffer = StringBuffer();
    var first = true;
    params.forEach((key, value) {
      if (!first) buffer.write('&');
      first = false;
      buffer
        ..write(Uri.encodeQueryComponent(key))
        ..write('=')
        ..write(Uri.encodeQueryComponent(value));
    });
    return buffer.toString();
  }

  void _syncServerTime(String? dateHeader) {
    if (dateHeader == null || dateHeader.isEmpty) return;
    try {
      final serverMs = HttpDate.parse(dateHeader).millisecondsSinceEpoch;
      final localMs = DateTime.now().millisecondsSinceEpoch;
      final diff = serverMs - localMs;
      if (diff.abs() > 30 * 1000) {
        _serverTimeOffsetMs = diff;
      }
    } on FormatException {
      // Ignore malformed Date headers.
    }
  }

  Map<String, dynamic> _decode(String? body, int? status) {
    if (body == null || body.trim().isEmpty) {
      throw ApiException(status, '服务器返回空响应');
    }
    try {
      final decoded = jsonDecode(body.trim());
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } on FormatException {
      // Fall through.
    }
    throw ApiException(status, '返回数据无法解析');
  }
}

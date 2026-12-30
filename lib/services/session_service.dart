import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/errors.dart';
import '../data/ncm_api.dart';
import '../models/playlist.dart';
import 'api_host.dart';

enum QrPhase { idle, loading, waiting, scanned, success, expired, error }

class QrLoginTicket {
  const QrLoginTicket({
    required this.phase,
    this.key,
    this.url,
    this.message,
  });

  final QrPhase phase;
  final String? key;
  final String? url;
  final String? message;

  QrLoginTicket copyWith({
    QrPhase? phase,
    String? key,
    String? url,
    String? message,
  }) => QrLoginTicket(
    phase: phase ?? this.phase,
    key: key ?? this.key,
    url: url ?? this.url,
    message: message,
  );
}

class SessionState {
  const SessionState({this.profile, this.loading = false, this.error});

  final UserProfile? profile;
  final bool loading;
  final String? error;

  bool get isLoggedIn => profile != null;

  SessionState copyWith({
    UserProfile? profile,
    bool? loading,
    String? error,
    bool clear = false,
  }) => SessionState(
    profile: clear ? null : (profile ?? this.profile),
    loading: loading ?? this.loading,
    error: error,
  );
}

/// Login state and QR login state machine for the pure OpenAPI car client.
class SessionService extends ValueNotifier<SessionState> {
  SessionService(this._host) : super(_hydrate(_host)) {
    _host.onSessionExpired = _onSessionExpired;
  }

  static SessionState _hydrate(ApiHost host) {
    if (!host.isLoggedIn) return const SessionState();
    final raw = host.cachedProfileJson;
    if (raw == null || raw.isEmpty) return const SessionState();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final profile = UserProfile.fromJson(decoded);
        if (profile.id > 0) return SessionState(profile: profile);
      }
    } on Object {
      // Ignore corrupt cache.
    }
    return const SessionState();
  }

  void _cacheProfile(UserProfile? profile) {
    unawaited(
      _host.setCachedProfileJson(
        profile == null ? null : jsonEncode(profile.toJson()),
      ),
    );
  }

  final ApiHost _host;

  /// Notifies go_router that the user signed in or out.
  final ValueNotifier<int> authRevision = ValueNotifier(0);

  Timer? _pollTimer;
  Completer<bool>? _loginCompleter;
  bool _checkingExpiry = false;

  Future<void> restore() async {
    if (!_host.isLoggedIn) {
      _cacheProfile(null);
      value = const SessionState();
      return;
    }
    value = value.copyWith(loading: true);
    try {
      var profile = await _host.api.loginStatus();
      if (profile == null && _host.isLoggedIn) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
        profile = await _host.api.loginStatus();
      }
      if (profile == null && _host.isLoggedIn) {
        _host.client.clearTokens();
        _cacheProfile(null);
        value = const SessionState(error: '登录已失效，请重新登录');
      } else {
        _cacheProfile(profile);
        value = SessionState(profile: profile);
      }
      if (profile != null) unawaited(refreshToken());
    } on AppException catch (error) {
      // Keep cached profile if network is transiently unavailable.
      value = value.copyWith(loading: false, error: error.message);
    } finally {
      authRevision.value++;
    }
  }

  Future<bool> ensureSignedIn() async {
    if (value.isLoggedIn) return true;
    if (!_host.isLoggedIn || value.loading) return false;
    await restore();
    return value.isLoggedIn;
  }

  Future<bool> refreshToken() async {
    if (!_host.isLoggedIn) return false;
    try {
      return await _host.api.refreshToken();
    } on AppException {
      return false;
    }
  }

  Future<void> _onSessionExpired() async {
    if (_checkingExpiry || !value.isLoggedIn) return;
    _checkingExpiry = true;
    try {
      final profile = await _host.api.loginStatus();
      if (profile == null) {
        _host.client.clearTokens();
        _cacheProfile(null);
        value = const SessionState(error: '登录已失效，请重新登录');
        authRevision.value++;
      }
    } on AppException {
      // Network trouble: keep session until next call.
    } finally {
      _checkingExpiry = false;
    }
  }

  // ------------------------------------------------------------------ QR

  Future<bool> startQrLogin() async {
    stopQrLogin();
    _loginCompleter = Completer<bool>();
    await _requestNewKey();
    _poll();
    return _loginCompleter!.future;
  }

  final ValueNotifier<QrLoginTicket> qrTicket = ValueNotifier(
    const QrLoginTicket(phase: QrPhase.idle),
  );

  Future<void> _requestNewKey() async {
    final prevKey = qrTicket.value.key ?? '';
    qrTicket.value = const QrLoginTicket(phase: QrPhase.loading);
    try {
      final data = await _host.api.loginQrKey(expiredKey: prevKey);
      qrTicket.value = QrLoginTicket(
        phase: QrPhase.waiting,
        key: data.key,
        url: data.url,
      );
    } on AppException catch (error) {
      qrTicket.value = QrLoginTicket(
        phase: QrPhase.error,
        message: error.message,
      );
      _complete(false);
    }
  }

  void _poll() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(
      const Duration(milliseconds: 1800),
      (_) => _check(),
    );
    _check();
  }

  bool _checking = false;

  Future<void> _check() async {
    final key = qrTicket.value.key;
    if (key == null || _checking) return;
    _checking = true;
    try {
      await _checkOnce(key);
    } finally {
      _checking = false;
    }
  }

  Future<void> _checkOnce(String key) async {
    QrLoginResult result;
    try {
      result = await _host.api.checkQrLogin(key);
    } on AppException catch (error) {
      qrTicket.value = qrTicket.value.copyWith(
        phase: QrPhase.error,
        message: error.message,
      );
      stopQrLogin();
      _complete(false);
      return;
    }
    if (_pollTimer == null || qrTicket.value.key != key) return;
    switch (result.state) {
      case QrLoginState.riskControl:
        qrTicket.value = qrTicket.value.copyWith(
          phase: QrPhase.error,
          message: '触发网易云安全验证，请稍后重试',
        );
        stopQrLogin();
        _complete(false);
      case QrLoginState.waiting:
        qrTicket.value = qrTicket.value.copyWith(phase: QrPhase.waiting);
      case QrLoginState.scanned:
        qrTicket.value = qrTicket.value.copyWith(phase: QrPhase.scanned);
      case QrLoginState.expired:
        qrTicket.value = qrTicket.value.copyWith(phase: QrPhase.expired);
        await _requestNewKey();
      case QrLoginState.confirmed:
        qrTicket.value = qrTicket.value.copyWith(phase: QrPhase.success);
        stopQrLogin();
        await _finishLogin(result);
      case QrLoginState.unknown:
        qrTicket.value = qrTicket.value.copyWith(phase: QrPhase.waiting);
    }
  }

  Future<void> _finishLogin(QrLoginResult result) async {
    final token = result.accessToken;
    if (token == null || token.isEmpty) {
      value = const SessionState(error: '登录未返回令牌，请重新扫码');
      qrTicket.value = qrTicket.value.copyWith(
        phase: QrPhase.error,
        message: '登录未返回令牌，请重新扫码',
      );
      _complete(false);
      return;
    }
    _host.client.setUserToken(
      accessToken: token,
      refreshToken: result.refreshToken,
      expireTimeMs: result.expireTimeMs,
    );
    try {
      UserProfile? profile;
      for (var attempt = 0; attempt < 3 && profile == null; attempt++) {
        if (attempt > 0) {
          await Future<void>.delayed(const Duration(milliseconds: 400));
        }
        profile = await _host.api.loginStatus();
      }
      if (profile == null) {
        _host.client.clearTokens();
        value = const SessionState(error: '登录未生效，请重新扫码');
        qrTicket.value = qrTicket.value.copyWith(
          phase: QrPhase.error,
          message: '登录未生效，请重新扫码',
        );
        _complete(false);
        return;
      }
      _cacheProfile(profile);
      value = SessionState(profile: profile);
      authRevision.value++;
      _complete(true);
    } on AppException catch (error) {
      value = SessionState(error: error.message);
      _complete(false);
    }
  }

  void _complete(bool ok) {
    final completer = _loginCompleter;
    _loginCompleter = null;
    if (completer != null && !completer.isCompleted) completer.complete(ok);
  }

  void stopQrLogin() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  void cancelQrLogin() {
    stopQrLogin();
    qrTicket.value = const QrLoginTicket(phase: QrPhase.idle);
    _complete(false);
  }

  /// OpenAPI has no server-side logout endpoint; clear local tokens so the
  /// next request seamlessly acquires an anonymous token.
  Future<void> signOut() async {
    _host.client.clearTokens();
    _cacheProfile(null);
    value = const SessionState();
    authRevision.value++;
  }

  @override
  void dispose() {
    stopQrLogin();
    _host.onSessionExpired = null;
    super.dispose();
  }
}

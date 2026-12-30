import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/prefs.dart';
import '../data/ncm_api.dart';
import '../data/openapi_client.dart';

/// Owns the pure OpenAPI client, the device identity, and persisted tokens.
class ApiHost {
  ApiHost({required SharedPreferences prefs}) : _prefs = prefs {
    _device = _loadDevice(prefs);
    _client = OpenApiClient(
      device: _device,
      initialTokens: _loadTokens(prefs),
      onTokensChanged: _persistTokens,
    );
    api = NcmApi(_client);
  }

  final SharedPreferences _prefs;
  late final DeviceProfile _device;
  late final OpenApiClient _client;
  late NcmApi api;

  DeviceProfile get device => _device;

  OpenApiClient get client => _client;

  set onSessionExpired(void Function()? callback) =>
      api.onSessionExpired = callback;

  bool get isLoggedIn => _client.hasUserToken;

  /// When `MUSIC_U` was last renewed successfully, `null` when it never was.
  DateTime? get lastTokenRefresh {
    final ms = _prefs.getInt(PrefsKeys.tokenRefreshedAt);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> markTokenRefreshed() => _prefs.setInt(
    PrefsKeys.tokenRefreshedAt,
    DateTime.now().millisecondsSinceEpoch,
  );

  Future<void> clearTokenRefresh() async {
    await _prefs.remove(PrefsKeys.tokenRefreshedAt);
  }

  static DeviceProfile _loadDevice(SharedPreferences prefs) {
    final raw = prefs.getString(PrefsKeys.deviceProfile);
    if (raw != null) {
      try {
        return DeviceProfile.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } on Object {
        // Regenerate below.
      }
    }
    final device = DeviceProfile.generate();
    prefs.setString(PrefsKeys.deviceProfile, jsonEncode(device.toJson()));
    return device;
  }

  OpenApiTokens? _loadTokens(SharedPreferences prefs) {
    final raw = prefs.getString(PrefsKeys.openApiToken);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return OpenApiTokens.fromJson(decoded);
      }
    } on Object {
      // Ignore corrupt cache.
    }
    return null;
  }

  void _persistTokens(OpenApiTokens? tokens) {
    if (tokens == null || tokens.isEmpty) {
      _prefs.remove(PrefsKeys.openApiToken);
    } else {
      _prefs.setString(PrefsKeys.openApiToken, jsonEncode(tokens.toJson()));
    }
  }

  /// Cheap connectivity probe used by the settings screen.
  Future<bool> ping() async {
    try {
      await api.hotSearchWords(limit: 1);
      return true;
    } on Object {
      return false;
    }
  }

  /// Optional persisted profile cache for instant cold startup.
  String? get cachedProfileJson => _prefs.getString(PrefsKeys.cachedProfile);

  Future<void> setCachedProfileJson(String? raw) => raw == null
      ? _prefs.remove(PrefsKeys.cachedProfile)
      : _prefs.setString(PrefsKeys.cachedProfile, raw);

  /// Optional persisted liked song IDs cache for instant cold startup.
  String? get cachedLikedIdsJson => _prefs.getString(PrefsKeys.cachedLikedIds);

  Future<void> setCachedLikedIdsJson(String? raw) => raw == null
      ? _prefs.remove(PrefsKeys.cachedLikedIds)
      : _prefs.setString(PrefsKeys.cachedLikedIds, raw);

  void dispose() {}
}

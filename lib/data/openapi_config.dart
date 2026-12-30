/// OpenAPI client configuration injected at build time via `--dart-define`
/// or `--dart-define-from-file=.env.openapi`.
///
/// Local development: use `scripts/run.sh` or `scripts/build.sh`.
/// CI (GitHub Actions): injected from repository secrets in `release.yml`.
class OpenApiConfig {
  OpenApiConfig._();

  static const String host = 'https://openapi.music.163.com';

  static const String appId = String.fromEnvironment('OPENAPI_APP_ID');

  static const String appSecret = String.fromEnvironment('OPENAPI_APP_SECRET');

  /// Base64-encoded PKCS#8 RSA-2048 private key used for `SHA256withRSA`
  /// request signing (`SignUtils.java`).
  static const String rsaPrivateKeyPkcs8Base64 = String.fromEnvironment(
    'OPENAPI_RSA_PRI_KEY',
  );

  /// Whether all required OpenAPI credentials were supplied at build time.
  static bool get isConfigured =>
      appId.isNotEmpty &&
      appSecret.isNotEmpty &&
      rsaPrivateKeyPkcs8Base64.isNotEmpty;

  /// Car client version reported in `device` and `User-Agent`.
  static const String appVer = '6.2.81';
  static const String versionCode = '6002081';
  static const String sdkVer = '6.2.81';
  static const String os = 'andrcar';
  static const String channel = 'andrcar';
  static const String deviceType = 'andrcar';
}

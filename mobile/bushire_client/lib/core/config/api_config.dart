/// Base URL and API path constants.
///
/// Configure the host at build time:
/// `flutter build apk --release --dart-define=API_BASE_URL=https://ticket.hisgc.net`
abstract final class ApiConfig {
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://ticket.hisgc.net',
  );

  /// API origin without trailing slash.
  static String get root {
    final trimmed = apiBaseUrl.trim();
    if (trimmed.endsWith('/')) {
      return trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  /// Bus ticketing + client account JSON API (Phase 0 contract).
  static const String clientApiPath = '/api/client';

  /// Existing Special Hire customer API (Bearer token).
  static const String specialHireCustomerPath = '/api/special-hire/customer';

  /// Existing Special Hire public API (no auth).
  static const String specialHirePublicPath = '/api/special-hire/public';

  static String get clientBaseUrl => '${root}$clientApiPath';
  static String get specialHireCustomerBaseUrl =>
      '${root}$specialHireCustomerPath';
  static String get specialHirePublicBaseUrl => '${root}$specialHirePublicPath';
}

class AppAuthConfig {
  /// Session expiry duration: fixed 5 days from login time.
  static const Duration sessionMaxLifetime = Duration(days: 5);

  /// Storage key for login timestamp in milliseconds since epoch.
  static const String loginTimestampKey = 'iitism_session_login_timestamp_ms';
}

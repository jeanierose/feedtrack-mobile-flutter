class AppConfig {
  static const String apiBaseUrl = String.fromEnvironment(
    'FEEDTRACK_API_BASE_URL',
    defaultValue: 'http://127.0.0.1:8000/api',
  );
}

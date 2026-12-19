class AppConfig {
  static const String apiBaseUrl = String.fromEnvironment(
    'FEEDTRACK_API_BASE_URL',
    defaultValue: 'http://127.0.0.1:8000/api',
  );

  static final String requestBaseUrl = apiBaseUrl.trim().replaceFirst(
    RegExp(r'/+$'),
    '',
  );

  static bool isValidApiBaseUrl(String address) {
    final uri = Uri.tryParse(address);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment &&
        uri.path.replaceFirst(RegExp(r'/+$'), '').endsWith('/api');
  }
}

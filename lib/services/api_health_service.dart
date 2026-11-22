import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';

class ApiHealthResult {
  final bool isConnected;
  final String message;

  const ApiHealthResult._({required this.isConnected, required this.message});

  const ApiHealthResult.connected()
    : this._(isConnected: true, message: 'Connected to FeedTrack API.');

  const ApiHealthResult.failed(String message)
    : this._(isConnected: false, message: message);
}

class ApiHealthService {
  static const String expectedMessage = 'FeedTrack API connected';

  final ApiClient apiClient;

  ApiHealthService({ApiClient? apiClient})
    : apiClient = apiClient ?? ApiClient();

  Future<ApiHealthResult> check() async {
    try {
      final response = await apiClient.dio.get<Map<String, dynamic>>('/test');
      final message = response.data?['message']?.toString();

      if (message == expectedMessage) {
        return const ApiHealthResult.connected();
      }

      return const ApiHealthResult.failed(
        'The server responded, but the API response was invalid.',
      );
    } on DioException catch (error) {
      return ApiHealthResult.failed(ApiException.fromDio(error).message);
    } on FormatException {
      return const ApiHealthResult.failed(
        'The server responded, but the API response was invalid.',
      );
    }
  }
}

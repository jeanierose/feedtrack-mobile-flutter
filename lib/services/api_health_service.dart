import 'dart:async';

import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';

class ApiHealthResult {
  final bool isConnected;
  final bool isUnreachable;
  final String message;

  const ApiHealthResult._({
    required this.isConnected,
    required this.message,
    this.isUnreachable = false,
  });

  const ApiHealthResult.connected()
    : this._(isConnected: true, message: 'Connected to FeedTrack API.');

  const ApiHealthResult.failed(String message)
    : this._(isConnected: false, message: message);

  const ApiHealthResult.unreachable(String message)
    : this._(isConnected: false, isUnreachable: true, message: message);
}

class ApiHealthService {
  static const String expectedMessage = 'FeedTrack API connected';
  static const _invalidResponse = ApiHealthResult.failed(
    'The server responded, but the API response was invalid.',
  );

  final ApiClient apiClient;

  ApiHealthService({ApiClient? apiClient})
    : apiClient = apiClient ?? ApiClient();

  Future<ApiHealthResult>? _flight;

  Future<ApiHealthResult> check() =>
      _flight ??= _check().whenComplete(() => _flight = null);

  Future<ApiHealthResult> _check() async {
    final cancel = CancelToken();
    final timer = Timer(
      const Duration(seconds: 10),
      () => cancel.cancel('Health check timed out.'),
    );
    try {
      final response = await apiClient.dio.get<Object?>(
        '/test',
        cancelToken: cancel,
        options: Options(extra: {'anonymous': true}),
      );
      final data = response.data;
      if (data is Map<String, dynamic> && data['message'] == expectedMessage) {
        return const ApiHealthResult.connected();
      }

      return _invalidResponse;
    } on DioException catch (error) {
      if (error.error is FormatException) {
        return _invalidResponse;
      }
      final message = ApiException.fromDio(error).message;
      if (error.requestOptions.extra['deviceOffline'] == true) {
        return ApiHealthResult.unreachable(message);
      }
      if (error.response == null &&
          error.type == DioExceptionType.connectionError) {
        return ApiHealthResult.unreachable(message);
      }
      if (cancel.isCancelled ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.sendTimeout) {
        return const ApiHealthResult.failed(
          'FeedTrack did not answer the availability check in time. Check the server and try again.',
        );
      }
      return ApiHealthResult.failed(message);
    } on FormatException {
      return _invalidResponse;
    } finally {
      timer.cancel();
    }
  }
}

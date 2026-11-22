import 'package:dio/dio.dart';

import '../config/app_config.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;

  const ApiException(this.message, {this.statusCode});

  factory ApiException.fromDio(DioException error) {
    final statusCode = error.response?.statusCode;
    final data = error.response?.data;
    final validationMessage = _validationMessage(data);
    final responseMessage = _responseMessage(data);

    if (validationMessage != null) {
      return ApiException(validationMessage, statusCode: statusCode);
    }

    if (responseMessage != null) {
      return ApiException(responseMessage, statusCode: statusCode);
    }

    return ApiException(
      _fallbackMessage(error, statusCode),
      statusCode: statusCode,
    );
  }

  static String? _validationMessage(Object? data) {
    if (data is! Map) {
      return null;
    }

    final errors = data['errors'];
    if (errors is! Map || errors.isEmpty) {
      return null;
    }

    final firstValue = errors.values.first;
    if (firstValue is List && firstValue.isNotEmpty) {
      return firstValue.first?.toString();
    }

    return firstValue?.toString();
  }

  static String? _responseMessage(Object? data) {
    if (data is Map) {
      final message = data['message']?.toString();
      if (message == null || message.trim().isEmpty) {
        return null;
      }

      if (_looksLikeHtml(message)) {
        return null;
      }

      return message;
    }

    return null;
  }

  static bool _looksLikeHtml(String value) {
    final trimmed = value.trimLeft().toLowerCase();
    return trimmed.startsWith('<!doctype html') || trimmed.startsWith('<html');
  }

  static String _fallbackMessage(DioException error, int? statusCode) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.transformTimeout:
        return 'The request timed out.';
      case DioExceptionType.connectionError:
        return 'Cannot reach the FeedTrack API at ${AppConfig.apiBaseUrl}.';
      case DioExceptionType.badResponse:
        if (statusCode == 401) {
          return 'Your session has expired. Please sign in again.';
        }
        if (statusCode == 403) {
          return 'You are not allowed to access this FeedTrack mobile resource.';
        }
        if (statusCode == 404) {
          return 'The API URL is incorrect or the requested endpoint was not found.';
        }
        if (statusCode == 422) {
          return 'Please check the submitted information.';
        }
        if (statusCode != null && statusCode >= 500) {
          return 'FeedTrack server error. Please try again later.';
        }
        return 'The API request failed.';
      case DioExceptionType.cancel:
        return 'The request was cancelled.';
      case DioExceptionType.badCertificate:
      case DioExceptionType.unknown:
        return 'Cannot reach the FeedTrack API at ${AppConfig.apiBaseUrl}.';
    }
  }

  @override
  String toString() => message;
}

import 'package:dio/dio.dart';

import '../offline/offline_reads.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;

  final String? code;
  final bool transportFailure;
  final Duration? retryAfter;
  final Map<String, List<String>> validationErrors;

  static const invalidResponse = ApiException(
    'The FeedTrack server returned an invalid response. Please try again.',
  );

  const ApiException(
    this.message, {
    this.statusCode,
    this.code,
    this.transportFailure = false,
    this.retryAfter,
    this.validationErrors = const {},
  });

  factory ApiException.fromDio(DioException error) {
    if (error.error case final ApiException failure) return failure;
    final statusCode = error.response?.statusCode;
    final retrySeconds = int.tryParse(
      error.response?.headers.value('retry-after') ?? '',
    );
    final retryAfter = retrySeconds != null && retrySeconds >= 0
        ? Duration(seconds: retrySeconds.clamp(0, 86400))
        : null;
    if (statusCode != null && statusCode >= 500) {
      return ApiException(
        _fallbackMessage(error, statusCode),
        statusCode: statusCode,
        transportFailure: true,
        retryAfter: retryAfter,
      );
    }
    if (statusCode == null &&
        (error.error is FormatException || error.error is TypeError)) {
      return invalidResponse;
    }
    if (statusCode == null &&
        error.requestOptions.extra['deviceOffline'] == true) {
      return const ApiException(
        'No network connection. Reconnect and try again.',
        transportFailure: true,
      );
    }
    final data = error.response?.data;
    final code = data is Map ? data['code']?.toString() : null;
    final errors = _validationErrors(data);
    final validationMessage = errors.isEmpty ? null : errors.values.first.first;
    final responseMessage = _responseMessage(data);

    if (validationMessage != null) {
      return ApiException(
        validationMessage,
        statusCode: statusCode,
        code: code,
        validationErrors: errors,
        retryAfter: retryAfter,
      );
    }

    if (responseMessage != null) {
      return ApiException(
        responseMessage,
        statusCode: statusCode,
        code: code,
        retryAfter: retryAfter,
      );
    }

    return ApiException(
      _fallbackMessage(error, statusCode),
      statusCode: statusCode,
      code: code,
      transportFailure: OfflineReads.transportError(error),
      retryAfter: retryAfter,
    );
  }

  static Map<String, List<String>> _validationErrors(Object? data) {
    final errors = data is Map ? data['errors'] : null;
    if (errors is! Map) return const {};
    final result = <String, List<String>>{};
    for (final entry in errors.entries) {
      final key = entry.key;
      if (key is! String) continue;
      final values = entry.value is List ? entry.value as List : [entry.value];
      final messages = values
          .whereType<String>()
          .where((value) => value.trim().isNotEmpty && !_looksLikeHtml(value))
          .toList(growable: false);
      if (messages.isNotEmpty) result[key] = messages;
    }
    return result;
  }

  static String? _responseMessage(Object? data) {
    if (data is Map) {
      final message = data['message'];
      if (message is! String || message.trim().isEmpty) {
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
        return 'Cannot reach the FeedTrack API. Check the server and try again.';
      case DioExceptionType.badResponse:
        if (statusCode == 401) {
          return 'Your session has expired. Please sign in again.';
        }
        if (statusCode == 403) {
          return 'You are not allowed to access this FeedTrack mobile resource.';
        }
        if (statusCode == 404) {
          return 'The requested record or API endpoint was not found.';
        }
        if (statusCode == 408) {
          return 'The request timed out. Please try again.';
        }
        if (statusCode == 409) {
          return 'This record has changed. Refresh and try again.';
        }
        if (statusCode == 422) {
          return 'Please check the submitted information.';
        }
        if (statusCode == 429) {
          return 'Too many requests. Wait a moment and try again.';
        }
        if (statusCode != null && statusCode >= 500) {
          return 'FeedTrack server error. Please try again later.';
        }
        return 'The API request failed.';
      case DioExceptionType.cancel:
        return 'The request was cancelled.';
      case DioExceptionType.badCertificate:
        return 'Unable to verify the FeedTrack server certificate.';
      case DioExceptionType.unknown:
        return 'The FeedTrack request could not be completed. Please try again.';
    }
  }

  @override
  String toString() => message;
}

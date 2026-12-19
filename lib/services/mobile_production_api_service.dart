import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../models/mobile_production_history_record.dart';
import '../models/mobile_production_conflict_review.dart';
import '../models/mobile_production_operation.dart';
import '../models/mobile_production_status.dart';
import '../models/mobile_production_sync_response.dart';
import '../offline/offline_reads.dart';

class MobileProductionApiService {
  const MobileProductionApiService({required this.api});

  final ApiClient api;

  Future<MobileProductionConflictReview> conflictReview(
    MobileProductionOperation operation, {
    required String token,
  }) async {
    if (token.isEmpty) {
      throw const ApiException(
        'Sign in to retrieve the production review.',
        statusCode: 401,
      );
    }

    if (!isMobileProductionUuid(operation.operationUuid)) {
      throw ApiException.invalidResponse;
    }

    final reads = ApiClient.offlineReads;
    final generation = reads?.generation;

    void ensureAccount() {
      if (reads != null &&
          (reads.scope != operation.accountScope ||
              reads.generation != generation)) {
        throw const ApiException(
          'The active FeedTrack account changed.',
          statusCode: 401,
        );
      }
    }

    ensureAccount();

    try {
      return await OfflineReads.live(() async {
        final response = await api.dio.get<Object?>(
          '/production-lifecycle/operations/'
          '${operation.operationUuid}/review',
        );

        ensureAccount();

        if (response.statusCode != 200 ||
            response.extra['fromOfflineCache'] == true) {
          throw invalidProductionResponse;
        }

        final review = MobileProductionConflictReview.parse(
          response.data,
          operation,
        );

        ensureAccount();

        return review;
      }, token: token);
    } on FormatException {
      throw ApiException.invalidResponse;
    } on TypeError {
      throw ApiException.invalidResponse;
    } on DioException catch (failure) {
      throw ApiException.fromDio(failure);
    }
  }

  Future<MobileProductionHistoryPage> history(
    int page, {
    required String token,
  }) async {
    if (page < 1 || page > 1000000) throw ArgumentError.value(page, 'page');
    if (token.isEmpty) {
      throw const ApiException(
        'Sign in to load production history.',
        statusCode: 401,
      );
    }
    try {
      return await OfflineReads.live(() async {
        final response = await api.dio.get<Object?>(
          '/production-lifecycle/batches',
          queryParameters: {'page': page},
        );
        if (response.statusCode != 200) throw invalidProductionResponse;
        return MobileProductionHistoryPage.parse(response.data, page);
      }, token: token);
    } on FormatException {
      throw ApiException.invalidResponse;
    } on DioException catch (failure) {
      throw ApiException.fromDio(failure);
    }
  }

  Future<MobileProductionSyncResponse> syncOperation(
    MobileProductionOperation operation, {
    required String token,
    MobileProductionOperation? creation,
    int? expectedProductionId,
    String? expectedBatchCode,
  }) async {
    if (token.isEmpty) {
      throw const MobileProductionSyncFailure(
        MobileProductionFailureKind.authorization,
        'missing_session',
        'Sign in to synchronize production.',
      );
    }
    try {
      final response = await OfflineReads.live(
        () => api.dio.post<Object?>(
          '/production-lifecycle/sync',
          data: operation.toApiPayload(),
        ),
        token: token,
      );
      final expectedStatus = operation.action == MobileProductionAction.create
          ? 201
          : 200;
      if (response.statusCode != expectedStatus) {
        throw invalidProductionResponse;
      }
      final replay = response.headers.value('idempotent-replay');
      if (replay != null && replay != 'true') throw invalidProductionResponse;
      return MobileProductionSyncResponse.parse(
        response.data,
        operation,
        replayed: replay == 'true',
        creation: creation,
        expectedProductionId: expectedProductionId,
        expectedBatchCode: expectedBatchCode,
      );
    } on FormatException {
      throw _invalidReceipt;
    } on DioException catch (failure) {
      final error = ApiException.fromDio(failure);
      final status = error.statusCode;
      if (status == 409) {
        try {
          throw MobileProductionSyncFailure.conflict(
            failure.response?.data,
            operation,
          );
        } on FormatException {
          throw _invalidReceipt;
        }
      }
      if (status == 422) {
        if (error.validationErrors.isEmpty) throw _invalidReceipt;
        throw MobileProductionSyncFailure(
          MobileProductionFailureKind.review,
          'request_validation_failed',
          error.message,
        );
      }
      final kind = switch (status) {
        401 || 403 => MobileProductionFailureKind.authorization,
        429 => MobileProductionFailureKind.throttled,
        _ => MobileProductionFailureKind.uncertain,
      };
      throw MobileProductionSyncFailure(
        kind,
        status == null ? 'transport_uncertain' : 'http_$status',
        error.message,
        retryAfter: error.retryAfter ?? _retryDate(failure),
      );
    }
  }

  static const _invalidReceipt = MobileProductionSyncFailure(
    MobileProductionFailureKind.uncertain,
    'invalid_receipt',
    'The server result could not be verified. Retry the original operation.',
  );

  static Duration? _retryDate(DioException failure) {
    final raw = failure.response?.headers.value('retry-after');
    if (raw == null) return null;
    final match = RegExp(
      r'^[A-Z][a-z]{2}, (\d{2}) ([A-Z][a-z]{2}) (\d{4}) (\d{2}:\d{2}:\d{2}) GMT$',
    ).firstMatch(raw);
    if (match == null) return null;
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final month = months.indexOf(match[2]!) + 1;
    if (month == 0) return null;
    final date = DateTime.tryParse(
      '${match[3]}-${month.toString().padLeft(2, '0')}-${match[1]}T${match[4]}Z',
    );
    if (date == null) return null;
    return Duration(
      seconds: date
          .difference(DateTime.now().toUtc())
          .inSeconds
          .clamp(0, 86400),
    );
  }
}

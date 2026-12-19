import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../api/api_response.dart';
import '../models/production_batch.dart';
import '../models/transaction_requests.dart';
import '../models/production_lifecycle_capabilities.dart';

class ProductionBatchService {
  final ApiClient apiClient;

  ProductionBatchService({ApiClient? apiClient})
    : apiClient = apiClient ?? ApiClient();

  Future<({List<ProductionBatch> batches, int? nextPage})> getBatches({
    required int page,
  }) async {
    try {
      return await apiClient.getValidated(
        '/production-batches',
        (payload) {
          if (payload is! Map<String, dynamic>) {
            throw ApiException.invalidResponse;
          }
          final nextPage = payload['next_page'];
          if (nextPage != null && (nextPage is! int || nextPage <= page)) {
            throw ApiException.invalidResponse;
          }
          return (
            batches: ApiResponse.decodeList(payload, ProductionBatch.fromJson),
            nextPage: nextPage as int?,
          );
        },
        queryParameters: {
          'page': page,
          if (ProductionLifecycleCapabilities.controlledRollout)
            'include_web_lifecycle': 1,
        },
      );
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Future<int> createBatch(ProductionBatchRequest request) =>
      createBatchPayload(request.toJson());

  Future<int> createBatchPayload(Map<String, Object?> payload) async {
    if (ProductionLifecycleCapabilities.controlledRollout) {
      throw const ApiException(
        'Use Create Production Batch in the Production Lifecycle workspace.',
        code: 'legacy_production_disabled',
        statusCode: 409,
      );
    }

    return (await createBatchReceipt(payload)).id;
  }

  Future<({int id, String? code, String? weightKg})> createBatchReceipt(
    Map<String, Object?> payload,
  ) async {
    try {
      final response = await apiClient.dio.post<Object?>(
        '/production-batches',
        data: payload,
      );
      final data = ApiResponse.readDataObject(response.data);
      return (
        id: _readInt(data['id']),
        code: data['batch_code']?.toString(),
        weightKg: data['total_weight']?.toString(),
      );
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  int _readInt(Object? value) {
    if (value is int) {
      return value;
    }

    final parsed = int.tryParse(value?.toString() ?? '');
    if (parsed == null) {
      throw ApiException.invalidResponse;
    }

    return parsed;
  }
}

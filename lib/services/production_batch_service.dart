import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../api/api_response.dart';
import '../models/transaction_requests.dart';

class ProductionBatchService {
  final ApiClient apiClient;

  ProductionBatchService({ApiClient? apiClient})
    : apiClient = apiClient ?? ApiClient();

  Future<int> createBatch(ProductionBatchRequest request) async {
    try {
      final response = await apiClient.dio.post<Object?>(
        '/production-batches',
        data: request.toJson(),
      );
      final data = ApiResponse.readDataObject(response.data);
      return _readInt(data['id']);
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
      throw const FormatException('Invalid production batch id.');
    }

    return parsed;
  }
}

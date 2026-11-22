import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../api/api_response.dart';
import '../models/transaction_requests.dart';

class SaleService {
  final ApiClient apiClient;

  SaleService({ApiClient? apiClient}) : apiClient = apiClient ?? ApiClient();

  Future<int> createWalkInSale(CreateWalkInSaleRequest request) async {
    try {
      final response = await apiClient.dio.post<Object?>(
        '/sales',
        data: request.toJson(),
      );
      final data = ApiResponse.readDataObject(response.data);
      return _readInt(data['sale_id']);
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
      throw const FormatException('Invalid sale id.');
    }

    return parsed;
  }
}

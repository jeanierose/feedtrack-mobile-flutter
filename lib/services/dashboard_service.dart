import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../api/api_response.dart';
import '../models/dashboard_summary.dart';

class DashboardService {
  final ApiClient apiClient;

  DashboardService({ApiClient? apiClient})
    : apiClient = apiClient ?? ApiClient();

  Future<DashboardSummary> getProductionSummary() {
    return _getSummary('/dashboard/production-summary');
  }

  Future<DashboardSummary> getCashierSummary() {
    return _getSummary('/dashboard/cashier-summary');
  }

  Future<DashboardSummary> _getSummary(String endpoint) async {
    try {
      final response = await apiClient.dio.get<Object?>(endpoint);
      return DashboardSummary.fromJson(
        ApiResponse.readDataObject(response.data),
      );
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }
}

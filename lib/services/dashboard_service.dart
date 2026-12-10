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

  Future<DashboardSummary> getCashierReport(int days) =>
      _getSummary('/dashboard/cashier-summary', query: {'days': days});

  Future<DashboardSummary> getCashierPeriod(Map<String, String> query) =>
      _getSummary('/dashboard/cashier-summary', query: query);

  Future<DashboardSummary> getProductionPeriod(Map<String, String> query) =>
      _getSummary('/dashboard/production-summary', query: query);

  Future<DashboardSummary> _getSummary(
    String endpoint, {
    Map<String, dynamic>? query,
  }) async {
    try {
      return await apiClient.getValidated(endpoint, (data) {
        final saved = ApiResponse.readDataObject(data);
        if (endpoint == '/dashboard/cashier-summary' &&
            (double.tryParse(saved['total_revenue'].toString())?.isFinite !=
                    true ||
                int.tryParse(saved['transactions'].toString()) == null ||
                int.tryParse(saved['pending_orders'].toString()) == null)) {
          throw const ApiException('The sales summary response is incomplete.');
        }
        if (endpoint == '/dashboard/production-summary' &&
            (double.tryParse(saved['feed_produced'].toString())?.isFinite !=
                    true ||
                int.tryParse(saved['production_batches'].toString()) == null ||
                int.tryParse(saved['pending_orders'].toString()) == null)) {
          throw const ApiException('The production summary is unavailable.');
        }
        return ApiResponse.decode<DashboardSummary>(
          () => DashboardSummary.fromJson(saved),
        );
      }, queryParameters: query);
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }
}

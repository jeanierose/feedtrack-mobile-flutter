import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../api/api_response.dart';
import '../models/inventory_item.dart';

class InventoryService {
  final ApiClient apiClient;

  InventoryService({ApiClient? apiClient})
    : apiClient = apiClient ?? ApiClient();

  Future<List<InventoryItem>> getInventory() {
    return _getItems('/inventory');
  }

  Future<List<InventoryItem>> getCriticalAlerts() {
    return _getItems('/alerts/critical-inventory');
  }

  Future<List<InventoryItem>> _getItems(String endpoint) async {
    try {
      final response = await apiClient.dio.get<Object?>(endpoint);
      return ApiResponse.readDataList(response.data)
          .map(InventoryItem.fromJson)
          .toList(growable: false);
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }
}

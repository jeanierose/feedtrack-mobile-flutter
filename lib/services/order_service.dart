import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../api/api_response.dart';
import '../models/order_summary.dart';
import '../models/transaction_requests.dart';

class OrderService {
  final ApiClient apiClient;

  OrderService({ApiClient? apiClient}) : apiClient = apiClient ?? ApiClient();

  Future<List<OrderSummary>> getOrders() async {
    try {
      final response = await apiClient.dio.get<Object?>('/orders');
      return ApiResponse.readDataList(response.data)
          .map(OrderSummary.fromJson)
          .toList(growable: false);
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Future<int> createOrder(CreateOrderRequest request) async {
    try {
      final response = await apiClient.dio.post<Object?>(
        '/orders',
        data: request.toJson(),
      );
      final data = ApiResponse.readDataObject(response.data);
      return _readInt(data['id']);
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Future<void> updateDeliveryStatus({
    required int orderId,
    required String deliveryStatus,
  }) async {
    try {
      await apiClient.dio.patch<Object?>(
        '/orders/$orderId/delivery-status',
        data: {'delivery_status': deliveryStatus},
      );
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Future<int> completeSale({
    required int orderId,
    required CompleteOrderSaleRequest request,
  }) async {
    try {
      final response = await apiClient.dio.post<Object?>(
        '/orders/$orderId/complete-sale',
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
      throw const FormatException('Invalid order response id.');
    }

    return parsed;
  }
}

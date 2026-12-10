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
      return await apiClient.getValidated(
        '/orders',
        (data) => ApiResponse.decodeList(data, OrderSummary.fromJson),
      );
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Future<int> createOrder(CreateOrderRequest request) async {
    return _readInt((await _postOrder(request.toJson()))['id']);
  }

  Future<OrderSummary> submitOrder(CreateOrderRequest request) =>
      submitOrderPayload(request.toJson());

  Future<OrderSummary> submitOrderPayload(Map<String, Object?> payload) async {
    final saved = await submitOrderConfirmation(payload);
    return saved.details ?? await getOrder(saved.id);
  }

  Future<({int id, OrderSummary? details})> submitOrderConfirmation(
    Map<String, Object?> payload,
  ) async {
    final created = await _postOrder(payload);
    final id = _readInt(created['id']);
    if (id <= 0) throw ApiException.invalidResponse;
    if (!_hasConfirmation(created)) return (id: id, details: null);
    try {
      return (
        id: id,
        details: ApiResponse.decode(() => OrderSummary.fromJson(created)),
      );
    } on ApiException {
      // The saved ID is valid even if optional confirmation details need a GET.
      return (id: id, details: null);
    }
  }

  Future<OrderSummary> getOrder(int id) async {
    try {
      return await apiClient.getValidated('/orders/$id', (data) {
        final saved = ApiResponse.readDataObject(data);
        if (!_hasConfirmation(saved) || _readInt(saved['id']) != id) {
          throw const ApiException('Unable to verify the saved order details.');
        }
        return ApiResponse.decode<OrderSummary>(
          () => OrderSummary.fromJson(saved),
        );
      });
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  bool _hasConfirmation(Map<String, dynamic> data) =>
      data['order_number'] is String &&
      (data['order_number'] as String).isNotEmpty &&
      data['order_status'] is String &&
      (data['order_status'] as String).isNotEmpty &&
      double.tryParse(data['total_amount'].toString())?.isFinite == true;

  Future<OrderSummary> updateOrder(int id, List<OrderLineItemRequest> items) =>
      _changeOrder(id, '', {
        'items': items.map((item) => item.toJson()).toList(),
      });

  Future<OrderSummary> cancelOrder(int id, String reason) =>
      _changeOrder(id, '/cancel', {'reason': reason});

  Future<OrderSummary> _changeOrder(
    int id,
    String suffix,
    Map<String, Object?> payload,
  ) async {
    try {
      final response = await apiClient.dio.patch<Object?>(
        '/orders/$id$suffix',
        data: payload,
      );
      final saved = ApiResponse.readDataObject(response.data);
      if (!_hasConfirmation(saved) || _readInt(saved['id']) != id) {
        throw const ApiException('Unable to verify the updated order.');
      }
      return ApiResponse.decode<OrderSummary>(
        () => OrderSummary.fromJson(saved),
      );
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Future<Map<String, dynamic>> _postOrder(Map<String, Object?> payload) async {
    try {
      final response = await apiClient.dio.post<Object?>(
        '/orders',
        data: payload,
      );
      return ApiResponse.readDataObject(response.data);
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Future<void> updateDeliveryStatus({
    required int orderId,
    required String deliveryStatus,
  }) async {
    try {
      final response = await apiClient.dio.patch<Object?>(
        '/orders/$orderId/delivery-status',
        data: {'delivery_status': deliveryStatus},
      );
      if (deliveryStatus == 'completed' &&
          ApiResponse.readDataObject(response.data)['order_status'] !=
              'approved') {
        throw const ApiException('FeedTrack did not confirm order approval.');
      }
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Future<void> confirmDelivery(int orderId) async {
    try {
      final response = await apiClient.dio.patch<Object?>(
        '/orders/$orderId/delivery',
      );
      final saved = ApiResponse.readDataObject(response.data);
      if (_readInt(saved['id']) != orderId ||
          saved['delivery_status'] != 'delivered' ||
          DateTime.tryParse(saved['delivered_at'].toString()) == null) {
        throw const ApiException('Unable to verify the saved delivery.');
      }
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
      throw ApiException.invalidResponse;
    }

    return parsed;
  }
}

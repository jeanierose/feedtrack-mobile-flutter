import 'package:flutter/foundation.dart';

import '../api/api_exception.dart';
import '../models/load_status.dart';
import '../models/order_summary.dart';
import '../models/transaction_requests.dart';
import '../services/order_service.dart';

class OrderProvider extends ChangeNotifier {
  final OrderService orderService;

  OrderProvider({OrderService? orderService})
    : orderService = orderService ?? OrderService();

  LoadStatus status = LoadStatus.initial;
  LoadStatus actionStatus = LoadStatus.initial;
  List<OrderSummary> orders = const [];
  String? error;
  String? actionError;

  Future<void> loadOrders() async {
    status = LoadStatus.loading;
    error = null;
    notifyListeners();

    try {
      orders = await orderService.getOrders();
      status = orders.isEmpty ? LoadStatus.empty : LoadStatus.success;
    } catch (exception) {
      orders = const [];
      status = LoadStatus.error;
      error = _messageFor(exception);
    } finally {
      notifyListeners();
    }
  }

  Future<int> createOrder(CreateOrderRequest request) async {
    actionStatus = LoadStatus.loading;
    actionError = null;
    notifyListeners();

    try {
      final id = await orderService.createOrder(request);
      actionStatus = LoadStatus.success;
      return id;
    } catch (exception) {
      actionStatus = LoadStatus.error;
      actionError = _messageFor(exception);
      rethrow;
    } finally {
      notifyListeners();
    }
  }

  Future<void> updateDeliveryStatus({
    required int orderId,
    required bool completed,
  }) async {
    actionStatus = LoadStatus.loading;
    actionError = null;
    notifyListeners();

    try {
      await orderService.updateDeliveryStatus(
        orderId: orderId,
        deliveryStatus: completed ? 'completed' : 'pending',
      );
      actionStatus = LoadStatus.success;
    } catch (exception) {
      actionStatus = LoadStatus.error;
      actionError = _messageFor(exception);
      rethrow;
    } finally {
      notifyListeners();
    }
  }

  Future<int> completeSale({
    required int orderId,
    required CompleteOrderSaleRequest request,
  }) async {
    actionStatus = LoadStatus.loading;
    actionError = null;
    notifyListeners();

    try {
      final saleId = await orderService.completeSale(
        orderId: orderId,
        request: request,
      );
      actionStatus = LoadStatus.success;
      return saleId;
    } catch (exception) {
      actionStatus = LoadStatus.error;
      actionError = _messageFor(exception);
      rethrow;
    } finally {
      notifyListeners();
    }
  }

  String _messageFor(Object exception) {
    if (exception is ApiException) {
      return exception.message;
    }

    return exception.toString().replaceFirst('Exception: ', '');
  }
}

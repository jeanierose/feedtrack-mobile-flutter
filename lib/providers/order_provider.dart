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
  bool _disposed = false;
  Future<void>? _loadFlight;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  Future<void> loadOrders() {
    if (_disposed) return Future.value();
    return _loadFlight ??= Future<void>.microtask(_loadOrders).whenComplete(() {
      _loadFlight = null;
    });
  }

  Future<void> reloadOrdersAfterAction() async {
    await _loadFlight;
    await loadOrders();
  }

  Future<void> _loadOrders() async {
    if (_disposed) return;
    status = LoadStatus.loading;
    error = null;
    notifyListeners();

    try {
      final saved = await orderService.getOrders();
      if (_disposed) return;
      orders = saved;
      status = orders.isEmpty ? LoadStatus.empty : LoadStatus.success;
    } catch (exception) {
      if (_disposed) return;
      status = LoadStatus.error;
      error = _messageFor(exception);
    } finally {
      notifyListeners();
    }
  }

  Future<int> createOrder(CreateOrderRequest request) async {
    return _submit(() => orderService.createOrder(request));
  }

  Future<OrderSummary> submitOrder(CreateOrderRequest request) {
    return _submit(() => orderService.submitOrder(request));
  }

  Future<T> _submit<T>(Future<T> Function() save) async {
    if (actionStatus == LoadStatus.loading) {
      throw StateError('An order action is already in progress.');
    }
    actionStatus = LoadStatus.loading;
    actionError = null;
    notifyListeners();

    try {
      final saved = await save();
      actionStatus = LoadStatus.success;
      return saved;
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
  }) {
    return _submit(
      () => orderService.updateDeliveryStatus(
        orderId: orderId,
        deliveryStatus: completed ? 'completed' : 'pending',
      ),
    );
  }

  Future<void> confirmDelivery(int orderId) {
    return _submit(() => orderService.confirmDelivery(orderId));
  }

  Future<int> completeSale({
    required int orderId,
    required CompleteOrderSaleRequest request,
  }) {
    return _submit(
      () => orderService.completeSale(orderId: orderId, request: request),
    );
  }

  String _messageFor(Object exception) {
    if (exception is ApiException) {
      return exception.message;
    }

    return exception.toString().replaceFirst('Exception: ', '');
  }
}

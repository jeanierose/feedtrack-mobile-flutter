import 'dart:async';

import 'package:feedtrack_fluttermobile/api/api_exception.dart';
import 'package:feedtrack_fluttermobile/models/inventory_item.dart';
import 'package:feedtrack_fluttermobile/models/load_status.dart';
import 'package:feedtrack_fluttermobile/models/order_summary.dart';
import 'package:feedtrack_fluttermobile/providers/inventory_provider.dart';
import 'package:feedtrack_fluttermobile/providers/order_provider.dart';
import 'package:feedtrack_fluttermobile/services/inventory_service.dart';
import 'package:feedtrack_fluttermobile/services/order_service.dart';
import 'package:flutter_test/flutter_test.dart';

class DeferredOrders extends OrderService {
  final fetch = Completer<List<OrderSummary>>();
  int requests = 0;

  @override
  Future<List<OrderSummary>> getOrders() {
    requests++;
    return fetch.future;
  }
}

class DeferredInventory extends InventoryService {
  final fetch = Completer<List<InventoryItem>>();
  int requests = 0;

  @override
  Future<List<InventoryItem>> getInventory() {
    requests++;
    return fetch.future;
  }
}

void main() {
  test('orders share one refresh and keep existing rows if it fails', () async {
    final service = DeferredOrders();
    final provider = OrderProvider(orderService: service)
      ..orders = const [
        OrderSummary(
          id: 1,
          orderNumber: 'ORD-1',
          customerName: 'Customer',
          orderStatus: 'pending',
          paymentStatus: 'pending',
          totalAmount: 50,
          items: [],
        ),
      ];
    addTearDown(provider.dispose);
    final first = provider.loadOrders();
    expect(provider.loadOrders(), same(first));
    await Future<void>.delayed(Duration.zero);
    expect(service.requests, 1);
    expect(provider.orders.single.orderNumber, 'ORD-1');
    service.fetch.completeError(const ApiException('Order list unavailable'));
    await first;
    expect(provider.status, LoadStatus.error);
    expect(provider.orders.single.orderNumber, 'ORD-1');
    expect(provider.error, 'Order list unavailable');
  });

  test(
    'inventory shares one refresh and retains quantities after failure',
    () async {
      final service = DeferredInventory();
      final provider = InventoryProvider(inventoryService: service)
        ..items = const [
          InventoryItem(
            id: 1,
            itemType: 'raw_material',
            name: 'Corn',
            stockQuantity: 440,
            unit: 'kg',
            reorderLevel: 450,
          ),
        ];
      addTearDown(provider.dispose);
      final first = provider.loadInventory();
      expect(provider.loadInventory(), same(first));
      await Future<void>.delayed(Duration.zero);
      expect(service.requests, 1);
      service.fetch.completeError(const ApiException('Inventory unavailable'));
      await first;
      expect(provider.inventoryStatus, LoadStatus.error);
      expect(provider.items.single.stockQuantity, 440);
      expect(provider.items.single.reorderLevel, 450);
      expect(provider.inventoryError, 'Inventory unavailable');
    },
  );
}

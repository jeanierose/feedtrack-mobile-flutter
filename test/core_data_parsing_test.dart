import 'package:feedtrack_fluttermobile/api/api_response.dart';
import 'package:feedtrack_fluttermobile/models/dashboard_summary.dart';
import 'package:feedtrack_fluttermobile/models/feed_product.dart';
import 'package:feedtrack_fluttermobile/models/inventory_item.dart';
import 'package:feedtrack_fluttermobile/models/order_summary.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads list rows from Laravel data envelope', () {
    final rows = ApiResponse.readDataList({
      'success': true,
      'data': [
        {'id': 1},
      ],
    });

    expect(rows, hasLength(1));
    expect(rows.first['id'], 1);
  });

  test('parses feed product from Laravel feed response row', () {
    final feed = FeedProduct.fromJson({
      'id': 7,
      'feed_name': 'Hog Grower',
      'category': 'Swine',
      'density': 'High Density',
      'description': 'Grower ration',
      'price': '1250.50',
      'unit': 'sack',
      'stock_quantity': '42.25',
    });

    expect(feed.id, 7);
    expect(feed.name, 'Hog Grower');
    expect(feed.price, 1250.50);
    expect(feed.stockQuantity, 42.25);
    expect(feed.isAvailable, isTrue);
  });

  test('parses order summary with item summaries', () {
    final order = OrderSummary.fromJson({
      'id': 3,
      'order_number': 'ORD-0003',
      'customer_name': 'Juan Dela Cruz',
      'order_date': '2026-09-13',
      'order_status': 'pending',
      'payment_status': 'pending',
      'total_amount': '2500.00',
      'items_summary': [
        {'feed_name': 'Starter', 'quantity': '2.00'},
      ],
    });

    expect(order.id, 3);
    expect(order.orderNumber, 'ORD-0003');
    expect(order.totalAmount, 2500);
    expect(order.items, hasLength(1));
    expect(order.items.first.feedName, 'Starter');
  });

  test('parses dashboard summary numeric fields', () {
    final summary = DashboardSummary.fromJson({
      'feed_produced': '500.50',
      'production_batches': 4,
      'pending_orders': 2,
      'completed_orders': '8',
      'transactions': 10,
      'total_revenue': '12500.75',
    });

    expect(summary.feedProduced, 500.50);
    expect(summary.productionBatches, 4);
    expect(summary.pendingOrders, 2);
    expect(summary.completedOrders, 8);
    expect(summary.transactions, 10);
    expect(summary.totalRevenue, 12500.75);
  });

  test('order decoder distinguishes a real zero from an invalid amount', () {
    final order = <String, dynamic>{'id': 1, 'total_amount': '0.00'};
    expect(OrderSummary.fromJson(order).totalAmount, 0);

    for (final invalid in [null, 'unavailable', 'NaN']) {
      expect(
        () => OrderSummary.fromJson({...order, 'total_amount': invalid}),
        throwsFormatException,
      );
    }
    expect(
      () => OrderSummary.fromJson({
        ...order,
        'items': [
          {'feed_name': 'Starter', 'quantity': null},
        ],
      }),
      throwsFormatException,
    );
  });

  test('parses critical inventory alert rows', () {
    final item = InventoryItem.fromJson({
      'id': 9,
      'item_type': 'raw_material',
      'name': 'Corn',
      'stock_quantity': '0.00',
      'unit': 'kg',
      'reorder_level': '50.00',
      'status': 'out_of_stock',
    });

    expect(item.id, 9);
    expect(item.name, 'Corn');
    expect(item.stockQuantity, 0);
    expect(item.reorderLevel, 50);
    expect(item.status, 'out_of_stock');
    expect(item.isCritical, isTrue);
    expect(item.displayStatus, 'OUT OF STOCK');
  });
}

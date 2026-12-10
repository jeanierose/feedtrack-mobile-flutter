import 'package:feedtrack_fluttermobile/models/order_summary.dart';
import 'package:feedtrack_fluttermobile/models/transaction_requests.dart';
import 'package:feedtrack_fluttermobile/screens/orders/customer_order_actions.dart';
import 'package:feedtrack_fluttermobile/services/order_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

OrderSummary _order({required bool canEdit}) => OrderSummary(
  id: 7,
  orderNumber: 'ORD-0007',
  customerName: 'Customer',
  orderStatus: canEdit ? 'pending' : 'approved',
  paymentStatus: 'pending',
  totalAmount: 100,
  canCustomerEdit: canEdit,
  items: const [
    OrderItemSummary(feedId: 3, feedName: 'Hog Starter', quantity: 1),
    OrderItemSummary(feedId: 8, feedName: 'Chick Grower', quantity: 2),
  ],
);

class _Orders extends OrderService {
  List<OrderLineItemRequest>? savedItems;
  @override
  Future<OrderSummary> updateOrder(
    int id,
    List<OrderLineItemRequest> items,
  ) async {
    expect(id, 7);
    savedItems = items;
    return _order(canEdit: true);
  }
}

void main() {
  testWidgets('line removal submits only the kept item to the server', (
    tester,
  ) async {
    final service = _Orders();
    var refreshes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomerOrderActions(
            order: _order(canEdit: true),
            service: service,
            refresh: () => refreshes++,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Edit quantities'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep Hog Starter'));
    await tester.tap(find.text('Keep Chick Grower'));
    await tester.pumpAndSettle();
    expect(find.text('Keep at least one order item.'), findsOneWidget);
    await tester.tap(find.text('Save changes'));
    expect(service.savedItems, isNull);

    await tester.tap(find.text('Keep Chick Grower'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(service.savedItems?.single.feedId, 8);
    expect(service.savedItems?.single.quantity, 2);
    expect(refreshes, 1);
    expect(find.text('Order Updated'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  });

  testWidgets('orders marked locked by Laravel offer no edit or cancellation', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomerOrderActions(
            order: _order(canEdit: false),
            service: _Orders(),
            refresh: () {},
          ),
        ),
      ),
    );
    expect(find.text('Edit quantities'), findsNothing);
    expect(find.text('Cancel order'), findsNothing);
  });

  testWidgets('editing a pending raw material keeps its selling option', (
    tester,
  ) async {
    final service = _Orders();
    final order = OrderSummary.fromJson({
      'id': 7,
      'order_number': 'ORD-0007',
      'order_status': 'pending',
      'can_customer_edit': true,
      'total_amount': '40.50',
      'items': [
        {
          'raw_material_id': 7,
          'selling_option_id': 13,
          'feed_name': 'Cracked Corn',
          'quantity': '2.00',
          'unit': 'kg',
          'unit_price': '20.25',
        },
      ],
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomerOrderActions(
            order: order,
            service: service,
            refresh: () {},
          ),
        ),
      ),
    );
    await tester.tap(find.text('Edit quantities'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '1.25');
    await tester.tap(find.text('Save changes'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(service.savedItems?.single.toJson(), {
      'raw_material_id': 7,
      'selling_option_id': 13,
      'quantity': 1.25,
    });
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  });
}

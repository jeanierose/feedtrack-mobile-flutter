import 'package:feedtrack_fluttermobile/app/feedtrack_ui.dart';
import 'package:feedtrack_fluttermobile/models/order_summary.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('cancelled orders display the server payment label', (
    tester,
  ) async {
    final order = OrderSummary.fromJson({
      'id': 1,
      'order_status': 'cancelled',
      'payment_status': 'pending',
      'payment_status_display': 'not_applicable',
      'payment_status_label': 'Not Applicable',
      'total_amount': '50.00',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: Wrap(children: feedTrackOrderBadges(order))),
      ),
    );
    expect(find.textContaining('Not Applicable'), findsOneWidget);
    expect(find.textContaining('Pending'), findsNothing);
    expect(order.paymentStatus, 'pending');
    expect(order.isPaid, false);
  });

  testWidgets('narrow records expose readable statuses and detail actions', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 280,
              child: FeedTrackRecordCard(
                title: 'ORD-0004',
                subtitle: 'Customer order',
                statuses: const [
                  FeedTrackStatusBadge('pending', label: 'Approval'),
                  FeedTrackStatusBadge('ready_for_dispatch', label: 'Delivery'),
                ],
                onDetails: () {},
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Approval · Pending'), findsOneWidget);
    expect(find.text('Delivery · Ready for Dispatch'), findsOneWidget);
    expect(find.text('View Details'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('formats zero and grouped currency without inventing values', () {
    expect(feedTrackMoney(0), '₱0.00');
    expect(feedTrackMoney(12500), '₱12,500.00');
  });
}

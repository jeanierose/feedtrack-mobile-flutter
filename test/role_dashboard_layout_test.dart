import 'package:feedtrack_fluttermobile/app/dashboard_page_chrome.dart';
import 'package:feedtrack_fluttermobile/app/theme.dart';
import 'package:feedtrack_fluttermobile/models/customer_service_request.dart';
import 'package:feedtrack_fluttermobile/models/dashboard_summary.dart';
import 'package:feedtrack_fluttermobile/models/feed_product.dart';
import 'package:feedtrack_fluttermobile/models/load_status.dart';
import 'package:feedtrack_fluttermobile/models/order_summary.dart';
import 'package:feedtrack_fluttermobile/models/sale_receipt.dart';
import 'package:feedtrack_fluttermobile/providers/auth_provider.dart';
import 'package:feedtrack_fluttermobile/providers/dashboard_provider.dart';
import 'package:feedtrack_fluttermobile/providers/feed_provider.dart';
import 'package:feedtrack_fluttermobile/providers/order_provider.dart';
import 'package:feedtrack_fluttermobile/providers/sale_provider.dart';
import 'package:feedtrack_fluttermobile/providers/service_request_provider.dart';
import 'package:feedtrack_fluttermobile/screens/cashier/cashier_dashboard.dart';
import 'package:feedtrack_fluttermobile/screens/customer/customer_dashboard.dart';
import 'package:feedtrack_fluttermobile/services/order_service.dart';
import 'package:feedtrack_fluttermobile/services/sale_service.dart';
import 'package:feedtrack_fluttermobile/services/service_request_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Orders extends OrderService {
  static const sample = OrderSummary(
    id: 42,
    orderNumber: 'ORD-42',
    customerName: 'Dela Cruz Farm',
    orderStatus: 'approved',
    paymentStatus: 'pending',
    deliveryStatus: 'pending',
    totalAmount: 1500,
    items: [OrderItemSummary(feedName: 'Hog Starter', quantity: 2)],
  );

  @override
  Future<List<OrderSummary>> getOrders() async => const [sample];

  @override
  Future<OrderSummary> getOrder(int orderId) async => sample;
}

class _Sales extends SaleService {
  @override
  Future<List<SaleReceipt>> getSales() async => const [];
}

class _Requests extends ServiceRequestService {
  @override
  Future<List<CustomerServiceRequest>> history() async => const [];
}

void main() {
  for (final width in [
    320.0,
    360.0,
    390.0,
    393.0,
    414.0,
    415.0,
    430.0,
    768.0,
  ]) {
    testWidgets(
      'role dashboard identity and title fit at ${width.toInt()} px',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final (dashboard, role, title) in [
          (const CashierDashboardUI(), 'Cashier', 'New Sale Transaction'),
          (const CustomerDashboardUI(), 'Customer', 'Home'),
        ]) {
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider(create: (_) => AuthProvider()),
                ChangeNotifierProvider(
                  create: (_) => DashboardProvider()
                    ..cashierStatus = LoadStatus.success
                    ..cashierSummary = const DashboardSummary(
                      feedProduced: 0,
                      productionBatches: 0,
                      pendingOrders: 1,
                      completedOrders: 0,
                      transactions: 1,
                      totalRevenue: 1500,
                      todayRevenue: 1500,
                    ),
                ),
                ChangeNotifierProvider(
                  create: (_) => FeedProvider()
                    ..status = LoadStatus.success
                    ..feeds = const [
                      FeedProduct(
                        id: 1,
                        name: 'Hog Starter',
                        category: 'Swine',
                        unit: 'sack',
                        price: 100,
                        stockQuantity: 10,
                      ),
                    ],
                ),
                ChangeNotifierProvider(
                  create: (_) => OrderProvider(orderService: _Orders())
                    ..status = LoadStatus.success
                    ..orders = const [_Orders.sample],
                ),
                ChangeNotifierProvider(
                  create: (_) => SaleProvider(saleService: _Sales()),
                ),
                ChangeNotifierProvider(
                  create: (_) => ServiceRequestProvider(service: _Requests()),
                ),
              ],
              child: MaterialApp(theme: AppTheme.lightTheme, home: dashboard),
            ),
          );
          await tester.pumpAndSettle();

          final header = find.byType(AppBar);
          expect(
            find.descendant(of: header, matching: find.text(role)),
            findsOne,
          );
          expect(tester.getSize(header).width, width);
          void expectPageTitle(String title) {
            final pageTitle = find.descendant(
              of: find.byType(DashboardPageTitle),
              matching: find.text(title),
            );
            expect(
              tester.getTopLeft(pageTitle).dy,
              greaterThanOrEqualTo(tester.getBottomLeft(header).dy),
            );
            expect(tester.getTopLeft(pageTitle).dx, 16);
            expect(tester.takeException(), isNull, reason: '$role $title');
          }

          expectPageTitle(title);

          if (dashboard is CustomerDashboardUI) {
            final product = find.text('Hog Starter');
            final card = find.ancestor(
              of: product,
              matching: find.byType(Card),
            );
            expect(tester.getSize(card).width, width - 32);
            await tester.tapAt(tester.getCenter(card));
            await tester.pumpAndSettle();
            expectPageTitle('Hog Starter');
            expect(find.text('Add to Cart'), findsOne);
            await tester.tap(find.byTooltip('Open cart'));
            await tester.pumpAndSettle();
            expectPageTitle('My Cart');
          }

          final tabs = dashboard is CashierDashboardUI
              ? const {
                  'Home': 'Home',
                  'Orders': 'Customer Orders',
                  'Reports': 'Sales Reports',
                  'Profile': 'Profile',
                }
              : const {
                  'Products': 'Products',
                  'Request': 'Request Service',
                  'Orders': 'My Orders',
                  'Profile': 'Profile',
                };
          for (final tab in tabs.entries) {
            await tester.tap(
              find.descendant(
                of: find.byType(BottomNavigationBar),
                matching: find.text(tab.key),
              ),
            );
            await tester.pumpAndSettle();
            expectPageTitle(tab.value);
            if (tab.key == 'Orders') {
              await tester.tap(find.text(_Orders.sample.orderNumber));
              await tester.pumpAndSettle();
              expect(find.text('Order Details'), findsOne);
              expect(tester.takeException(), isNull);
              await tester.pageBack();
              await tester.pumpAndSettle();
            }
          }
        }
      },
    );
  }
}

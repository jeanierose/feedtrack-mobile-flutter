import 'package:feedtrack_fluttermobile/models/dashboard_summary.dart';
import 'package:feedtrack_fluttermobile/models/feed_product.dart';
import 'package:feedtrack_fluttermobile/models/inventory_item.dart';
import 'package:feedtrack_fluttermobile/models/load_status.dart';
import 'package:feedtrack_fluttermobile/models/order_summary.dart';
import 'package:feedtrack_fluttermobile/providers/auth_provider.dart';
import 'package:feedtrack_fluttermobile/providers/dashboard_provider.dart';
import 'package:feedtrack_fluttermobile/providers/feed_provider.dart';
import 'package:feedtrack_fluttermobile/providers/inventory_provider.dart';
import 'package:feedtrack_fluttermobile/providers/order_provider.dart';
import 'package:feedtrack_fluttermobile/providers/production_batch_provider.dart';
import 'package:feedtrack_fluttermobile/providers/sale_provider.dart';
import 'package:feedtrack_fluttermobile/screens/cashier/cashier_dashboard.dart';
import 'package:feedtrack_fluttermobile/screens/customer/customer_dashboard.dart';
import 'package:feedtrack_fluttermobile/screens/production/production_dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

Widget _wrapWithProviders({
  required Widget child,
  required FeedProvider feedProvider,
  required InventoryProvider inventoryProvider,
  required OrderProvider orderProvider,
  required DashboardProvider dashboardProvider,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => AuthProvider()),
      ChangeNotifierProvider.value(value: feedProvider),
      ChangeNotifierProvider.value(value: inventoryProvider),
      ChangeNotifierProvider.value(value: orderProvider),
      ChangeNotifierProvider.value(value: dashboardProvider),
      ChangeNotifierProvider(create: (_) => ProductionBatchProvider()),
      ChangeNotifierProvider(create: (_) => SaleProvider()),
    ],
    child: MaterialApp(home: child),
  );
}

InventoryProvider _loadedInventoryProvider() {
  return InventoryProvider()
    ..inventoryStatus = LoadStatus.success
    ..items = const [
      InventoryItem(
        id: 5,
        itemType: 'raw_material',
        name: 'Corn',
        stockQuantity: 5,
        reorderLevel: 20,
        unit: 'kg',
        status: 'low_stock',
      ),
    ]
    ..alertStatus = LoadStatus.success
    ..criticalAlerts = const [
      InventoryItem(
        id: 5,
        itemType: 'raw_material',
        name: 'Corn',
        stockQuantity: 5,
        reorderLevel: 20,
        unit: 'kg',
        status: 'low_stock',
      ),
    ];
}

FeedProvider _loadedFeedProvider() {
  return FeedProvider()
    ..status = LoadStatus.success
    ..feeds = const [
      FeedProduct(
        id: 7,
        name: 'Hog Starter',
        category: 'Swine',
        density: 'High Density',
        price: 1880,
        unit: 'sack',
        stockQuantity: 12,
      ),
    ];
}

OrderProvider _loadedOrderProvider() {
  return OrderProvider()
    ..status = LoadStatus.success
    ..orders = const [
      OrderSummary(
        id: 42,
        orderNumber: '#42',
        customerName: 'Dela Cruz Farm',
        orderStatus: 'pending',
        paymentStatus: 'pending',
        totalAmount: 3760,
        items: [OrderItemSummary(feedName: 'Hog Starter', quantity: 2)],
      ),
    ];
}

DashboardProvider _loadedDashboardProvider() {
  return DashboardProvider()
    ..productionStatus = LoadStatus.success
    ..cashierStatus = LoadStatus.success
    ..productionSummary = const DashboardSummary(
      feedProduced: 1250,
      productionBatches: 4,
      pendingOrders: 1,
      completedOrders: 0,
      transactions: 0,
      totalRevenue: 0,
    )
    ..cashierSummary = const DashboardSummary(
      feedProduced: 0,
      productionBatches: 0,
      pendingOrders: 1,
      completedOrders: 3,
      transactions: 5,
      totalRevenue: 9125,
    );
}

void main() {
  testWidgets('customer dashboard renders feed products from FeedProvider', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrapWithProviders(
        child: const CustomerDashboardUI(),
        feedProvider: _loadedFeedProvider(),
        inventoryProvider: _loadedInventoryProvider(),
        orderProvider: _loadedOrderProvider(),
        dashboardProvider: _loadedDashboardProvider(),
      ),
    );

    expect(find.text('Hog Starter'), findsOneWidget);
    expect(find.text('Chick Starter Feed 25kg'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'assets/images/pigsack.png',
      ),
      findsWidgets,
    );
  });

  testWidgets('customer orders view renders orders from OrderProvider', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrapWithProviders(
        child: const CustomerDashboardUI(),
        feedProvider: _loadedFeedProvider(),
        inventoryProvider: _loadedInventoryProvider(),
        orderProvider: _loadedOrderProvider(),
        dashboardProvider: _loadedDashboardProvider(),
      ),
    );

    await tester.tap(find.text('Orders'));
    await tester.pump();

    expect(find.text('#42'), findsOneWidget);
    expect(find.text('Dela Cruz Farm'), findsNothing);
    expect(find.text('ORD-2054'), findsNothing);
  });

  testWidgets(
    'cashier disables complete sale while sale submission is loading',
    (tester) async {
      final saleProvider = SaleProvider()..status = LoadStatus.loading;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider.value(value: _loadedFeedProvider()),
            ChangeNotifierProvider.value(value: _loadedInventoryProvider()),
            ChangeNotifierProvider.value(value: _loadedOrderProvider()),
            ChangeNotifierProvider.value(value: _loadedDashboardProvider()),
            ChangeNotifierProvider(create: (_) => ProductionBatchProvider()),
            ChangeNotifierProvider.value(value: saleProvider),
          ],
          child: const MaterialApp(home: CashierDashboardUI()),
        ),
      );

      final button = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Completing sale...'),
      );
      expect(button.onPressed, isNull);
    },
  );

  testWidgets('cashier POS adds, increments, and removes sale cart items', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrapWithProviders(
        child: const CashierDashboardUI(),
        feedProvider: _loadedFeedProvider(),
        inventoryProvider: _loadedInventoryProvider(),
        orderProvider: _loadedOrderProvider(),
        dashboardProvider: _loadedDashboardProvider(),
      ),
    );

    expect(find.text('No items added yet.'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Add item'));
    await tester.pumpAndSettle();

    expect(find.text('Choose feed item'), findsOneWidget);

    await tester.tap(find.text('Hog Starter').last);
    await tester.pumpAndSettle();

    expect(find.text('1 sack'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.add_circle_outline).first);
    await tester.pump();
    expect(find.text('2 sacks'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pump();
    expect(find.text('No items added yet.'), findsOneWidget);
  });

  testWidgets('production dashboard renders provider summaries and orders', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrapWithProviders(
        child: const ProductionDashboardScreen(),
        feedProvider: _loadedFeedProvider(),
        inventoryProvider: _loadedInventoryProvider(),
        orderProvider: _loadedOrderProvider(),
        dashboardProvider: _loadedDashboardProvider(),
      ),
    );

    await tester.tap(find.byIcon(Icons.home_outlined));
    await tester.pump();

    expect(find.text('1250 kg'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('Corn'), findsOneWidget);
    expect(find.text('LOW STOCK'), findsOneWidget);
    expect(find.text('Yellow Corn Kernel'), findsNothing);

    await tester.tap(find.byIcon(Icons.receipt_long_outlined));
    await tester.pump();

    expect(find.text('#42'), findsOneWidget);
    expect(find.text('Dela Cruz Farm'), findsOneWidget);
    expect(find.textContaining('Hog Starter'), findsWidgets);
  });

  testWidgets('production inventory tab filters low-stock inventory records', (
    tester,
  ) async {
    final inventoryProvider = InventoryProvider()
      ..alertStatus = LoadStatus.success
      ..criticalAlerts = const []
      ..inventoryStatus = LoadStatus.success
      ..items = const [
        InventoryItem(
          id: 1,
          itemType: 'raw_material',
          name: 'Corn',
          stockQuantity: 5,
          reorderLevel: 20,
          unit: 'kg',
          status: 'low_stock',
        ),
        InventoryItem(
          id: 2,
          itemType: 'feed_product',
          name: 'Hog Starter',
          stockQuantity: 80,
          reorderLevel: 20,
          unit: 'sack',
          status: 'ok',
        ),
      ];

    await tester.pumpWidget(
      _wrapWithProviders(
        child: const ProductionDashboardScreen(),
        feedProvider: _loadedFeedProvider(),
        inventoryProvider: inventoryProvider,
        orderProvider: _loadedOrderProvider(),
        dashboardProvider: _loadedDashboardProvider(),
      ),
    );

    await tester.tap(find.text('Inventory'));
    await tester.pump();

    expect(find.text('Corn'), findsOneWidget);
    expect(find.text('Hog Starter'), findsOneWidget);

    await tester.tap(find.text('Low stock only'));
    await tester.pump();

    expect(find.text('Corn'), findsOneWidget);
    expect(find.text('Hog Starter'), findsNothing);
  });

  testWidgets('cashier dashboard renders provider summary and sale feeds', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrapWithProviders(
        child: const CashierDashboardUI(),
        feedProvider: _loadedFeedProvider(),
        inventoryProvider: _loadedInventoryProvider(),
        orderProvider: _loadedOrderProvider(),
        dashboardProvider: _loadedDashboardProvider(),
      ),
    );

    expect(find.text('No items added yet.'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.home_outlined));
    await tester.pump();

    expect(find.text('5'), findsOneWidget);
    expect(find.text('PHP 9,125.00'), findsOneWidget);
  });
}

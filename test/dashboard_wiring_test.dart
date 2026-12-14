import 'dart:async';

import 'package:dio/dio.dart';
import 'package:feedtrack_fluttermobile/api/api_client.dart';
import 'package:feedtrack_fluttermobile/app/dashboard_page_chrome.dart';
import 'package:feedtrack_fluttermobile/app/feedtrack_ui.dart';
import 'package:feedtrack_fluttermobile/app/theme.dart';
import 'package:feedtrack_fluttermobile/api/api_exception.dart';
import 'package:feedtrack_fluttermobile/models/customer_service_request.dart';
import 'package:feedtrack_fluttermobile/models/dashboard_summary.dart';
import 'package:feedtrack_fluttermobile/models/feed_product.dart';
import 'package:feedtrack_fluttermobile/models/inventory_item.dart';
import 'package:feedtrack_fluttermobile/models/load_status.dart';
import 'package:feedtrack_fluttermobile/models/order_summary.dart';
import 'package:feedtrack_fluttermobile/models/production_batch.dart';
import 'package:feedtrack_fluttermobile/models/sale_catalog_material.dart';
import 'package:feedtrack_fluttermobile/models/sale_receipt.dart';
import 'package:feedtrack_fluttermobile/models/transaction_requests.dart';
import 'package:feedtrack_fluttermobile/models/user.dart';
import 'package:feedtrack_fluttermobile/offline/offline_reads.dart';
import 'package:feedtrack_fluttermobile/offline/offline_store.dart';
import 'package:feedtrack_fluttermobile/offline/offline_sync.dart';
import 'package:feedtrack_fluttermobile/providers/auth_provider.dart';
import 'package:feedtrack_fluttermobile/providers/dashboard_provider.dart';
import 'package:feedtrack_fluttermobile/providers/feed_provider.dart';
import 'package:feedtrack_fluttermobile/providers/inventory_provider.dart';
import 'package:feedtrack_fluttermobile/providers/mobile_production_provider.dart';
import 'package:feedtrack_fluttermobile/providers/order_provider.dart';
import 'package:feedtrack_fluttermobile/providers/production_batch_provider.dart';
import 'package:feedtrack_fluttermobile/providers/production_offline_provider.dart';
import 'package:feedtrack_fluttermobile/providers/sale_provider.dart';
import 'package:feedtrack_fluttermobile/providers/service_request_provider.dart';
import 'package:feedtrack_fluttermobile/screens/cashier/cashier_dashboard.dart';
import 'package:feedtrack_fluttermobile/screens/customer/customer_dashboard.dart';
import 'package:feedtrack_fluttermobile/screens/production/production_dashboard.dart';
import 'package:feedtrack_fluttermobile/services/dashboard_service.dart';
import 'package:feedtrack_fluttermobile/services/order_service.dart';
import 'package:feedtrack_fluttermobile/services/production_batch_service.dart';
import 'package:feedtrack_fluttermobile/services/production_prefetch_service.dart';
import 'package:feedtrack_fluttermobile/services/sale_service.dart';
import 'package:feedtrack_fluttermobile/services/service_request_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mobile_production_lifecycle_test.dart' show LifecycleFixture;
import 'production_formulation_cache_test.dart'
    show
        FixtureProductionApi,
        FixtureProductionSession,
        MemoryOfflineStorage,
        productionStaff,
        token;

class _EmptySales extends SaleService {
  @override
  Future<List<SaleReceipt>> getSales() async => const [];
}

class _SavedSale extends _EmptySales {
  final saved = Completer<int>();
  int submissions = 0;
  final receiptReads = <int>[];
  CreateWalkInSaleRequest? submittedRequest;

  @override
  Future<int> createWalkInSale(CreateWalkInSaleRequest request) {
    submissions++;
    submittedRequest = request;
    return saved.future;
  }

  @override
  Future<SaleReceipt> getReceipt(int saleId) async {
    receiptReads.add(saleId);
    return SaleReceipt.fromJson({
      'id': saleId,
      'receipt_number': 'SALE-$saleId',
      'customer_name': 'Walk-in customer',
      'total_amount': '1880.00',
      'payment_method': 'cash',
      'payment_amount': '2000.00',
      'change_amount': '120.00',
      'items': <Map<String, dynamic>>[],
    });
  }
}

SaleCatalogMaterial _cornOption(int optionId, String name, String type) =>
    SaleCatalogMaterial.fromJson({
      'id': 7,
      'selling_option_id': optionId,
      'material_name': name,
      'raw_material_name': 'Corn',
      'option_name': name,
      'processing_type': type,
      'processing_charge_per_kg': type == 'whole' ? '0.00' : '1.50',
      'sale_labor_charge': '0.00',
      'selling_price_per_kg': '20.25',
      'stock_quantity': '3.50',
      'unit': 'kg',
    });

class _RawMaterialSales extends _SavedSale {
  @override
  Future<List<SaleCatalogMaterial>> getRawMaterialCatalog() async => [
    _cornOption(13, 'Cracked Corn', 'cracking'),
    _cornOption(14, 'Whole Corn', 'whole'),
  ];
}

class _UnconfirmedSale extends _SavedSale {
  final requests = <CreateWalkInSaleRequest>[];

  @override
  Future<int> createWalkInSale(CreateWalkInSaleRequest request) async {
    requests.add(request);
    if (requests.length == 1) {
      throw const ApiException(
        'The request timed out.',
        transportFailure: true,
      );
    }
    return 15;
  }
}

class _LoadedFeeds extends FeedProvider {
  @override
  Future<void> loadFeeds() async {}
}

class _RepricedFeeds extends _LoadedFeeds {
  static const original = FeedProduct(
    id: 7,
    name: 'Hog Starter',
    price: 1880,
    unit: 'sack',
    stockQuantity: 12,
  );

  _RepricedFeeds() {
    status = LoadStatus.success;
    feeds = [original];
  }

  @override
  Future<void> loadFeeds() async {
    feeds = const [
      FeedProduct(
        id: 7,
        name: 'Hog Starter',
        price: 1900,
        unit: 'sack',
        stockQuantity: 12,
      ),
    ];
    notifyListeners();
  }
}

class _LoadedInventory extends InventoryProvider {
  @override
  Future<void> loadInventory() async {}

  @override
  Future<void> loadCriticalAlerts() async {}
}

class _LoadedDashboard extends DashboardProvider {
  _LoadedDashboard({super.dashboardService});

  @override
  Future<void> loadCashierSummary() async {}
}

class _TodayDashboardService extends DashboardService {
  final requested = <int>[];

  @override
  Future<DashboardSummary> getCashierReport(int days) async {
    requested.add(days);
    return const DashboardSummary(
      feedProduced: 0,
      productionBatches: 0,
      pendingOrders: 0,
      completedOrders: 0,
      transactions: 1,
      totalRevenue: 1325,
      businessDate: '2026-11-25',
      periodStart: '2026-11-25',
      bestSellingProducts: [DashboardMetric('Hog Starter', 1325)],
    );
  }
}

class _DatedSales extends _EmptySales {
  @override
  Future<List<SaleReceipt>> getSales() async => [
    for (final day in [24, 25, 25])
      SaleReceipt.fromJson({
        'id': day,
        'receipt_number': 'SALE-$day',
        'sale_date': '2026-11-$day',
        'total_amount': '1325.00',
        'payment_amount': '1500.00',
        'change_amount': '175.00',
        'items': <Object>[],
      }),
  ];
}

class _HomeSummary extends _LoadedDashboard {
  int refreshes = 0;

  @override
  Future<void> loadProductionSummary() async {
    refreshes++;
    productionSummary = const DashboardSummary(
      feedProduced: 0,
      productionBatches: 0,
      pendingOrders: 0,
      completedOrders: 0,
      transactions: 0,
      totalRevenue: 0,
      completedDeliveries: 0,
    );
    productionStatus = LoadStatus.success;
    notifyListeners();
  }
}

class _DeferredHomeSummary extends _LoadedDashboard {
  final requests = <Completer<DashboardSummary>>[];

  @override
  Future<void> loadProductionSummary() async {
    final request = Completer<DashboardSummary>();
    requests.add(request);
    productionSummary = await request.future;
    notifyListeners();
  }
}

class _DeferredDailyService extends DashboardService {
  final requests = <Completer<DashboardSummary>>[];

  @override
  Future<DashboardSummary> getProductionSummary() {
    final result = Completer<DashboardSummary>();
    requests.add(result);
    return result.future;
  }
}

const _productionUser = User(
  id: 11,
  firstName: 'Production',
  lastName: 'Staff',
  email: 'production@example.test',
  role: User.roleProductionStaff,
  status: User.statusApproved,
);

class _EmptyBatches extends ProductionBatchService {
  @override
  Future<({List<ProductionBatch> batches, int? nextPage})> getBatches({
    required int page,
  }) async => (batches: const <ProductionBatch>[], nextPage: null);
}

class _SavedBatches extends _EmptyBatches {
  @override
  Future<({List<ProductionBatch> batches, int? nextPage})> getBatches({
    required int page,
  }) async => (
    batches: [
      ProductionBatch.fromJson({
        'id': 3,
        'batch_code': 'BATCH-3',
        'feed_name': 'Hog Starter',
        'category': 'Swine',
        'batch_date': '2026-11-25',
        'total_weight': '75.00',
        'full_sacks': 1,
        'remaining_kg': '25.00',
        'status': 'completed',
        'created_at': '2026-11-25T09:30:00Z',
        'producer_name': 'Test Producer',
        'inventory_movements': [
          {
            'material_name': 'Corn',
            'stock_before': '100.00',
            'stock_after': '25.00',
            'unit': 'kg',
          },
        ],
        'raw_materials': [
          {'material_name': 'Corn', 'deducted_quantity': '75.00', 'unit': 'kg'},
        ],
      }),
    ],
    nextPage: null,
  );
}

class _PagedBatches extends _EmptyBatches {
  @override
  Future<({List<ProductionBatch> batches, int? nextPage})> getBatches({
    required int page,
  }) async => (
    batches: [
      for (final id in page == 1 ? [8, 7, 6, 5, 4] : [4, 3])
        ProductionBatch.fromJson({
          'id': id,
          'batch_code': 'BATCH-$id',
          'batch_date': '2026-11-25',
          'feed_name': 'Hog Starter',
          'total_weight': '50.00',
          'full_sacks': 1,
          'remaining_kg': '0.00',
          'status': 'completed',
        }),
    ],
    nextPage: page == 1 ? 2 : null,
  );
}

class _WritableBatches extends _EmptyBatches {
  ProductionBatchRequest? saved;
  ApiException? failure;
  int attempts = 0;

  @override
  Future<int> createBatch(ProductionBatchRequest request) async {
    attempts++;
    if (failure case final error?) throw error;
    saved = request;
    return 61;
  }
}

class _CustomerOrders extends OrderService {
  final saved = Completer<OrderSummary>();
  OrderSummary? _order;
  int submissions = 0;
  CreateOrderRequest? submittedRequest;

  @override
  Future<OrderSummary> submitOrder(CreateOrderRequest request) async {
    submissions++;
    submittedRequest = request;
    return _order = await saved.future;
  }

  @override
  Future<List<OrderSummary>> getOrders() async => [?_order];
}

class _CustomerRequests extends ServiceRequestService {
  final saved = Completer<CustomerServiceRequest>();
  CustomerServiceRequest? _request;
  int submissions = 0;
  Map<String, Object?>? payload;

  @override
  Future<CustomerServiceRequest> submit(Map<String, Object?> data) async {
    submissions++;
    payload = data;
    return _request = await saved.future;
  }

  @override
  Future<List<CustomerServiceRequest>> history() async => [?_request];
}

Widget _wrapWithProviders({
  required Widget child,
  required FeedProvider feedProvider,
  required InventoryProvider inventoryProvider,
  required OrderProvider orderProvider,
  required DashboardProvider dashboardProvider,
  ServiceRequestService? serviceRequests,
  SaleService? sales,
  ProductionBatchService? batches,
  ApiClient? apiClient,
  bool scopedToPage = false,
}) {
  final scoped = MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => AuthProvider()),
      ChangeNotifierProvider.value(value: feedProvider),
      ChangeNotifierProvider.value(value: inventoryProvider),
      ChangeNotifierProvider.value(value: orderProvider),
      ChangeNotifierProvider.value(value: dashboardProvider),
      ChangeNotifierProvider(
        create: (_) => ProductionBatchProvider(
          productionBatchService: batches ?? _EmptyBatches(),
        ),
      ),
      ChangeNotifierProvider(
        create: (_) => SaleProvider(saleService: sales ?? _EmptySales()),
      ),
      if (serviceRequests != null)
        ChangeNotifierProvider(
          create: (_) => ServiceRequestProvider(service: serviceRequests),
        ),
    ],
    child: scopedToPage
        ? child
        : MaterialApp(theme: AppTheme.lightTheme, home: child),
  );
  final app = scopedToPage
      ? MaterialApp(theme: AppTheme.lightTheme, home: scoped)
      : scoped;
  return apiClient == null
      ? app
      : Provider<ApiClient>.value(value: apiClient, child: app);
}

InventoryProvider _loadedInventoryProvider() {
  return _LoadedInventory()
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

FeedProvider _loadedFeedProvider({String unit = 'sack'}) {
  return _LoadedFeeds()
    ..status = LoadStatus.success
    ..feeds = [
      FeedProduct(
        id: 7,
        name: 'Hog Starter',
        category: 'Swine',
        density: 'High Density',
        price: 1880,
        unit: unit,
        stockQuantity: 12,
      ),
    ];
}

class _LoadedOrders extends OrderService {
  static const orders = [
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

  @override
  Future<OrderSummary> getOrder(int orderId) async =>
      orders.singleWhere((order) => order.id == orderId);
}

OrderProvider _loadedOrderProvider() =>
    OrderProvider(orderService: _LoadedOrders())
      ..status = LoadStatus.success
      ..orders = _LoadedOrders.orders;

class _DelayedApproval extends _LoadedOrders {
  final confirmation = Completer<void>();
  int submissions = 0;
  int listReads = 0;
  int detailReads = 0;
  String status = 'pending';

  OrderSummary get record => OrderSummary(
    id: 42,
    orderNumber: '#42',
    customerName: 'Dela Cruz Farm',
    orderStatus: status,
    paymentStatus: 'pending',
    totalAmount: 3760,
    items: const [],
  );

  @override
  Future<List<OrderSummary>> getOrders() async {
    listReads++;
    return [record];
  }

  @override
  Future<OrderSummary> getOrder(int orderId) async {
    detailReads++;
    return record;
  }

  @override
  Future<void> updateDeliveryStatus({
    required int orderId,
    required String deliveryStatus,
  }) async {
    submissions++;
    await confirmation.future;
    status = 'approved';
  }
}

class _RejectedApproval extends _LoadedOrders {
  _RejectedApproval(this.statusCode);

  final int statusCode;
  int submissions = 0;

  @override
  Future<void> updateDeliveryStatus({
    required int orderId,
    required String deliveryStatus,
  }) async {
    submissions++;
    throw ApiException(
      'Approval temporarily unavailable.',
      statusCode: statusCode,
    );
  }
}

class _CountingOrders extends OrderService {
  int reads = 0;

  @override
  Future<List<OrderSummary>> getOrders() async {
    reads++;
    return const [];
  }
}

DashboardProvider _loadedDashboardProvider({DashboardService? service}) {
  return _LoadedDashboard(dashboardService: service)
    ..productionStatus = LoadStatus.success
    ..cashierStatus = LoadStatus.success
    ..productionSummary = DashboardSummary.fromJson({
      'feed_produced': '1250.00',
      'production_batches': 4,
      'pending_orders': 1,
      'completed_orders': 0,
      'completed_deliveries': 1,
      'today': {
        'date': '2026-11-25',
        'feed_produced': '25.25',
        'production_batches': 1,
        'missing_material_snapshots': 0,
        'raw_material_usage': [
          {'material_name': 'Yellow Corn', 'total_used': '10.25', 'unit': 'kg'},
        ],
      },
    })
    ..cashierSummary = const DashboardSummary(
      feedProduced: 0,
      productionBatches: 0,
      pendingOrders: 1,
      completedOrders: 3,
      transactions: 5,
      totalRevenue: 9125,
      todayRevenue: 1200,
    );
}

void main() {
  testWidgets('customer checks out a processed option alongside feed', (
    tester,
  ) async {
    final service = _CustomerOrders();
    final catalog = _loadedFeedProvider()
      ..rawMaterials = [_cornOption(13, 'Cracked Corn', 'cracking')];
    await tester.pumpWidget(
      _wrapWithProviders(
        child: const CustomerDashboardUI(),
        feedProvider: catalog,
        inventoryProvider: _loadedInventoryProvider(),
        orderProvider: OrderProvider(orderService: service),
        dashboardProvider: _loadedDashboardProvider(),
      ),
    );
    await tester.pumpAndSettle();
    final feed = find.text('Hog Starter');
    await tester.ensureVisible(feed);
    await tester.tap(feed);
    await tester.pumpAndSettle();
    final add = find.text('Add to Cart');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Products'));
    await tester.pumpAndSettle();
    final raw = find.text('Cracked Corn');
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
    await tester.pumpAndSettle();
    await tester.tap(raw);
    await tester.pumpAndSettle();
    expect(find.text('Cracked Raw Material · Corn'), findsOneWidget);
    expect(find.text('Processing Included: PHP 1.50 per kg'), findsOneWidget);
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    final place = find.text('Place Order');
    await tester.ensureVisible(place);
    await tester.tap(place);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Estimated total: PHP 1,900.25'),
      findsOneWidget,
    );
    await tester.tap(find.text('Confirm order'));
    await tester.pump();
    expect(service.submittedRequest!.toJson()['items'], [
      {'feed_id': 7, 'quantity': 1.0},
      {'raw_material_id': 7, 'selling_option_id': 13, 'quantity': 1.0},
    ]);
    service.saved.complete(
      const OrderSummary(
        id: 79,
        orderNumber: 'ORD-0079',
        customerName: 'Customer',
        orderStatus: 'pending',
        paymentStatus: 'pending',
        totalAmount: 1900.25,
        items: [],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Order placed'), findsOneWidget);
  });

  testWidgets('cashier adds distinct options for the same raw material', (
    tester,
  ) async {
    final service = _RawMaterialSales();
    await tester.pumpWidget(
      _wrapWithProviders(
        child: const CashierDashboardUI(),
        feedProvider: _loadedFeedProvider(),
        inventoryProvider: _loadedInventoryProvider(),
        orderProvider: _loadedOrderProvider(),
        dashboardProvider: _loadedDashboardProvider(),
        sales: service,
      ),
    );
    await tester.pumpAndSettle();
    final picker = find.text('Add Raw Material');
    for (final name in ['Cracked Corn', 'Whole Corn']) {
      await tester.ensureVisible(picker);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }
    expect(find.text('Cracked Corn'), findsOneWidget);
    expect(find.text('Whole Corn'), findsOneWidget);
    expect(find.text('Processing Included: PHP 1.50 per kg'), findsOneWidget);
    final payment = find.widgetWithText(TextField, 'Payment amount');
    await tester.ensureVisible(payment);
    await tester.enterText(payment, '50');
    await tester.pump();
    expect(find.text('PHP 40.50'), findsOneWidget);
    expect(find.text('PHP 9.50'), findsOneWidget);
    final complete = find.text('Complete sale');
    await tester.ensureVisible(complete);
    await tester.tap(complete);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Record sale'));
    await tester.pump();
    expect(
      service.submittedRequest?.items.map((line) => line.sellingOptionId),
      [13, 14],
    );
    expect(service.submittedRequest?.items.map((line) => line.unitPrice), [
      20.25,
      20.25,
    ]);
    service.saved.complete(15);
    await tester.pumpAndSettle();
    expect(find.text('SALE-15'), findsOneWidget);
  });

  testWidgets('checkout waits for persistence and displays the saved price', (
    tester,
  ) async {
    final service = _CustomerOrders();
    await tester.pumpWidget(
      _wrapWithProviders(
        child: const CustomerDashboardUI(),
        feedProvider: _RepricedFeeds(),
        inventoryProvider: _loadedInventoryProvider(),
        orderProvider: OrderProvider(orderService: service),
        dashboardProvider: _loadedDashboardProvider(),
      ),
    );
    await tester.pumpAndSettle();
    final product = find.text('Hog Starter');
    await tester.ensureVisible(product);
    await tester.tap(product);
    await tester.pumpAndSettle();
    final add = find.text('Add to Cart');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    final place = find.text('Place Order');
    await tester.ensureVisible(place);
    await tester.tap(place);
    await tester.tap(place);
    await tester.pumpAndSettle();
    expect(service.submissions, 0);
    expect(find.text('Review Order'), findsOneWidget);
    expect(
      find.textContaining('Estimated total: PHP 1,900.00'),
      findsOneWidget,
    );
    await tester.tap(find.text('Confirm order'));
    await tester.pump();
    expect(service.submissions, 1);
    expect(find.text('Order placed'), findsNothing);

    service.saved.complete(
      const OrderSummary(
        id: 79,
        orderNumber: 'ORD-0079',
        customerName: 'Customer',
        orderStatus: 'pending',
        paymentStatus: 'pending',
        totalAmount: 1500,
        items: [],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Order placed'), findsOneWidget);
    expect(find.text('ORD-0079\nPHP 1500.00\nStatus: pending'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('ORD-0079'), findsOneWidget);
  });

  testWidgets('service request waits for its saved ID before confirmation', (
    tester,
  ) async {
    final service = _CustomerRequests();
    await tester.pumpWidget(
      _wrapWithProviders(
        child: const CustomerDashboardUI(),
        feedProvider: _loadedFeedProvider(),
        inventoryProvider: _loadedInventoryProvider(),
        orderProvider: _loadedOrderProvider(),
        dashboardProvider: _loadedDashboardProvider(),
        serviceRequests: service,
      ),
    );
    await tester.tap(find.text('Request'));
    await tester.pumpAndSettle();
    final submitButton = find.text('Submit request');
    await tester.ensureVisible(submitButton);
    await tester.tap(submitButton);
    await tester.pump();
    expect(find.text('Input required'), findsOneWidget);
    expect(service.submissions, 0);
    await tester.enterText(
      find.widgetWithText(TextField, 'Estimated quantity'),
      '4',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Desired formulation'),
      'Starter feed with 20% corn',
    );
    final submit = find.text('Submit request');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(service.submissions, 0);
    await tester.tap(find.text('Confirm request'));
    await tester.pump();
    expect(service.submissions, 1);
    expect(service.payload?['instructions'], 'Starter feed with 20% corn');
    expect(find.text('Service request submitted'), findsNothing);

    service.saved.complete(
      CustomerServiceRequest(
        id: 69,
        requestNumber: 'REQ-0069',
        serviceLabel: 'Custom feed formulation',
        quantity: '4.00',
        unit: 'kg',
        status: 'pending',
        createdAt: DateTime(2026, 11, 25),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('REQ-0069\nStatus: pending'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.textContaining('REQ-0069'), findsOneWidget);
  });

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
                'assets/images/pigsack1.png',
      ),
      findsWidgets,
    );
  });

  testWidgets('catalog groups products and blocks ordering zero stock', (
    tester,
  ) async {
    final feeds = _loadedFeedProvider();
    feeds.feeds = [
      ...feeds.feeds,
      const FeedProduct(
        id: 8,
        name: 'Chick Grower',
        category: 'Chicken',
        unit: 'sack',
        price: 450,
        stockQuantity: 0,
      ),
      const FeedProduct(
        id: 9,
        name: 'Goat Grower',
        category: 'Cows & Goats',
        unit: 'kg',
        price: 30,
        stockQuantity: 20,
      ),
    ];
    await tester.pumpWidget(
      _wrapWithProviders(
        child: const CustomerDashboardUI(),
        feedProvider: feeds,
        inventoryProvider: _loadedInventoryProvider(),
        orderProvider: _loadedOrderProvider(),
        dashboardProvider: _loadedDashboardProvider(),
      ),
    );
    await tester.tap(find.text('Products'));
    await tester.pumpAndSettle();
    Finder heading(String title) => find.descendant(
      of: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.header == true,
      ),
      matching: find.text(title),
    );
    expect(heading('Pig'), findsOneWidget);
    final catalog = find.descendant(
      of: find.byType(CustomScrollView),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      heading('Chicken'),
      160,
      scrollable: catalog,
    );
    expect(heading('Chicken'), findsOneWidget);
    await tester.scrollUntilVisible(
      heading('Cow and Goat'),
      160,
      scrollable: catalog,
    );
    expect(heading('Cow and Goat'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('20 kg in stock'),
      160,
      scrollable: catalog,
    );
    expect(find.textContaining('20 kg in stock'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Chick Grower'),
      -160,
      scrollable: catalog,
    );
    expect(find.text('No Stock'), findsOneWidget);
    final soldOutCard = find.ancestor(
      of: find.text('Chick Grower'),
      matching: find.byType(Card),
    );
    final viewProduct = find.descendant(
      of: soldOutCard,
      matching: find.widgetWithText(TextButton, 'View Product'),
    );
    await tester.ensureVisible(viewProduct);
    await tester.pumpAndSettle();
    await tester.tap(viewProduct);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ElevatedButton>(
            find.widgetWithText(ElevatedButton, 'Add to Cart'),
          )
          .onPressed,
      isNull,
    );
    expect(tester.takeException(), isNull);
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
    await tester.tap(find.text('#42'));
    await tester.pumpAndSettle();
    expect(find.text('Order Details'), findsOneWidget);
    expect(find.text('Hog Starter'), findsOneWidget);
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

    expect(find.text('Choose Feed Item'), findsOneWidget);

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

  testWidgets('cashier Today uses server dates and deduplicates receipt rows', (
    tester,
  ) async {
    final reports = _TodayDashboardService();
    await tester.pumpWidget(
      _wrapWithProviders(
        child: const CashierDashboardUI(),
        feedProvider: _loadedFeedProvider(),
        inventoryProvider: _loadedInventoryProvider(),
        orderProvider: _loadedOrderProvider(),
        dashboardProvider: _loadedDashboardProvider(service: reports),
        sales: _DatedSales(),
      ),
    );
    await tester.tap(find.byIcon(Icons.home_outlined));
    await tester.pumpAndSettle();
    final report = find.text('Daily Sales Report');
    await tester.ensureVisible(report);
    await tester.tap(report);
    await tester.pumpAndSettle();
    expect(reports.requested, [1]);
    expect(find.text('Daily Sales - 2026-11-25'), findsOneWidget);
    expect(find.text('SALE-25'), findsOneWidget);
    expect(find.text('SALE-24'), findsNothing);
    expect(find.text('Sales by feed product'), findsOneWidget);
  });

  testWidgets(
    'cashier disables missing prices and calculates fractional cash change',
    (tester) async {
      final feeds = _LoadedFeeds()
        ..status = LoadStatus.success
        ..feeds = const [
          FeedProduct(
            id: 1,
            name: 'Unpriced feed',
            unit: 'kg',
            stockQuantity: 2,
          ),
          FeedProduct(
            id: 2,
            name: 'Feed by weight',
            price: 19.99,
            unit: 'kg',
            stockQuantity: 3,
          ),
        ];
      await tester.pumpWidget(
        _wrapWithProviders(
          child: const CashierDashboardUI(),
          feedProvider: feeds,
          inventoryProvider: _loadedInventoryProvider(),
          orderProvider: _loadedOrderProvider(),
          dashboardProvider: _loadedDashboardProvider(),
        ),
      );
      await tester.tap(find.widgetWithText(OutlinedButton, 'Add item'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Price unavailable'), findsOneWidget);
      await tester.tap(find.text('Unpriced feed'));
      await tester.pumpAndSettle();
      expect(find.text('Choose Feed Item'), findsOneWidget);
      await tester.tap(find.text('Feed by weight'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit quantity'));
      await tester.pumpAndSettle();
      final quantity = find.widgetWithText(TextFormField, 'Sale quantity');
      await tester.enterText(quantity, '3.01');
      await tester.tap(find.text('Apply quantity'));
      await tester.pumpAndSettle();
      expect(
        find.text('The quantity exceeds the available stock.'),
        findsOneWidget,
      );
      await tester.enterText(quantity, '1.75');
      await tester.tap(find.text('Apply quantity'));
      await tester.pumpAndSettle();
      expect(find.text('1.75 kg'), findsOneWidget);
      final payment = find.widgetWithText(TextField, 'Payment amount');
      await tester.enterText(payment, '34.97');
      await tester.pump();
      expect(
        find.text('Cash received must cover the sale total.'),
        findsOneWidget,
      );
      await tester.enterText(payment, '40.01');
      await tester.pump();
      for (final label in ['Line Total', 'Total Amount Due']) {
        final amountRow = find.ancestor(
          of: find.text(label),
          matching: find.byType(Wrap),
        );
        expect(
          find.descendant(of: amountRow, matching: find.text('PHP 34.98')),
          findsOneWidget,
        );
      }
      expect(find.text('PHP 5.03'), findsOneWidget);
    },
  );

  testWidgets('cashier opens a receipt only after the sale is saved', (
    tester,
  ) async {
    final sales = _SavedSale();
    await tester.pumpWidget(
      _wrapWithProviders(
        child: const CashierDashboardUI(),
        feedProvider: _loadedFeedProvider(unit: 'kg'),
        inventoryProvider: _loadedInventoryProvider(),
        orderProvider: _loadedOrderProvider(),
        dashboardProvider: _loadedDashboardProvider(),
        sales: sales,
      ),
    );
    await tester.tap(find.widgetWithText(OutlinedButton, 'Add item'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hog Starter').last);
    await tester.pumpAndSettle();
    expect(find.text('1 kg'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Payment amount'),
      '1999.999',
    );
    await tester.pump();
    expect(
      find.text('Enter cash with no more than two decimal places.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<ElevatedButton>(
            find.widgetWithText(ElevatedButton, 'Complete sale'),
          )
          .onPressed,
      isNull,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Payment amount'),
      '2000',
    );
    await tester.pump();
    final complete = find.text('Complete sale');
    await tester.ensureVisible(complete);
    await tester.tap(complete);
    await tester.pumpAndSettle();
    expect(sales.submissions, 0);
    await tester.tap(find.text('Record sale'));
    await tester.pump();
    expect(sales.submissions, 1);
    expect(sales.receiptReads, isEmpty);
    expect(find.text('SALE-15'), findsNothing);

    sales.saved.complete(15);
    await tester.pumpAndSettle();
    expect(sales.receiptReads, [15]);
    expect(find.text('SALE-15'), findsOneWidget);
    expect(find.text('Change: PHP 120.00'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
  });

  testWidgets('cashier timeout does not resend until explicitly checked', (
    tester,
  ) async {
    final sales = _UnconfirmedSale();
    await tester.pumpWidget(
      _wrapWithProviders(
        child: const CashierDashboardUI(),
        feedProvider: _loadedFeedProvider(),
        inventoryProvider: _loadedInventoryProvider(),
        orderProvider: _loadedOrderProvider(),
        dashboardProvider: _loadedDashboardProvider(),
        sales: sales,
      ),
    );
    await tester.tap(find.widgetWithText(OutlinedButton, 'Add item'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hog Starter').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Payment amount'),
      '2000',
    );
    await tester.pump();
    final complete = find.text('Complete sale');
    await tester.ensureVisible(complete);
    await tester.tap(complete);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Record sale'));
    await tester.pumpAndSettle();
    expect(find.text('Sale Not Yet Confirmed'), findsOneWidget);
    expect(sales.requests, hasLength(1));
    expect(sales.receiptReads, isEmpty);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final retry = find.text('Retry same sale');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check sale'));
    await tester.pumpAndSettle();
    expect(sales.requests, hasLength(2));
    expect(sales.requests.last.toJson(), sales.requests.first.toJson());
    expect(sales.receiptReads, [15]);
    expect(find.text('Sale Saved'), findsOneWidget);
  });

  testWidgets(
    'the Production tab refreshes lifecycle records and preserves legacy navigation',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final fixture = LifecycleFixture(MemoryOfflineStorage());
      await fixture.cacheRecipe();
      final production = MobileProductionProvider(lifecycle: fixture.service);
      addTearDown(production.dispose);
      await production.select(productionStaff);
      await tester.pumpWidget(
        ChangeNotifierProvider<MobileProductionProvider>.value(
          value: production,
          child: _wrapWithProviders(
            child: const ProductionDashboardScreen(),
            feedProvider: _loadedFeedProvider(),
            inventoryProvider: _loadedInventoryProvider(),
            orderProvider: _loadedOrderProvider(),
            dashboardProvider: _loadedDashboardProvider(),
            batches: _SavedBatches(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Production Lifecycle'), findsOneWidget);
      expect(find.text('No local production batches yet.'), findsOneWidget);
      final create = find.widgetWithText(
        OutlinedButton,
        'Create Production Batch',
      );
      await tester.ensureVisible(create);
      await tester.tap(create);
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(AppBar, 'Create Production Batch'),
        findsOneWidget,
      );
      final record = find.widgetWithText(
        FilledButton,
        'Create Production Batch',
      );
      await tester.ensureVisible(record);
      expect(tester.widget<FilledButton>(record).onPressed, isNull);
      expect(production.totalCount, 0);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.home_outlined));
      await tester.pumpAndSettle();
      await fixture.service.createProduction(fixture.request());
      final productionTab = find.descendant(
        of: find.byType(BottomNavigationBar),
        matching: find.text('Production'),
      );
      await tester.tap(productionTab);
      await tester.pumpAndSettle();
      expect(find.text('Starter Feed'), findsOneWidget);
      expect(find.text('500.000 kg'), findsOneWidget);
      for (final label in ['Feed Category', 'Chicken', 'Pig', 'Cow & Goats']) {
        expect(find.text(label), findsOneWidget);
      }
      final pig = find.text('Pig');
      await tester.ensureVisible(pig);
      await tester.tap(pig);
      await tester.pumpAndSettle();
      expect(find.text('Pig Feeds'), findsOneWidget);
      expect(find.text('Hog Starter'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Batch History'), findsOneWidget);
      expect(find.textContaining('BATCH-3'), findsOneWidget);
      final history = find.text('View More...');
      await tester.ensureVisible(history);
      await tester.tap(history);
      await tester.pumpAndSettle();
      expect(find.text('Production Batch History'), findsOneWidget);
      expect(find.text('75.00 kg'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Production Home offers a working offline data refresh', (
    tester,
  ) async {
    final reads = OfflineReads(OfflineStore(MemoryOfflineStorage()))
      ..select(productionStaff);
    ApiClient.offlineReads = reads;
    final client = ApiClient(storageService: FixtureProductionSession());
    final server = FixtureProductionApi();
    client.dio
      ..httpClientAdapter = server
      ..transformer = SyncTransformer();
    final offline = ProductionOfflineProvider(
      prefetch: ProductionPrefetchService(apiClient: client, reads: reads),
      authorize: (_) async => token,
    );
    addTearDown(() {
      offline.dispose();
      client.dio.close();
      ApiClient.offlineReads = null;
    });
    await tester.runAsync(() => offline.select(productionStaff));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: offline,
        child: _wrapWithProviders(
          child: const ProductionDashboardScreen(),
          feedProvider: _loadedFeedProvider(),
          inventoryProvider: _loadedInventoryProvider(),
          orderProvider: _loadedOrderProvider(),
          dashboardProvider: _HomeSummary(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.home_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Production Offline Data'), findsOneWidget);
    expect(find.text('Not downloaded'), findsOneWidget);
    final refresh = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Refresh production data'),
    );
    await tester.runAsync(() async {
      final complete = Completer<void>();
      offline.addListener(() {
        if (!complete.isCompleted &&
            (offline.state?.lastSuccessfulDownload != null ||
                offline.state?.failure != null)) {
          complete.complete();
        }
      });
      refresh.onPressed!();
      await complete.future;
    });
    await tester.pumpAndSettle();
    expect(server.requested, isNotEmpty, reason: offline.state?.failure);
    expect(find.text('Ready for offline production'), findsOneWidget);
    expect(tester.takeException(), isNull);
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

    expect(find.text('1,250 kg'), findsOneWidget);
    expect(find.text('Daily Production (2026-11-25)'), findsOneWidget);
    expect(find.text('25.25 kg'), findsOneWidget);
    expect(find.text('Orders awaiting approval'), findsOneWidget);
    for (final (label, accent, opacity) in [
      ('Production', AppTheme.seaGreen, .12),
      ('Deliveries', AppTheme.darkTeal, .10),
    ]) {
      final card = tester.widget<Material>(
        find.byKey(ValueKey('production-home-$label')),
      );
      expect(
        card.color,
        Color.alphaBlend(accent.withValues(alpha: opacity), AppTheme.white),
      );
    }
    expect(
      tester
          .widget<Container>(find.byKey(const ValueKey('production-content')))
          .color,
      AppTheme.platinum,
    );
    expect(find.text('Corn'), findsOneWidget);
    expect(find.textContaining('LOW STOCK'), findsOneWidget);
    expect(find.text('Yellow Corn Kernel'), findsNothing);

    await tester.tap(find.byIcon(Icons.receipt_long_outlined));
    await tester.pump();

    expect(find.text('#42'), findsOneWidget);
    expect(find.textContaining('Dela Cruz Farm'), findsOneWidget);
    expect(find.text('Approve order'), findsNothing);
    expect(find.text('Confirm delivery'), findsNothing);
    expect(find.text('View Details'), findsNothing);
    final orderCard = find.ancestor(
      of: find.text('#42'),
      matching: find.byType(FeedTrackRecordCard),
    );
    final padding = find.descendant(
      of: orderCard,
      matching: find.byType(Padding),
    );
    expect(
      tester.widgetList<Padding>(padding).map((widget) => widget.padding),
      contains(const EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
    );
    final approval = find.descendant(
      of: orderCard,
      matching: find.text('Approval · Pending'),
    );
    expect(tester.widget<Text>(approval).style?.color, const Color(0xFF854600));
    await tester.tap(find.textContaining('Dela Cruz Farm'));
    await tester.pumpAndSettle();
    expect(find.text('Order Details'), findsOneWidget);
    expect(find.text('Approve order'), findsOneWidget);
    expect(find.textContaining('Hog Starter'), findsWidgets);
  });

  for (final width in [360.0, 390.0, 415.0, 430.0]) {
    testWidgets('production Home uses the full width at ${width.toInt()} px', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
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
      await tester.pumpAndSettle();
      final header = find.byKey(const ValueKey('production-header'));
      final content = find.byKey(const ValueKey('production-content'));
      final production = find.byKey(
        const ValueKey('production-home-Production'),
      );
      final deliveries = find.byKey(
        const ValueKey('production-home-Deliveries'),
      );
      final shortcut = find.widgetWithText(FilledButton, 'Production');
      final deliveryShortcut = find.widgetWithText(FilledButton, 'Deliveries');
      expect(tester.getSize(header).width, width);
      expect(tester.getSize(content).width, width);
      expect(tester.getSize(find.byType(BottomNavigationBar)).width, width);
      expect(tester.getTopLeft(production).dx, 16);
      expect(
        tester.getTopLeft(production).dy,
        tester.getTopLeft(deliveries).dy,
      );
      expect(
        tester.getSize(production).height,
        tester.getSize(deliveries).height,
      );
      expect(
        tester.getTopLeft(shortcut).dy,
        greaterThan(tester.getBottomLeft(production).dy),
      );
      expect(
        tester.getTopLeft(shortcut).dy,
        tester.getTopLeft(deliveryShortcut).dy,
      );
      expect(tester.getSize(shortcut).height, greaterThanOrEqualTo(52));
      expect(find.byIcon(Icons.science_outlined), findsWidgets);
      expect(find.text('Sync Now'), findsNothing);
      expect(find.text('Operations Summary'), findsNothing);
      expect(find.byTooltip('Synchronize'), findsOneWidget);
      await tester.tap(deliveryShortcut);
      await tester.pumpAndSettle();
      expect(find.text('No applicable deliveries.'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.home_outlined));
      await tester.pumpAndSettle();
      await tester.tap(shortcut);
      await tester.pumpAndSettle();
      expect(find.text('Feed Category'), findsOneWidget);
    });
  }

  testWidgets('production Home retains the cached-data warning while offline', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final manager = OfflineSync(
      reads: OfflineReads(OfflineStore(BrowserOfflineStorage())),
      reachable: () async => true,
      authorize: (_) async => 'test-session',
      send: (_) async => const SyncReceipt(42),
    );
    addTearDown(manager.dispose);
    await manager.select(_productionUser);
    final dashboard = _HomeSummary()..productionStatus = LoadStatus.error;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: manager,
        child: _wrapWithProviders(
          child: const ProductionDashboardScreen(),
          feedProvider: _loadedFeedProvider(),
          inventoryProvider: _loadedInventoryProvider(),
          orderProvider: _loadedOrderProvider(),
          dashboardProvider: dashboard,
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.home_outlined));
    await tester.pumpAndSettle();
    expect(find.text('0 kg'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('production-home-Deliveries')),
        matching: find.text('0'),
      ),
      findsOneWidget,
    );

    manager.reads.lastCachedRead = DateTime(2026, 11, 26, 9, 30);
    await manager.networkChanged(false);
    await tester.pump();
    await tester.pump();
    final offline = find.text('You are offline. Some data may be outdated.');
    expect(offline, findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
    expect(find.textContaining('Last viewed snapshot'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(offline, findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(offline, findsNothing);
    expect(find.textContaining('Last viewed snapshot'), findsOneWidget);
    await manager.networkChanged(false);
    await tester.pump();
    expect(offline, findsNothing);

    await manager.networkChanged(true);
    await tester.pump();
    await tester.pump();
    final connected = find.text('Connected to FeedTrack');
    expect(connected, findsOneWidget);
    expect(find.textContaining('Last viewed snapshot'), findsNothing);
    expect(find.text('Online'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    expect(connected, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('production Home lets staff retry a missing deliveries metric', (
    tester,
  ) async {
    final dashboard = _HomeSummary()
      ..productionStatus = LoadStatus.success
      ..productionSummary = const DashboardSummary(
        feedProduced: 20,
        productionBatches: 1,
        pendingOrders: 0,
        completedOrders: 0,
        transactions: 0,
        totalRevenue: 0,
      );
    await tester.pumpWidget(
      _wrapWithProviders(
        child: const ProductionDashboardScreen(),
        feedProvider: _loadedFeedProvider(),
        inventoryProvider: _loadedInventoryProvider(),
        orderProvider: _loadedOrderProvider(),
        dashboardProvider: dashboard,
      ),
    );
    await tester.tap(find.byIcon(Icons.home_outlined));
    await tester.pumpAndSettle();
    expect(find.text('20 kg'), findsOneWidget);
    expect(find.text('Unavailable'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('production-home-Deliveries')),
        matching: find.text('0'),
      ),
      findsOneWidget,
    );
    expect(find.text('Unavailable'), findsNothing);
  });

  testWidgets('production Home focuses the exact inventory variant', (
    tester,
  ) async {
    final inventory = _loadedInventoryProvider()
      ..items = const [
        InventoryItem(
          id: 1,
          itemType: 'feed_product',
          name: 'Hog Starter',
          density: 'High Density',
          stockQuantity: 100,
          reorderLevel: 0,
          unit: 'kg',
        ),
        InventoryItem(
          id: 2,
          itemType: 'feed_product',
          name: 'Hog Starter',
          density: 'Low Density',
          stockQuantity: 80,
          reorderLevel: 0,
          unit: 'kg',
        ),
      ];
    await tester.pumpWidget(
      _wrapWithProviders(
        child: const ProductionDashboardScreen(),
        feedProvider: _loadedFeedProvider(),
        inventoryProvider: inventory,
        orderProvider: _loadedOrderProvider(),
        dashboardProvider: _loadedDashboardProvider(),
      ),
    );
    await tester.tap(find.byIcon(Icons.home_outlined));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('100.00 kg'));
    await tester.tap(find.text('100.00 kg'));
    await tester.pumpAndSettle();
    expect(find.textContaining('High Density'), findsOneWidget);
    expect(find.textContaining('Low Density'), findsNothing);
    await tester.tap(find.byTooltip('Clear inventory search'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Low Density'), findsOneWidget);
  });

  testWidgets('production Home Sync Now reports actual queue outcomes', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = OfflineStore(BrowserOfflineStorage());
    final scope = OfflineReads.scopeFor(_productionUser);
    var attempts = 0;
    var nextId = 0;
    var failureStatus = 0;
    var now = DateTime.utc(2026, 11, 26);
    final reply = Completer<void>();
    final manager = OfflineSync(
      reads: OfflineReads(store),
      reachable: () async => true,
      authorize: (_) async => 'test-session',
      now: () => now,
      send: (_) async {
        attempts++;
        await reply.future;
        if (failureStatus != 0) {
          throw ApiException(
            'Rejected by FeedTrack',
            statusCode: failureStatus,
          );
        }
        return const SyncReceipt(42);
      },
    );
    addTearDown(manager.dispose);
    Future<void> queueBatch() async {
      final id = 'draft-${++nextId}';
      final operation = OfflineOperation(
        id: id,
        kind: OfflineKind.batch,
        payload: {'submission_token': id, 'target_quantity': 2},
        createdAt: DateTime(2026, 11, 26),
      );
      await store.saveOperation(scope, id, operation.toJson());
    }

    await queueBatch();
    await manager.select(_productionUser);
    final dashboard = _HomeSummary();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: manager,
        child: _wrapWithProviders(
          child: const ProductionDashboardScreen(),
          feedProvider: _loadedFeedProvider(),
          inventoryProvider: _loadedInventoryProvider(),
          orderProvider: _loadedOrderProvider(),
          dashboardProvider: dashboard,
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.home_outlined));
    await tester.pumpAndSettle();
    final sync = find.byTooltip('Synchronize');
    await tester.tap(sync);
    await tester.tap(sync);
    await tester.pump();
    expect(find.byTooltip('Synchronizing'), findsOneWidget);
    expect(attempts, 1);
    reply.complete();
    await tester.pumpAndSettle();
    expect(find.text('Sync completed'), findsOneWidget);
    expect(dashboard.refreshes, greaterThan(1));

    await tester.pump(const Duration(seconds: 5));
    await tester.tap(sync);
    await tester.pumpAndSettle();
    expect(find.text('No pending operations'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    failureStatus = 500;
    await queueBatch();
    await tester.tap(sync);
    await tester.pumpAndSettle();
    expect(find.textContaining('Sync pending'), findsOneWidget);
    expect(manager.operations.where((op) => op.isQueued), hasLength(1));
    expect(find.text('Sync completed'), findsNothing);

    await tester.pump(const Duration(seconds: 5));
    now = now.add(const Duration(minutes: 1));
    failureStatus = 409;
    await queueBatch();
    await tester.tap(sync);
    await tester.pumpAndSettle();
    expect(find.textContaining('Requires review.'), findsOneWidget);
    expect(attempts, 4);
    await tester.tap(find.widgetWithText(SnackBarAction, 'Sync Center'));
    await tester.pumpAndSettle();
    expect(find.text('Check and sync'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('production Home applies the post-sync summary last', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = OfflineStore(BrowserOfflineStorage());
    final draft = OfflineOperation(
      id: 'pending-batch',
      kind: OfflineKind.batch,
      payload: const {'submission_token': 'pending-batch'},
      createdAt: DateTime(2026, 11, 26),
    );
    await store.saveOperation(
      OfflineReads.scopeFor(_productionUser),
      draft.id,
      draft.toJson(),
    );
    final receipt = Completer<SyncReceipt>();
    final manager = OfflineSync(
      reads: OfflineReads(store),
      reachable: () async => true,
      authorize: (_) async => 'test-session',
      send: (_) => receipt.future,
    );
    addTearDown(manager.dispose);
    await manager.select(_productionUser);
    await manager.networkChanged(false);
    final dashboard = _DeferredHomeSummary()
      ..productionStatus = LoadStatus.success;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: manager,
        child: _wrapWithProviders(
          child: const ProductionDashboardScreen(),
          feedProvider: _loadedFeedProvider(),
          inventoryProvider: _loadedInventoryProvider(),
          orderProvider: _loadedOrderProvider(),
          dashboardProvider: dashboard,
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.home_outlined));
    await tester.pump();
    final reconnect = manager.networkChanged(true);
    await tester.pump();
    await tester.pump();
    expect(dashboard.requests, hasLength(1));
    receipt.complete(const SyncReceipt(31));
    await reconnect;
    await tester.pump();
    await tester.pump();
    expect(dashboard.requests, hasLength(1));

    DashboardSummary result(double kg) => DashboardSummary(
      feedProduced: kg,
      completedDeliveries: 1,
      productionBatches: 1,
      pendingOrders: 0,
      completedOrders: 0,
      transactions: 0,
      totalRevenue: 0,
    );
    dashboard.requests.first.complete(result(3));
    await tester.pump();
    expect(dashboard.requests, hasLength(2));
    dashboard.requests.last.complete(result(5));
    await tester.pump();
    expect(find.text('5 kg'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'production batch and reports display persisted data at phone width',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        _wrapWithProviders(
          child: const ProductionDashboardScreen(),
          feedProvider: _loadedFeedProvider(),
          inventoryProvider: _loadedInventoryProvider(),
          orderProvider: _loadedOrderProvider(),
          dashboardProvider: _loadedDashboardProvider(),
          batches: _SavedBatches(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('BATCH-3'), findsOneWidget);
      expect(find.text('75.00 kg'), findsNothing);
      await tester.ensureVisible(find.text('View More...'));
      await tester.tap(find.text('View More...'));
      await tester.pumpAndSettle();
      expect(find.text('Production Batch History'), findsOneWidget);
      expect(find.text('75.00 kg'), findsOneWidget);
      final batchCard = find.textContaining('BATCH-3');
      await tester.ensureVisible(batchCard);
      await tester.tap(batchCard);
      await tester.pumpAndSettle();
      expect(find.textContaining('1 × 50 kg sacks + 25.00 kg'), findsOneWidget);
      expect(find.text('Corn · 75.00 kg'), findsOneWidget);
      expect(find.text('Recorded by: Test Producer'), findsOneWidget);
      expect(find.text('Corn · 100.00 → 25.00 kg'), findsOneWidget);
      expect(find.text('Delete'), findsNothing);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reports'));
      await tester.pumpAndSettle();
      expect(find.text('1250 kg'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(find.text('Production by Category'), findsOneWidget);
      expect(find.text('Daily Raw Material Usage'), findsOneWidget);
      expect(find.text('Yellow Corn'), findsOneWidget);
      expect(find.text('10.25 kg'), findsOneWidget);
      expect(find.text('Inventory Snapshot'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'production previews four batches and loads the rest in history',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        _wrapWithProviders(
          child: const ProductionDashboardScreen(),
          feedProvider: _loadedFeedProvider(),
          inventoryProvider: _loadedInventoryProvider(),
          orderProvider: _loadedOrderProvider(),
          dashboardProvider: _loadedDashboardProvider(),
          batches: _PagedBatches(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('BATCH-8'), findsOneWidget);
      expect(find.text('BATCH-5'), findsOneWidget);
      expect(find.text('BATCH-4'), findsNothing);
      await tester.ensureVisible(find.text('View More...'));
      await tester.tap(find.text('View More...'));
      await tester.pumpAndSettle();
      expect(find.text('BATCH-4'), findsOneWidget);
      await tester.ensureVisible(find.text('Load more batches'));
      await tester.tap(find.text('Load more batches'));
      await tester.pumpAndSettle();
      expect(find.text('BATCH-3'), findsOneWidget);
      expect(find.text('BATCH-4'), findsOneWidget);
    },
  );

  for (final statusCode in [403, 409, 422]) {
    testWidgets(
      'production requires confirmation and handles approval HTTP $statusCode',
      (tester) async {
        final service = _RejectedApproval(statusCode);
        await tester.pumpWidget(
          _wrapWithProviders(
            child: const ProductionDashboardScreen(),
            feedProvider: _loadedFeedProvider(),
            inventoryProvider: _loadedInventoryProvider(),
            orderProvider: OrderProvider(orderService: service)
              ..status = LoadStatus.success
              ..orders = _LoadedOrders.orders,
            dashboardProvider: _loadedDashboardProvider(),
          ),
        );
        await tester.tap(find.text('Orders'));
        await tester.pumpAndSettle();
        expect(find.text('Approve order'), findsNothing);
        await tester.tap(find.text('#42'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Approve order'));
        await tester.pumpAndSettle();
        expect(find.text('Approve #42 for payment.'), findsOneWidget);
        expect(service.submissions, 0);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(service.submissions, 0);
        await tester.tap(find.text('Approve order'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.widgetWithText(FilledButton, 'Approve order'),
          ),
        );
        await tester.pumpAndSettle();
        expect(service.submissions, 1);
        expect(find.text('Unable to Update Order'), findsOneWidget);
        expect(
          find.textContaining('Approval temporarily unavailable.'),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets('production can pull to refresh an empty orders queue', (
    tester,
  ) async {
    final service = _CountingOrders();
    await tester.pumpWidget(
      _wrapWithProviders(
        child: const ProductionDashboardScreen(),
        feedProvider: _loadedFeedProvider(),
        inventoryProvider: _loadedInventoryProvider(),
        orderProvider: OrderProvider(orderService: service)
          ..status = LoadStatus.empty,
        dashboardProvider: _loadedDashboardProvider(),
      ),
    );
    await tester.tap(find.text('Orders'));
    await tester.pumpAndSettle();
    expect(find.text('No orders in the queue.'), findsOneWidget);
    expect(find.byTooltip('Refresh orders'), findsNothing);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 340));
    await tester.pumpAndSettle();
    expect(service.reads, 1);
    expect(find.text('No orders in the queue.'), findsOneWidget);
  });

  testWidgets('production approves once and reloads the saved order', (
    tester,
  ) async {
    final service = _DelayedApproval();
    final provider = OrderProvider(orderService: service)
      ..status = LoadStatus.success
      ..orders = _LoadedOrders.orders;
    await tester.pumpWidget(
      _wrapWithProviders(
        child: const ProductionDashboardScreen(),
        feedProvider: _loadedFeedProvider(),
        inventoryProvider: _loadedInventoryProvider(),
        orderProvider: provider,
        dashboardProvider: _HomeSummary(),
      ),
    );
    await tester.tap(find.text('Orders'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('#42'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Approve order'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Approve order'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(service.submissions, 1);
    expect(find.bySemanticsLabel('Updating order'), findsOneWidget);
    expect(find.text('Order Approved'), findsNothing);
    service.confirmation.complete();
    await tester.pumpAndSettle();
    expect(find.text('Order Approved'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Approval · Approved'), findsOneWidget);
    expect(find.text('Approve order'), findsNothing);
    expect(service.detailReads, 2);
    expect(service.listReads, 1);
    expect(provider.orders.single.orderStatus, 'approved');
  });

  test('production summary joins reads but refreshes after a write', () async {
    final service = _DeferredDailyService();
    final provider = DashboardProvider(dashboardService: service);
    addTearDown(provider.dispose);
    final original = provider.loadProductionSummary();
    expect(provider.loadProductionSummary(), same(original));
    final later = provider.reloadProductionSummaryAfterAction();
    await Future<void>.delayed(Duration.zero);
    expect(service.requests, hasLength(1));
    final summary = _loadedDashboardProvider().productionSummary!;
    service.requests.first.complete(summary);
    await original;
    await Future<void>.delayed(Duration.zero);
    expect(service.requests, hasLength(2));
    service.requests.last.complete(summary);
    await later;
    expect(provider.productionSummary, same(summary));
  });

  testWidgets(
    'production entry preserves its draft after a revision change and handles stock rejection',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final batches = _WritableBatches();
      final client = ApiClient();
      var revision = 'a' * 64;
      var formulationReads = 0;
      client.dio.interceptors.clear();
      client.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final Object data;
            if (options.path.endsWith('/options')) {
              data = [
                {
                  'id': 2,
                  'name': 'Hog Grower',
                  'version': 1,
                  'base_quantity': '1000.000',
                  'formula_version': 'b' * 64,
                },
                {
                  'id': 3,
                  'name': 'Hog Starter',
                  'version': 2,
                  'base_quantity': '96.000',
                  'formula_version': revision,
                },
              ];
            } else {
              formulationReads++;
              expect(options.path, '/feed-formulas/7');
              expect(options.queryParameters, {'formula_id': 3});
              data = {
                'id': 3,
                'feed_id': 7,
                'name': 'Hog Starter',
                'version': 2,
                'base_quantity': '96.000',
                'formula_version': revision,
                'items': [
                  {
                    'id': 23,
                    'raw_material_id': 19,
                    'material_name': 'Yellow Corn',
                    'quantity_kg': '96.000',
                    'current_stock': '48.500',
                    'reserved_stock': '1.000',
                    'available_stock': '47.500',
                    'reorder_level': '30.000',
                  },
                ],
              };
            }
            handler.resolve(
              Response(requestOptions: options, data: {'data': data}),
            );
          },
        ),
      );
      await tester.pumpWidget(
        _wrapWithProviders(
          scopedToPage: true,
          child: const ProductionDashboardScreen(),
          feedProvider: _loadedFeedProvider(),
          inventoryProvider: _loadedInventoryProvider(),
          orderProvider: _loadedOrderProvider(),
          dashboardProvider: _HomeSummary(),
          batches: batches,
          apiClient: client,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Entry'), findsNothing);
      expect(find.text('Chicken'), findsOneWidget);
      expect(find.text('Cow & Goats'), findsOneWidget);
      await tester.tap(find.text('Chicken'));
      await tester.pumpAndSettle();
      expect(find.text('Chicken Feeds'), findsOneWidget);
      expect(find.text('No feed products in this category.'), findsOneWidget);
      expect(find.text('Hog Starter'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pig'));
      await tester.pumpAndSettle();
      expect(find.text('Pig Feeds'), findsOneWidget);
      final feed = find.text('Hog Starter');
      await tester.ensureVisible(feed);
      await tester.tap(feed);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(BottomSheet), findsOneWidget);
      final quantity = find.widgetWithText(TextField, 'Planned batch quantity');
      expect(quantity, findsOneWidget);
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      final date = find.widgetWithText(OutlinedButton, 'Production date');
      await tester.tap(date);
      await tester.pumpAndSettle();
      final localizations = MaterialLocalizations.of(
        tester.element(find.byType(DatePickerDialog)),
      );
      await tester.tap(find.byTooltip('Switch to input'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(DatePickerDialog),
          matching: find.byType(TextField),
        ),
        localizations.formatCompactDate(yesterday),
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Save Production'), findsNothing);
      await tester.tap(find.text('Approved formulation'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hog Starter · v2 · 96.000 kg').last);
      await tester.pumpAndSettle();
      await tester.enterText(quantity, '0.0001');
      await tester.ensureVisible(find.text('Save Production'));
      await tester.tap(find.text('Save Production'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Enter a positive planned quantity with up to three decimal places.',
        ),
        findsOneWidget,
      );
      expect(batches.attempts, 0);

      batches.failure = const ApiException(
        'Insufficient stock for Yellow Corn.',
        statusCode: 422,
      );
      await tester.ensureVisible(quantity);
      await tester.enterText(quantity, '24');
      await tester.pump();
      final actual = find.widgetWithText(
        TextField,
        'Actual Yellow Corn used (kg)',
      );
      expect(tester.widget<TextField>(actual).controller?.text, '24.000');
      await tester.enterText(quantity, '48');
      await tester.pump();
      expect(tester.widget<TextField>(actual).controller?.text, '48.000');
      expect(find.text('Reference batch'), findsOneWidget);
      expect(find.text('Planned production'), findsOneWidget);
      expect(find.text('Total formulated input'), findsOneWidget);
      expect(find.text('Additional allowance'), findsOneWidget);
      expect(find.text('47.500 kg'), findsOneWidget);
      expect(find.text('-0.500 kg'), findsOneWidget);
      expect(find.text('Short 0.500 kg'), findsOneWidget);
      expect(formulationReads, 1);
      final output = find.widgetWithText(
        TextField,
        'Actual finished feed output (kg)',
      );
      await tester.ensureVisible(output);
      await tester.enterText(output, '47');
      await tester.pumpAndSettle();
      expect(find.text('0 full 50 kg sacks + 47.000 kg loose'), findsOneWidget);
      expect(find.text('97.92%'), findsOneWidget);
      await tester.ensureVisible(actual);
      await tester.enterText(actual, '48.125');
      await tester.pumpAndSettle();
      expect(find.text('97.66%'), findsOneWidget);
      final residue = find.widgetWithText(
        TextField,
        'Recoverable residue (kg)',
      );
      await tester.ensureVisible(residue);
      await tester.enterText(residue, '0.125');
      await tester.pumpAndSettle();
      final deviation = find.widgetWithText(
        TextField,
        'Ingredient deviation remarks',
      );
      await tester.ensureVisible(deviation);
      await tester.enterText(deviation, 'Recorded from the scale.');
      await tester.pumpAndSettle();
      final reason = find.text('Production loss reason');
      await tester.ensureVisible(reason);
      await tester.tap(reason);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Grinding loss').last);
      await tester.pumpAndSettle();
      final remarks = find.widgetWithText(
        TextField,
        'Loss and residue remarks',
      );
      await tester.ensureVisible(remarks);
      await tester.enterText(remarks, 'Residue held in bin 1.');
      await tester.pumpAndSettle();
      revision = 'c' * 64;
      await tester.ensureVisible(find.text('Save Production'));
      await tester.tap(find.text('Save Production'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('Save batch'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(batches.attempts, 0);
      expect(
        find.textContaining('The selected formulation has changed'),
        findsOneWidget,
      );
      expect(tester.widget<TextField>(quantity).controller?.text, '48');
      expect(tester.widget<TextField>(output).controller?.text, '47');
      expect(tester.widget<TextField>(actual).controller?.text, '48.125');
      final reload = find.text('Reload current formulation');
      await tester.ensureVisible(reload);
      await tester.tap(reload);
      await tester.pumpAndSettle();
      final selector = find.text('Approved formulation');
      await tester.ensureVisible(selector);
      await tester.tap(selector);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Hog Starter · v2').last);
      await tester.pumpAndSettle();
      expect(formulationReads, 2);
      expect(tester.widget<TextField>(quantity).controller?.text, '48');
      expect(tester.widget<TextField>(actual).controller?.text, '48.125');
      await tester.ensureVisible(find.text('Save Production'));
      await tester.tap(find.text('Save Production'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('Save batch'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Insufficient stock for Yellow Corn.'), findsOneWidget);
      expect(find.text('Production Recorded Successfully'), findsNothing);
      expect(batches.attempts, 1);

      batches.failure = null;
      await tester.ensureVisible(find.text('Save Production'));
      await tester.tap(find.text('Save Production'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('Save batch'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(batches.attempts, 2);
      expect(batches.saved?.feedId, 7);
      expect(batches.saved?.batchDate, DateUtils.dateOnly(yesterday));
      expect(
        batches.saved?.toJson(),
        containsPair('target_quantity', '48.000'),
      );
      expect(
        batches.saved?.toJson(),
        containsPair('actual_output_kg', '47.000'),
      );
      expect(batches.saved?.toJson(), containsPair('recoverable_kg', '0.125'));
      expect(
        batches.saved?.toJson(),
        containsPair('ingredients', [
          {'raw_material_id': 19, 'actual_quantity_kg': '48.125'},
        ]),
      );
      expect(
        batches.saved?.toJson(),
        containsPair('formula_version', revision),
      );
      expect(find.text('Production Recorded Successfully'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(quantity, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('production entry defers order requests until the queue opens', (
    tester,
  ) async {
    final service = _CountingOrders();
    await tester.pumpWidget(
      _wrapWithProviders(
        child: const ProductionDashboardScreen(),
        feedProvider: _loadedFeedProvider(),
        inventoryProvider: _loadedInventoryProvider(),
        orderProvider: OrderProvider(orderService: service),
        dashboardProvider: _loadedDashboardProvider(),
      ),
    );
    await tester.pumpAndSettle();
    expect(service.reads, 0);
    await tester.tap(find.byIcon(Icons.receipt_long_outlined));
    await tester.pumpAndSettle();
    expect(service.reads, 1);
  });

  testWidgets('production inventory tab filters low-stock inventory records', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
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
          category: 'Swine',
          stockQuantity: 80,
          reorderLevel: 20,
          unit: 'sack',
          status: 'ok',
        ),
        InventoryItem(
          id: 3,
          itemType: 'feed_product',
          name: 'Chick Starter',
          category: 'Poultry',
          stockQuantity: 0,
          reorderLevel: 20,
          unit: 'kg',
          status: 'out_of_stock',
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
    expect(find.text('Hog Starter'), findsNothing);
    await tester.tap(find.text('All Stock'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Low Stock').last);
    await tester.pumpAndSettle();
    expect(find.text('Corn'), findsOneWidget);
    await tester.tap(find.text('Finished Feeds'));
    await tester.pumpAndSettle();
    expect(find.text('Corn'), findsNothing);
    await tester.tap(find.text('Low Stock').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Out of Stock').last);
    await tester.pumpAndSettle();
    expect(find.text('Hog Starter'), findsNothing);
    expect(find.text('Chick Starter'), findsOneWidget);
    await tester.tap(find.text('All Categories'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Swine').last);
    await tester.pumpAndSettle();
    expect(find.text('Chick Starter'), findsNothing);
    await tester.tap(find.text('Swine').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Poultry').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chick Starter'));
    await tester.pumpAndSettle();
    expect(find.text('Current stock 0.00 kg'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'stock bell opens the alert list and filters matching inventory',
    (tester) async {
      await tester.pumpWidget(
        _wrapWithProviders(
          child: const ProductionDashboardScreen(),
          feedProvider: _loadedFeedProvider(),
          inventoryProvider: _loadedInventoryProvider(),
          orderProvider: _loadedOrderProvider(),
          dashboardProvider: _loadedDashboardProvider(),
        ),
      );
      await tester.tap(find.byTooltip('Stock Notifications'));
      await tester.pumpAndSettle();
      expect(find.text('Stock Notifications'), findsOneWidget);
      expect(find.textContaining('Reorder threshold 20.00 kg'), findsOneWidget);
      await tester.tap(find.text('Corn'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(DashboardPageTitle, 'Inventory'),
        findsOneWidget,
      );
      expect(find.widgetWithText(TextField, 'Corn'), findsOneWidget);
    },
  );

  testWidgets('cashier shows zero KPI values and a retryable summary error', (
    tester,
  ) async {
    final dashboard = _loadedDashboardProvider()
      ..cashierSummary = const DashboardSummary(
        feedProduced: 0,
        productionBatches: 0,
        pendingOrders: 0,
        completedOrders: 0,
        transactions: 0,
        totalRevenue: 0,
        todayRevenue: 0,
      );
    await tester.pumpWidget(
      _wrapWithProviders(
        child: const CashierDashboardUI(),
        feedProvider: _loadedFeedProvider(),
        inventoryProvider: _loadedInventoryProvider(),
        orderProvider: _loadedOrderProvider(),
        dashboardProvider: dashboard,
      ),
    );
    await tester.tap(find.byIcon(Icons.home_outlined));
    await tester.pumpAndSettle();
    expect(find.text('₱0.00'), findsNWidgets(2));
    expect(find.text('0'), findsNWidgets(2));
    dashboard
      ..cashierSummary = null
      ..cashierStatus = LoadStatus.error
      ..cashierError = 'Summary service unavailable.';
    await tester.tap(find.byIcon(Icons.home_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Summary service unavailable.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('₱0.00'), findsNothing);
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
    expect(find.text('₱9,125.00'), findsOneWidget);
    expect(find.text('₱1,200.00'), findsOneWidget);
    expect(find.textContaining('Dispatch Ready'), findsNothing);
  });
}

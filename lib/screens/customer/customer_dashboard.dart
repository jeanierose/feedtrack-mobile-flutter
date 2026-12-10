import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/api_exception.dart';
import '../../app/dashboard_page_chrome.dart';
import '../../app/dashboard_refresh.dart';
import '../../app/feed_assets.dart';
import '../../app/feed_product_card.dart';
import '../../app/feedtrack_ui.dart';
import '../../app/theme.dart';
import '../../models/cashier_amounts.dart';
import '../../models/customer_service_request.dart';
import '../../models/feed_product.dart';
import '../../models/load_status.dart';
import '../../models/order_summary.dart';
import '../../models/sale_catalog_material.dart';
import '../../models/submission_token.dart';
import '../../models/transaction_requests.dart';
import '../../offline/offline_gateway.dart';
import '../../offline/offline_reads.dart';
import '../../offline/offline_sync.dart';
import '../../offline/offline_widgets.dart';
import '../../providers/auth_provider.dart';
import '../../providers/feed_provider.dart';
import '../../providers/order_provider.dart';
import '../../providers/service_request_provider.dart';
import '../orders/customer_order_actions.dart';
import '../orders/order_details.dart';
import 'customer_profile_editor.dart';

class CustomerDashboardUI extends StatefulWidget {
  const CustomerDashboardUI({super.key});

  @override
  State<CustomerDashboardUI> createState() => _CustomerDashboardUIState();
}

class _CustomerDashboardUIState extends State<CustomerDashboardUI> {
  // Navigation State: 0: Home, 1: Products, 2: Request, 3: Orders, 4: Profile
  int _currentTabIndex = 0;
  String _activeView = 'home';

  // Local State Data
  Map<String, dynamic>? _selectedProduct;
  int _selectedQuantity = 100;

  final List<Map<String, dynamic>> _cartItems = [];
  bool _checkingOut = false;
  CreateOrderRequest? _orderRequest;
  bool _orderUnconfirmed = false;
  String? _serviceToken;
  String? _quantityError;
  bool _confirmingService = false;
  CustomerServiceType _serviceType = CustomerServiceType.customFeedFormulation;
  String _serviceUnit = 'kg';

  Widget? _catalogState(FeedProvider provider) {
    if (provider.status == LoadStatus.initial ||
        provider.status == LoadStatus.loading) {
      return const Padding(
        padding: EdgeInsets.all(30),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (provider.status == LoadStatus.error) {
      return _buildFeedMessage(
        provider.error ?? 'Unable to load the product catalog.',
      );
    }
    return null;
  }

  Widget _buildFeedProductsContent({required int limit}) {
    final provider = context.watch<FeedProvider>();
    final state = _catalogState(provider);
    if (state != null) return state;
    final products = {for (final feed in provider.feeds) feed.id: feed}.values
        .where((feed) => feed.isAvailable)
        .take(limit)
        .map(_productFromFeed)
        .toList();
    if (products.isEmpty) {
      return _buildFeedMessage('No available feed products at the moment.');
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = FeedProductCard.columns(
          constraints.maxWidth,
          MediaQuery.textScalerOf(context),
        );
        return Column(
          children: [
            for (var start = 0; start < products.length; start += columns)
              _productRow(products, start, columns),
          ],
        );
      },
    );
  }

  Widget _buildProductCatalog() {
    final provider = context.watch<FeedProvider>();
    final state = _catalogState(provider);
    final products = {for (final feed in provider.feeds) feed.id: feed}.values
        .map(_productFromFeed);
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final product in products) {
      final category = product['category'].toString().toLowerCase();
      final group = switch (category) {
        _ when category.contains(RegExp(r'swine|pig|hog')) => 'Pig',
        _ when category.contains(RegExp(r'poultry|chick|broiler|layer')) =>
          'Chicken',
        _ when category.contains(RegExp(r'cow|goat|cattle|ruminant')) =>
          'Cow and Goat',
        _ => 'Other Feed',
      };
      groups.putIfAbsent(group, () => []).add(product);
    }
    if (provider.rawMaterials.isNotEmpty) {
      groups['Raw Materials'] = provider.rawMaterials
          .map(_productFromMaterial)
          .toList();
    }
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(AppTheme.pageInset),
          sliver: SliverLayoutBuilder(
            builder: (context, constraints) {
              final columns = FeedProductCard.columns(
                constraints.crossAxisExtent,
                MediaQuery.textScalerOf(context),
              );
              if (state != null || groups.isEmpty) {
                return SliverToBoxAdapter(
                  child:
                      state ?? _buildFeedMessage('No products in the catalog.'),
                );
              }
              return SliverMainAxisGroup(
                slivers: [
                  for (final group in [
                    'Pig',
                    'Chicken',
                    'Cow and Goat',
                    'Other Feed',
                    'Raw Materials',
                  ])
                    if (groups[group] case final entries?) ...[
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(
                            bottom: AppTheme.cardGap,
                          ),
                          child: DashboardSectionTitle(group),
                        ),
                      ),
                      SliverList.builder(
                        itemCount: (entries.length + columns - 1) ~/ columns,
                        itemBuilder: (_, index) =>
                            _productRow(entries, index * columns, columns),
                      ),
                    ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildFeedMessage(String message) => FeedTrackEmptyState(
    message,
    retry: context.read<FeedProvider>().status == LoadStatus.error
        ? context.read<FeedProvider>().loadFeeds
        : null,
  );

  // Controllers for Request Form
  final TextEditingController _quantityController = TextEditingController();
  final TextEditingController _detailsController = TextEditingController();

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      final feedProvider = context.read<FeedProvider>();
      if (feedProvider.status == LoadStatus.initial) {
        feedProvider.loadFeeds();
      }

      final orderProvider = context.read<OrderProvider>();
      if (orderProvider.status == LoadStatus.initial) {
        orderProvider.loadOrders();
      }
      final requests = context.read<ServiceRequestProvider?>();
      if (requests?.historyStatus == LoadStatus.initial) {
        requests?.loadHistory();
      }
    });
  }

  @override
  void dispose() {
    _quantityController.dispose();
    _detailsController.dispose();
    super.dispose();
  }

  // Helper Computations
  int get _cartCount => _cartItems.length;

  int _lineTotal(Map<String, dynamic> item) =>
      CashierAmounts.lineTotal(
        CashierAmounts.parse(item['price'])!,
        item['quantity'] as int,
      ) +
      (item['labor'] as int? ?? 0);

  int get _cartTotal =>
      _cartItems.fold(0, (sum, item) => sum + _lineTotal(item));

  bool get _cartRequiresOnline =>
      _cartItems.any((item) => item['rawMaterialId'] != null);

  String _formatCurrency(double? value) =>
      value == null ? 'Ask for price' : 'PHP ${value.toStringAsFixed(2)}';

  List<OrderSummary> _ordersForDisplay() =>
      context.watch<OrderProvider>().orders;
  Map<String, dynamic> _productFromFeed(FeedProduct feed) {
    return {
      'key': 'feed:${feed.id}',
      'feedId': feed.id,
      'name': feed.name,
      'category': feed.category ?? 'Other',
      'price': feed.price,
      'alternatePrice': switch (feed.saleUnit) {
        'kg' => feed.pricePerSack,
        'sack' => feed.pricePerKg,
        _ => null,
      },
      'alternateUnit': feed.saleUnit == 'kg' ? '50 kg sack' : 'kg',
      'saleUnit': feed.saleUnit,
      'unit': feed.unit,
      'stock': feed.stockQuantity,
      'density': feed.density,
      'description': feed.description ?? feed.density ?? '',
    };
  }

  Map<String, dynamic> _productFromMaterial(SaleCatalogMaterial material) => {
    'key': 'raw:${material.id}:${material.sellingOptionId ?? ''}',
    'rawMaterialId': material.id,
    'sellingOptionId': material.sellingOptionId,
    'name': material.name,
    'rawMaterialName': material.rawMaterialName,
    'category': material.typeLabel,
    'optionName': material.optionName,
    'price': material.price / 100,
    'labor': material.labor,
    'processingCharge': material.processingCharge,
    'saleUnit': 'kg',
    'unit': 'kg',
    'stock': material.stock / 100,
  };

  Iterable<Map<String, dynamic>> _catalogProducts(FeedProvider provider) sync* {
    yield* provider.feeds.map(_productFromFeed);
    yield* provider.rawMaterials.map(_productFromMaterial);
  }

  Widget _productImage(Map<String, dynamic> product) =>
      product['rawMaterialId'] != null
      ? const Icon(Icons.grass_outlined, size: 36, color: AppTheme.darkTeal)
      : Image.asset(
          FeedAssets.sackForCategory(product['category']),
          fit: BoxFit.contain,
          excludeFromSemantics: true,
        );

  List<String> _productMetadata(Map<String, dynamic> product) => [
    product['category'] as String,
    if (product['rawMaterialName'] case final String material
        when material != product['name'])
      material,
    if (product['optionName'] case final String option
        when option != product['name'] && option != product['rawMaterialName'])
      option,
    if (product['density'] case final String density) density,
  ];

  List<String> _rawMaterialCharges(Map<String, dynamic> product) => [
    if (product['processingCharge'] case final int charge when charge > 0)
      'Processing Included: ${CashierAmounts.money(charge)} per kg',
    if (product['labor'] case final int labor when labor > 0)
      'Labor Charge: ${CashierAmounts.money(labor)}',
  ];

  String _stockStatus(Map<String, dynamic> product) {
    final stock = product['stock'] as double?;
    if (stock == null) return 'Unavailable';
    return stock > 0 ? 'In Stock' : 'No Stock';
  }

  String _stockLabel(Map<String, dynamic> product) {
    final stock = product['stock'] as double?;
    if (stock == null) return 'Stock quantity unavailable';
    final quantity = stock == stock.truncateToDouble()
        ? stock.toStringAsFixed(0)
        : stock.toString();
    final unit = product['saleUnit'] == 'sack'
        ? (stock == 1 ? 'sack' : 'sacks')
        : product['unit'];
    return [
      quantity,
      if (unit is String && unit.isNotEmpty) unit,
      'in stock',
    ].join(' ');
  }

  String _productPrice(Map<String, dynamic> product) {
    final price = product['price'] as double?;
    if (price == null) return 'Price unavailable';
    final unit = product['saleUnit'] == 'sack'
        ? '50 kg sack'
        : product['unit'] as String?;
    return unit == null
        ? feedTrackMoney(price)
        : '${feedTrackMoney(price)} per $unit';
  }

  bool _canAdd(Map<String, dynamic> product, int quantity) {
    final stock = CashierAmounts.parse(product['stock']);
    final inCart = _cartItems
        .where((item) => item['key'] == product['key'])
        .fold<int>(0, (sum, item) => sum + (item['quantity'] as int));
    return quantity > 0 &&
        stock != null &&
        (CashierAmounts.parse(product['price']) ?? 0) > 0 &&
        (product['unit'] as String?)?.trim().isNotEmpty == true &&
        !_cartItems.any(
          (item) =>
              item['key'] == product['key'] && item['unit'] != product['unit'],
        ) &&
        quantity + inCart <= stock;
  }

  // Actions
  void _openProduct(Map<String, dynamic> product) {
    setState(() {
      _selectedProduct = product;
      final stock = CashierAmounts.parse(product['stock']);
      _selectedQuantity = stock != null && stock > 0 && stock < 100
          ? stock
          : 100;
      _activeView = 'details';
    });
  }

  void _addToCart() {
    final selected = _currentProduct(context.read<FeedProvider>());
    if (selected == null ||
        _checkingOut ||
        _orderUnconfirmed ||
        !_canAdd(selected, _selectedQuantity)) {
      return;
    }

    setState(() {
      _orderRequest = null;
      final index = _cartItems.indexWhere(
        (item) => item['key'] == selected['key'],
      );

      if (index >= 0) {
        _cartItems[index] = {
          ...selected,
          'quantity':
              (_cartItems[index]['quantity'] as int) + _selectedQuantity,
        };
      } else {
        _cartItems.add({...selected, 'quantity': _selectedQuantity});
      }

      _activeView = 'cart';
    });
  }

  Map<String, dynamic>? _currentProduct(FeedProvider provider) {
    final key = _selectedProduct?['key'];
    return _catalogProducts(provider)
        .where((product) => product['key'] == key)
        .firstOrNull;
  }

  Future<void> _reviewQuantity(Map<String, dynamic> product) async {
    final form = GlobalKey<FormState>();
    var quantity = _selectedQuantity;
    final result = await showDialog<int>(
      context: context,
      builder: (dialogContext) => FeedTrackDetailDialog(
        title: const Text('Order Quantity'),
        content: Form(
          key: form,
          child: TextFormField(
            initialValue: CashierAmounts.quantity(quantity),
            decoration: InputDecoration(
              labelText: 'Quantity',
              suffixText: product['unit'] as String?,
            ),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (value) => quantity = CashierAmounts.parse(value) ?? 0,
            validator: (_) => quantity <= 0
                ? 'Enter a positive quantity with up to two decimal places.'
                : !_canAdd(product, quantity)
                ? 'Check the selling price and available stock, including your cart.'
                : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState?.validate() == true) {
                Navigator.pop(dialogContext, quantity);
              }
            },
            child: const Text('Apply quantity'),
          ),
        ],
      ),
    );
    if (mounted && result != null) setState(() => _selectedQuantity = result);
  }

  bool _refreshCart(FeedProvider catalog) {
    final products = {
      for (final product in _catalogProducts(catalog)) product['key']: product,
    };
    final refreshed = <Map<String, dynamic>>[];
    for (final item in _cartItems) {
      final product = products[item['key']];
      if (product == null ||
          (CashierAmounts.parse(product['price']) ?? 0) <= 0) {
        _showError('${item['name']} is no longer available at a listed price.');
        return false;
      }
      if (product['unit'] != item['unit']) {
        _showError(
          'The selling unit for ${product['name']} changed. Remove it and select it again.',
        );
        return false;
      }
      if ((CashierAmounts.parse(product['stock']) ?? 0) <
          (item['quantity'] as int)) {
        _showError(
          'The quantity for ${product['name']} exceeds the available stock.',
        );
        return false;
      }
      refreshed.add({...product, 'quantity': item['quantity']});
    }
    setState(() {
      _cartItems
        ..clear()
        ..addAll(refreshed);
    });
    return true;
  }

  Future<void> _checkout() async {
    if (_cartItems.isEmpty || _checkingOut) return;

    final items = [
      for (final item in _cartItems)
        OrderLineItemRequest(
          feedId: item['feedId'] as int?,
          rawMaterialId: item['rawMaterialId'] as int?,
          sellingOptionId: item['sellingOptionId'] as int?,
          quantity: (item['quantity'] as int) / 100,
        ),
    ];
    if (items.any(
      (item) => (item.feedId ?? item.rawMaterialId!) <= 0 || item.quantity <= 0,
    )) {
      _showError('Select a product and enter a positive quantity.');
      return;
    }

    setState(() => _checkingOut = true);
    final provider = context.read<OrderProvider>();
    final catalog = context.read<FeedProvider>();
    final sync = context.read<OfflineSync?>();
    try {
      final offline = sync?.isOffline == true;
      final onlineOnly = _cartRequiresOnline;
      if (offline && onlineOnly) return;
      if (!offline && !_orderUnconfirmed) {
        if (onlineOnly) {
          await OfflineReads.live(catalog.reloadFeedsAfterAction);
        } else {
          await catalog.loadFeeds();
        }
        if (!mounted) return;
        if (catalog.status == LoadStatus.error) {
          _showError(
            catalog.error ?? 'Unable to verify current prices and stock.',
          );
          return;
        }
        if (!_refreshCart(catalog)) return;
      }
      if (_cartTotal > CashierAmounts.max) {
        _showError('The estimated total exceeds the supported order amount.');
        return;
      }
      final confirmed = await feedTrackConfirm(
        context,
        title: _orderUnconfirmed ? 'Check the Original Order' : 'Review Order',
        message: [
          for (final item in _cartItems)
            '${item['name']}: ${CashierAmounts.quantity(item['quantity'] as int)} ${item['unit']} - ${CashierAmounts.money(_lineTotal(item))}',
          'Estimated total: ${CashierAmounts.money(_cartTotal)}',
          _orderUnconfirmed
              ? 'Check the same submission without creating a second order.'
              : offline
              ? 'This draft is not confirmed until Laravel accepts it.'
              : 'FeedTrack verifies the final price and stock. This does not make a payment.',
        ].join('\n\n'),
        action: _orderUnconfirmed ? 'Check order' : 'Confirm order',
      );
      if (!mounted || !confirmed) return;
      final request = _orderRequest ??= CreateOrderRequest(
        orderDate: DateTime.now(),
        items: items,
        submissionToken: newSubmissionToken(),
      );
      final local = onlineOnly
          ? null
          : await sync?.submit(OfflineKind.customerOrder, {
              ...request.toJson(),
              'offline_expectations': catalogExpectations(
                _cartItems.map(
                  (item) => (
                    id: item['feedId'] as int,
                    price: item['price'] as double?,
                    stock: item['stock'] as double?,
                    unit: item['unit'] as String?,
                  ),
                ),
              ),
            });
      final saved = sync == null || onlineOnly
          ? await provider.submitOrder(request)
          : null;
      if (!mounted) return;
      if (local?.errorCode == 'validation') {
        _showError(local?.error ?? 'Check the order details and try again.');
        return;
      }
      setState(() {
        _orderRequest = null;
        _orderUnconfirmed = false;
        _cartItems.clear();
        _activeView = 'orders';
        _currentTabIndex = 3;
      });
      if (local != null && local.status != OfflineStatus.synced) {
        await showLocalOperation(context, local);
        return;
      }
      final refresh = provider.reloadOrdersAfterAction();
      final label =
          saved?.orderNumber ??
          local?.serverLabel ??
          'Order #${local?.serverId}';
      final total = saved?.totalAmount ?? local?.serverTotal;
      final status = saved?.orderStatus ?? local?.serverStatus;
      await _showConfirmation(
        'Order placed',
        [
          label,
          if (total != null) _formatCurrency(total),
          if (status != null) 'Status: $status',
        ].join('\n'),
      );
      await refresh;
    } catch (error) {
      if (mounted) {
        final status = error is ApiException ? error.statusCode : null;
        final uncertain =
            _orderRequest != null &&
            (status == null || status == 408 || status >= 500);
        setState(() => _orderUnconfirmed = uncertain);
        _showError(
          uncertain
              ? 'The order could not be confirmed. Check the same submission before placing another.'
              : provider.actionError ??
                    (error is ApiException
                        ? error.message
                        : 'Unable to place the order.'),
        );
      }
    } finally {
      if (mounted) setState(() => _checkingOut = false);
    }
  }

  Future<void> _submitServiceRequest() async {
    final provider = context.read<ServiceRequestProvider>();
    if (provider.submitting || _confirmingService) return;
    final input = _quantityController.text.trim();
    final quantity = double.tryParse(input);
    final error = quantity == null || quantity <= 0
        ? 'Input required'
        : !RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(input) ||
              quantity < 0.01 ||
              quantity > 9999999999.99
        ? 'Enter a quantity with up to two decimal places in the supported range.'
        : null;
    setState(() => _quantityError = error);
    if (error != null) return;

    final type = _serviceType;
    final unit = _serviceUnit;
    final instructions = _detailsController.text.trim();
    final sync = context.read<OfflineSync?>();
    final offline = sync?.isOffline == true;
    setState(() => _confirmingService = true);
    final confirmed = await feedTrackConfirm(
      context,
      title: 'Confirm Service Request',
      message: offline
          ? 'Save ${type.label} for $input $unit and submit it when FeedTrack reconnects?'
          : 'Submit ${type.label} for $input $unit for Feed Mill review?',
      action: offline ? 'Save draft' : 'Confirm request',
    );
    if (!mounted) return;
    if (!confirmed || provider.submitting) {
      setState(() => _confirmingService = false);
      return;
    }

    try {
      final payload = <String, Object?>{
        'service_type': type.value,
        'quantity': input,
        'unit': unit,
        'instructions': instructions,
        'submission_token': _serviceToken ??= newSubmissionToken(),
      };
      final local = await sync?.submit(OfflineKind.serviceRequest, payload);
      final saved = sync == null ? await provider.submit(payload) : null;
      if (!mounted) return;
      if (local?.errorCode == 'validation') {
        await feedTrackResult(
          context,
          title: 'Service Request Failed',
          message: local?.error ?? 'Check the request details and try again.',
          success: false,
        );
        return;
      }
      _serviceToken = null;
      _quantityController.clear();
      _detailsController.clear();
      if (local != null && local.status != OfflineStatus.synced) {
        await showLocalOperation(context, local);
        return;
      }
      final label =
          saved?.requestNumber ??
          local?.serverLabel ??
          'Request #${local?.serverId}';
      final status = saved?.status ?? local?.serverStatus;
      await _showConfirmation(
        'Service request submitted',
        [label, if (status != null) 'Status: $status'].join('\n'),
      );
    } catch (error) {
      if (mounted) {
        await feedTrackResult(
          context,
          title: 'Service Request Failed',
          message: error.toString(),
          success: false,
        );
      }
    } finally {
      if (mounted) setState(() => _confirmingService = false);
    }
  }

  void _refreshSyncedRequests() {
    context.read<OrderProvider>().reloadOrdersAfterAction();
    context.read<ServiceRequestProvider?>()?.reloadHistoryAfterAction();
    context.read<FeedProvider>().reloadFeedsAfterAction();
  }

  void _showError(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _showConfirmation(String title, String details) =>
      feedTrackResult(context, title: title, message: details);

  // --- UI Views ---

  Widget _buildHomeView() {
    final user = context.watch<AuthProvider>().user;
    final orders = context.watch<OrderProvider>();
    final requests = context.watch<ServiceRequestProvider?>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (user != null) ...[
          FeedTrackSurface(
            color: AppTheme.platinum,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Welcome, ${user.name}',
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(
                              color: AppTheme.darkTeal,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      if (user.email.isNotEmpty) Text(user.email),
                      const SizedBox(height: 6),
                      FeedTrackStatusBadge(user.status),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Open profile',
                  icon: const Icon(Icons.person_outline),
                  onPressed: () => setState(() {
                    _currentTabIndex = 4;
                    _activeView = 'profile';
                  }),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTheme.sectionGap),
        ],
        const DashboardSectionTitle('Available Feed Products'),
        const SizedBox(height: 8),

        _buildFeedProductsContent(limit: 4),

        const SizedBox(height: AppTheme.cardGap),
        const DashboardSectionTitle('Recent Orders'),
        if (orders.status == LoadStatus.success ||
            orders.status == LoadStatus.empty)
          FeedTrackKpiGrid(
            values: [
              for (final (label, status) in [
                ('Pending Orders', 'pending'),
                ('Approved Orders', 'approved'),
                ('Completed Orders', 'completed'),
              ])
                (
                  label,
                  orders.orders
                      .where((order) => order.orderStatus == status)
                      .length
                      .toString(),
                ),
            ],
          ),
        _buildOrdersView(orders.orders.take(3).toList(), 'No orders yet.'),
        if (requests != null) ...[
          const DashboardSectionTitle('Recent Service Requests'),
          if (requests.historyStatus == LoadStatus.initial ||
              requests.historyStatus == LoadStatus.loading)
            const LinearProgressIndicator()
          else if (requests.historyStatus == LoadStatus.error)
            FeedTrackEmptyState(
              requests.historyError ?? 'Unable to load requests.',
              retry: requests.loadHistory,
            )
          else if (requests.requests.isEmpty)
            const FeedTrackEmptyState('No service requests yet.')
          else
            for (final request in requests.requests.take(3))
              FeedTrackRecordCard(
                title: request.requestNumber,
                subtitle: request.serviceLabel,
                statuses: [FeedTrackStatusBadge(request.status)],
                onTap: () => setState(() {
                  _currentTabIndex = 2;
                  _activeView = 'request';
                }),
              ),
        ],
        const SizedBox(height: 16),
        ElevatedButton(
          onPressed: () {
            setState(() {
              _activeView = 'products';
              _currentTabIndex = 1;
            });
          },
          child: const Text(
            'Browse all products',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
        ),
        const SizedBox(height: 16),
        const DashboardSectionTitle('Quick Actions'),
        const SizedBox(height: 8),

        _buildActionTile(
          Icons.grid_view_rounded,
          'Browse Products',
          'See all feeds for sale',
          () {
            setState(() {
              _activeView = 'products';
              _currentTabIndex = 1;
            });
          },
        ),
        _buildActionTile(
          Icons.shopping_cart_outlined,
          'My Cart',
          '$_cartCount items ready',
          () {
            setState(() => _activeView = 'cart');
          },
        ),
        _buildActionTile(
          Icons.build_outlined,
          'Request Service',
          'Submit custom feed requests',
          () {
            context.read<ServiceRequestProvider>().loadHistory();
            setState(() {
              _activeView = 'request';
              _currentTabIndex = 2;
            });
          },
        ),
        _buildActionTile(
          Icons.receipt_long_outlined,
          'My Orders',
          'Track active requests',
          () {
            setState(() {
              _activeView = 'orders';
              _currentTabIndex = 3;
            });
          },
        ),
        _buildActionTile(
          Icons.history_outlined,
          'Order History',
          'Completed purchases',
          () {
            setState(() => _activeView = 'history');
          },
        ),
      ],
    );
  }

  Widget _buildDetailsView() {
    final catalog = context.watch<FeedProvider>();
    final product = _currentProduct(catalog);

    if (product == null) {
      return _buildFeedMessage(
        catalog.error ?? 'This product is no longer available.',
      );
    }

    return FeedTrackSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 160,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppTheme.platinum,
                borderRadius: BorderRadius.circular(AppTheme.cardRadius),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: _productImage(product),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            _productMetadata(product).join(' · '),
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 8),
          for (final (index, price) in _displayPrices(product).indexed)
            Text(
              price,
              style:
                  (index == 0
                          ? Theme.of(context).textTheme.titleLarge
                          : Theme.of(context).textTheme.bodyMedium)
                      ?.copyWith(
                        color: AppTheme.blackForest,
                        fontWeight: FontWeight.w700,
                      ),
            ),
          Text(_stockLabel(product)),
          for (final charge in _rawMaterialCharges(product)) Text(charge),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: FeedTrackStatusBadge(_stockStatus(product)),
          ),
          const SizedBox(height: 12),
          if (product['description'] case final String description
              when description.isNotEmpty)
            Text(description, style: const TextStyle(color: Colors.grey)),
          const Divider(height: 28),
          const Text('Quantity', style: TextStyle(fontWeight: FontWeight.bold)),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              IconButton(
                tooltip: 'Decrease quantity',
                onPressed: () {
                  if (_selectedQuantity > 100) {
                    setState(() => _selectedQuantity -= 100);
                  }
                },
                icon: const Icon(Icons.remove_circle_outline),
              ),
              Text(
                CashierAmounts.quantity(_selectedQuantity),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              IconButton(
                tooltip: 'Increase quantity',
                onPressed: _canAdd(product, _selectedQuantity + 100)
                    ? () => setState(() => _selectedQuantity += 100)
                    : null,
                icon: const Icon(Icons.add_circle_outline),
              ),
              IconButton(
                tooltip: 'Enter exact quantity',
                onPressed: _orderUnconfirmed
                    ? null
                    : () => _reviewQuantity(product),
                icon: const Icon(Icons.edit_outlined),
              ),
            ],
          ),
          if ((CashierAmounts.parse(product['price']) ?? 0) > 0)
            FeedTrackAmountRow(
              'Estimated Subtotal',
              CashierAmounts.money(
                _lineTotal({...product, 'quantity': _selectedQuantity}),
              ),
              emphasized: true,
            ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed:
                _checkingOut ||
                    _orderUnconfirmed ||
                    !_canAdd(product, _selectedQuantity)
                ? null
                : _addToCart,
            icon: const Icon(Icons.shopping_cart_outlined),
            label: const Text('Add to Cart'),
          ),
        ],
      ),
    );
  }

  Widget _buildCartView() {
    final offline = context.watch<OfflineSync?>()?.isOffline == true;
    final needsConnection = offline && _cartRequiresOnline;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_cartItems.isEmpty)
          _buildFeedMessage('Your cart is currently empty.')
        else ...[
          ..._cartItems.map((item) {
            final price = CashierAmounts.parse(item['price'])!;
            final quantity = item['quantity'] as int;

            return Padding(
              padding: const EdgeInsets.only(bottom: AppTheme.cardGap),
              child: FeedTrackSurface(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    SizedBox.square(dimension: 42, child: _productImage(item)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item['name'].toString(),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            '${CashierAmounts.money(price)} × ${CashierAmounts.quantity(quantity)} ${item['unit']}',
                            style: const TextStyle(color: Colors.grey),
                          ),
                          for (final charge in _rawMaterialCharges(item))
                            Text(charge),
                          Text(
                            'Subtotal: ${CashierAmounts.money(_lineTotal(item))}',
                            style: const TextStyle(
                              color: AppTheme.darkTeal,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove item',
                      onPressed: _checkingOut || _orderUnconfirmed
                          ? null
                          : () {
                              setState(() {
                                _cartItems.remove(item);
                                _orderRequest = null;
                              });
                            },
                      icon: const Icon(Icons.delete_outline, color: Colors.red),
                    ),
                  ],
                ),
              ),
            );
          }),
          const SizedBox(height: 12),
          FeedTrackSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FeedTrackAmountRow(
                  'Estimated Total',
                  CashierAmounts.money(_cartTotal),
                  emphasized: true,
                ),
                const SizedBox(height: 8),
                const Text(
                  'FeedTrack verifies prices and stock when you place the order.',
                ),
                if (needsConnection)
                  const Text('Connect to FeedTrack to order raw materials.'),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: _checkingOut || _cartItems.isEmpty || needsConnection
                ? null
                : _checkout,
            child: Text(
              _checkingOut
                  ? 'Saving order...'
                  : _orderUnconfirmed
                  ? 'Check original order'
                  : offline && !_cartRequiresOnline
                  ? 'Save order draft'
                  : 'Place Order',
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildOrdersView(
    List<OrderSummary> orders,
    String emptyMessage, {
    bool scrollable = false,
  }) {
    final provider = context.watch<OrderProvider>();
    final status =
        (provider.status == LoadStatus.initial ||
                provider.status == LoadStatus.loading) &&
            provider.orders.isEmpty
        ? const Center(child: CircularProgressIndicator())
        : provider.status == LoadStatus.error
        ? OutlinedButton(
            onPressed: provider.loadOrders,
            child: Text(provider.error ?? 'Unable to load orders. Retry'),
          )
        : orders.isEmpty
        ? FeedTrackEmptyState(emptyMessage)
        : null;
    if (scrollable) {
      return ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppTheme.pageInset),
        itemCount: orders.length + (status == null ? 0 : 1),
        itemBuilder: (_, index) {
          if (status == null) return _orderCard(provider, orders[index]);
          if (index == 0) return status;
          return _orderCard(provider, orders[index - 1]);
        },
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?status,
        for (final order in orders) _orderCard(provider, order),
      ],
    );
  }

  Widget _orderCard(OrderProvider provider, OrderSummary order) =>
      FeedTrackRecordCard(
        title: order.orderNumber.isEmpty ? '#${order.id}' : order.orderNumber,
        subtitle: [
          if (order.orderDate != null) order.orderDate!,
          ...order.items.map(
            (item) =>
                '${item.feedName} × ${item.quantity} ${item.unit ?? ''}'.trim(),
          ),
        ].join('\n'),
        value: feedTrackMoney(order.totalAmount),
        statuses: feedTrackOrderBadges(order),
        onTap: () => Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => OrderDetailsScreen(
              orderId: order.id,
              service: provider.orderService,
              customerView: true,
              actions: (saved, reload) => CustomerOrderActions(
                order: saved,
                service: provider.orderService,
                refresh: () {
                  provider.reloadOrdersAfterAction();
                  reload();
                },
              ),
            ),
          ),
        ),
      );

  Widget _buildRequestServiceView() {
    final provider = context.watch<ServiceRequestProvider>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FeedTrackSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const DashboardSectionTitle('Request Details'),
              const SizedBox(height: 12),
              DropdownButtonFormField<CustomerServiceType>(
                initialValue: _serviceType,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Service type',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final type in CustomerServiceType.values)
                    DropdownMenuItem(value: type, child: Text(type.label)),
                ],
                onChanged: provider.submitting
                    ? null
                    : (type) {
                        if (type == null) return;
                        setState(() {
                          _serviceType = type;
                          _serviceToken = null;
                        });
                      },
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _quantityController,
                      enabled: !provider.submitting,
                      onChanged: (_) => setState(() {
                        _serviceToken = null;
                        _quantityError = null;
                      }),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Estimated quantity',
                        errorText: _quantityError,
                        errorMaxLines: 4,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String>(
                      initialValue: _serviceUnit,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Unit',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'kg', child: Text('kg')),
                        DropdownMenuItem(value: 'sack', child: Text('Sacks')),
                      ],
                      onChanged: provider.submitting
                          ? null
                          : (unit) {
                              if (unit == null) return;
                              setState(() {
                                _serviceUnit = unit;
                                _serviceToken = null;
                              });
                            },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              TextField(
                controller: _detailsController,
                enabled: !provider.submitting,
                onChanged: (_) => _serviceToken = null,
                maxLength: 2000,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText:
                      _serviceType == CustomerServiceType.customFeedFormulation
                      ? 'Desired formulation'
                      : 'Special instructions',
                  hintText:
                      _serviceType == CustomerServiceType.customFeedFormulation
                      ? 'Feed type, ingredients, amounts or percentages, and instructions'
                      : null,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: provider.submitting || _confirmingService
                    ? null
                    : _submitServiceRequest,
                child: Text(
                  provider.submitting
                      ? 'Submitting request...'
                      : 'Submit request',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppTheme.sectionGap),
        const DashboardSectionTitle('Service Request History'),
        const SizedBox(height: 8),
        if (provider.historyStatus == LoadStatus.loading &&
            provider.requests.isEmpty)
          const Center(child: CircularProgressIndicator())
        else if (provider.historyStatus == LoadStatus.error)
          Text(provider.historyError ?? 'Unable to load service requests.')
        else if (provider.historyStatus == LoadStatus.empty)
          const Text('No service requests yet.'),
        for (final request in provider.requests)
          FeedTrackRecordCard(
            title: request.requestNumber,
            subtitle:
                '${request.serviceLabel} · ${MaterialLocalizations.of(context).formatShortDate(request.createdAt.toLocal())}',
            value: '${request.quantity} ${request.unit}',
            statuses: [FeedTrackStatusBadge(request.status)],
            onTap: () => showDialog<void>(
              context: context,
              builder: (context) => FeedTrackDetailDialog(
                title: Text(request.requestNumber),
                content: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      request.serviceLabel,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text('${request.quantity} ${request.unit}'),
                    Text(
                      MaterialLocalizations.of(context)
                          .formatShortDate(request.createdAt.toLocal()),
                    ),
                    const SizedBox(height: 8),
                    FeedTrackStatusBadge(request.status),
                    const Divider(),
                    Text(
                      'Instructions',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(request.instructions ?? 'No instructions provided.'),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildProfileView() {
    final auth = context.watch<AuthProvider>();
    final user = auth.user;
    final offline = context.watch<OfflineSync?>()?.isOffline == true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FeedTrackSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const DashboardSectionTitle('Personal Information'),
              const SizedBox(height: 12),
              _buildProfileRow('Full Name', user?.name ?? 'Customer'),
              const Divider(),
              _buildProfileRow('Email', user?.email ?? ''),
              const Divider(),
              _buildProfileRow('Phone', user?.phone ?? ''),
              const Divider(),
              _buildProfileRow('Address', user?.address ?? ''),
              if (user?.businessName case final name?) ...[
                const Divider(),
                _buildProfileRow('Business Name', name),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (user != null)
          FilledButton(
            onPressed: offline
                ? null
                : () async {
                    final saved = await showDialog<bool>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => CustomerProfileEditor(
                        user: user,
                        save: auth.updateCustomerProfile,
                      ),
                    );
                    if (mounted && saved == true) {
                      await _showConfirmation(
                        'Profile updated',
                        'Your details were saved.',
                      );
                    }
                  },
            child: const Text('Edit Profile'),
          ),
        if (offline) const Text('Connect to FeedTrack to update your profile.'),
        TextButton(
          onPressed: () async {
            await context.read<AuthProvider>().logout();
          },
          child: const Text(
            'Sign out',
            style: TextStyle(
              color: Colors.redAccent,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }

  // --- Helper Layout Builders ---

  Widget _productRow(
    List<Map<String, dynamic>> products,
    int start,
    int columns,
  ) {
    if (products.length == 1) columns = 1;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.cardGap),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppTheme.cardGap,
        children: [
          for (var slot = 0; slot < columns; slot++)
            Expanded(
              child: start + slot < products.length
                  ? _productCard(products[start + slot])
                  : const SizedBox.shrink(),
            ),
        ],
      ),
    );
  }

  Widget _productCard(Map<String, dynamic> product) => FeedProductCard(
    name: product['name'] as String,
    image: _productImage(product),
    metadata: _productMetadata(product).join(' · '),
    prices: _displayPrices(product),
    stock: _stockLabel(product),
    status: FeedTrackStatusBadge(_stockStatus(product)),
    onOpen: () => _openProduct(product),
  );

  List<String> _displayPrices(Map<String, dynamic> product) => [
    if (CashierAmounts.parse(product['price']) case final price? when price > 0)
      _productPrice(product)
    else
      'Price unavailable',
    if (product['alternatePrice'] case final double price when price > 0)
      '${feedTrackMoney(price)} per ${product['alternateUnit']}',
  ];

  Widget _buildActionTile(
    IconData icon,
    String title,
    String subtitle,
    VoidCallback onTap,
  ) {
    return FeedTrackRecordCard(
      title: title,
      subtitle: subtitle,
      leading: CircleAvatar(
        radius: 14,
        backgroundColor: AppTheme.platinum,
        child: Icon(icon, color: AppTheme.darkTeal, size: 16),
      ),
      onTap: onTap,
    );
  }

  Widget _buildProfileRow(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: AppTheme.darkTeal,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

  // --- Main Build ---

  @override
  Widget build(BuildContext context) {
    final (title, content) = switch (_activeView) {
      'products' => ('Products', _buildProductCatalog()),
      'request' => ('Request Service', _buildRequestServiceView()),
      'details' => (
        _selectedProduct?['name'].toString() ?? 'Product Details',
        _buildDetailsView(),
      ),
      'cart' => ('My Cart', _buildCartView()),
      'orders' => (
        'My Orders',
        _buildOrdersView(
          _ordersForDisplay(),
          'No active orders found.',
          scrollable: true,
        ),
      ),
      'history' => (
        'Order History',
        _buildOrdersView(
          _ordersForDisplay()
              .where(
                (order) =>
                    order.orderStatus == 'completed' ||
                    order.orderStatus == 'cancelled',
              )
              .toList(),
          'No completed orders yet.',
          scrollable: true,
        ),
      ),
      'profile' => ('Profile', _buildProfileView()),
      _ => ('Home', _buildHomeView()),
    };
    final user = context.watch<AuthProvider>().user;
    final offline = context.watch<OfflineSync?>()?.isOffline == true;

    final refresh = switch (_activeView) {
      'products' => context.read<FeedProvider>().loadFeeds,
      'orders' || 'history' => context.read<OrderProvider>().loadOrders,
      'request' => context.read<ServiceRequestProvider?>()?.loadHistory,
      _ => null,
    };
    final ownScroll =
        _activeView == 'products' ||
        _activeView == 'orders' ||
        _activeView == 'history';
    final scroll = ownScroll
        ? content
        : SingleChildScrollView(
            physics: refresh == null
                ? null
                : const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              AppTheme.pageInset,
              8,
              AppTheme.pageInset,
              AppTheme.pageInset,
            ),
            child: content,
          );

    return Scaffold(
      backgroundColor: AppTheme.platinum,
      appBar: DashboardIdentityHeader(
        textScale: MediaQuery.textScalerOf(context).scale(16) / 16,
        identity: user?.name ?? 'Customer',
        subtitle: 'FeedTrack Customer',
        avatar: Image.asset(
          'assets/images/mbrlc.png',
          width: 34,
          height: 34,
          errorBuilder: (_, _, _) => const CircleAvatar(
            radius: 18,
            backgroundColor: Colors.white24,
            child: Icon(Icons.storefront, size: 20, color: Colors.white),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Open cart',
            onPressed: () => setState(() => _activeView = 'cart'),
            icon: Badge(
              isLabelVisible: _cartCount > 0,
              backgroundColor: AppTheme.yellowGreen,
              textColor: AppTheme.darkTeal,
              label: Text('$_cartCount'),
              child: const Icon(Icons.shopping_cart_outlined),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Theme(
          data: Theme.of(context).copyWith(
            textTheme: Theme.of(context).textTheme.apply(
              bodyColor: AppTheme.darkTeal,
              displayColor: AppTheme.darkTeal,
            ),
          ),
          child: Column(
            children: [
              DashboardPageTitle(
                title: title,
                action: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_activeView == 'home')
                      IconButton(
                        tooltip: 'Refresh dashboard',
                        onPressed: _refreshSyncedRequests,
                        icon: const Icon(Icons.refresh),
                      ),
                    if (_activeView == 'details' || _activeView == 'cart')
                      IconButton(
                        tooltip: 'Back to products',
                        onPressed: () => setState(() {
                          _activeView = 'products';
                          _currentTabIndex = 1;
                        }),
                        icon: const Icon(Icons.arrow_back),
                      ),
                    const DashboardSyncCenterAction(),
                  ],
                ),
              ),
              OfflineSyncBanner(
                onSynchronized: _refreshSyncedRequests,
                onReconnect: _refreshSyncedRequests,
                visible: offline,
                showSyncAction: false,
              ),
              Expanded(
                child: refresh == null
                    ? scroll
                    : DashboardRefresh(
                        key: ValueKey(_activeView),
                        onRefresh: refresh,
                        child: scroll,
                      ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentTabIndex,
        type: BottomNavigationBarType.fixed,
        backgroundColor: AppTheme.blackForest,
        selectedItemColor: AppTheme.yellowGreen,
        unselectedItemColor: Colors.white70,
        onTap: (index) {
          setState(() {
            _currentTabIndex = index;

            switch (index) {
              case 0:
                _activeView = 'home';
                break;
              case 1:
                _activeView = 'products';
                break;
              case 2:
                context.read<ServiceRequestProvider>().loadHistory();
                _activeView = 'request';
                break;
              case 3:
                _activeView = 'orders';
                break;
              case 4:
                _activeView = 'profile';
                break;
            }
          });
        },
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_outlined),
            label: 'Home',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.grid_view_outlined),
            label: 'Products',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.build_outlined),
            label: 'Request',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.receipt_long_outlined),
            label: 'Orders',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.person_outline),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}

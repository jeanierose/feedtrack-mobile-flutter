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
import '../../models/dashboard_summary.dart';
import '../../models/feed_product.dart';
import '../../models/load_status.dart';
import '../../models/order_summary.dart';
import '../../models/report_period.dart';
import '../../models/sale_receipt.dart';
import '../../models/submission_token.dart';
import '../../models/transaction_requests.dart';
import '../../offline/offline_gateway.dart';
import '../../offline/offline_sync.dart';
import '../../offline/offline_widgets.dart';
import '../../providers/auth_provider.dart';
import '../../providers/dashboard_provider.dart';
import '../../providers/feed_provider.dart';
import '../../providers/inventory_provider.dart';
import '../../providers/order_provider.dart';
import '../../providers/sale_provider.dart';
import '../orders/order_details.dart';
import 'sale_receipt_dialog.dart';

class _SaleCartLine {
  final FeedProduct? feed;
  final int? rawMaterialId;
  final int? sellingOptionId;
  final String? materialTypeLabel;
  final String name;
  final String? unit;
  final String? selectedUnit;
  final int labor;
  final int processingCharge;
  final int unitPrice;
  final int available;
  final int quantityStep;
  int quantity;

  _SaleCartLine({
    this.feed,
    this.rawMaterialId,
    this.sellingOptionId,
    this.materialTypeLabel,
    required this.name,
    required this.unit,
    this.selectedUnit,
    this.labor = 0,
    this.processingCharge = 0,
    required this.unitPrice,
    required this.available,
    this.quantityStep = 1,
  }) : quantity = available < 100 ? available : 100;

  int get lineTotal => CashierAmounts.lineTotal(unitPrice, quantity) + labor;
  bool get requiresOnline => rawMaterialId != null || selectedUnit != null;

  String get quantityLabel {
    final unit = this.unit?.trim();
    final value = CashierAmounts.quantity(quantity);
    if (unit == null || unit.isEmpty) return value;
    if (unit.toLowerCase() == 'sack' || unit.toLowerCase() == 'sacks') {
      return '$value ${quantity == 100 ? 'sack' : 'sacks'}';
    }
    return '$value $unit';
  }
}

class CashierDashboardUI extends StatefulWidget {
  const CashierDashboardUI({super.key});

  @override
  State<CashierDashboardUI> createState() => _CashierDashboardUIState();
}

class _CashierDashboardUIState extends State<CashierDashboardUI> {
  // Navigation State
  int _currentTabIndex = 1; // Default to 'New Sale' view tab

  // Local UI Inputs
  final List<_SaleCartLine> _cartItems = [];
  Future<List<SaleReceipt>>? _salesHistory;
  Future<void>? _salesHistoryFlight;
  Future<DashboardSummary>? _salesReport;
  int _reportDays = 0;
  ReportPeriod? _reportPeriod;
  Map<String, String>? _reportQuery;
  int _reportPickerRevision = 0;
  bool get _hasReportRange => _reportDays > 0 || _reportPeriod != null;
  bool _confirmingSale = false;
  final _orderPayments = <int, CompleteOrderSaleRequest>{};
  CreateWalkInSaleRequest? _saleRequest;
  bool _checkingSaleOutcome = false;
  bool _takingOrderPayment = false;
  bool _openingReceipt = false;
  bool _showDeliveries = false;
  final TextEditingController _cashReceivedController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      final feedProvider = context.read<FeedProvider>();
      if (feedProvider.status == LoadStatus.initial) {
        feedProvider.loadFeeds();
      }

      final dashboardProvider = context.read<DashboardProvider>();
      if (dashboardProvider.cashierStatus == LoadStatus.initial) {
        dashboardProvider.loadCashierSummary();
      }
    });
  }

  @override
  void dispose() {
    _cashReceivedController.dispose();
    super.dispose();
  }

  int get _cartTotal => _cartItems.fold(0, (sum, item) => sum + item.lineTotal);

  List<FeedProduct> _saleFeeds(FeedProvider feedProvider) {
    return feedProvider.feeds
        .where((feed) => (CashierAmounts.parse(feed.stockQuantity) ?? 0) > 0)
        .toList();
  }

  // --- Views ---

  Widget _buildHomeView() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const DashboardSectionTitle('Sales Summary'),
      const SizedBox(height: 8),
      _buildCashierSummary(),
      const SizedBox(height: 12),
      ElevatedButton.icon(
        onPressed: () => _openTab(1),
        icon: const Icon(Icons.shopping_cart_outlined),
        label: const Text('New Sale Transaction'),
      ),
      const SizedBox(height: 16),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Expanded(child: DashboardSectionTitle('Recent Sales')),
          TextButton(
            onPressed: () => _openTab(3),
            child: const Text('View all'),
          ),
        ],
      ),
      _buildSalesHistory(limit: 3),
      Wrap(
        spacing: 12,
        children: [
          OutlinedButton.icon(
            onPressed: () {
              setState(() => _showDeliveries = true);
              _openTab(2);
            },
            icon: const Icon(Icons.local_shipping_outlined),
            label: const Text('Track Deliveries'),
          ),
          OutlinedButton.icon(
            onPressed: () {
              _loadReport(1);
              _openTab(3);
            },
            icon: const Icon(Icons.bar_chart),
            label: const Text('Daily Sales Report'),
          ),
        ],
      ),
    ],
  );

  Widget _buildCashierSummary({DashboardSummary? report}) {
    final provider = context.watch<DashboardProvider>();
    final summary = report ?? provider.cashierSummary;
    if (report == null &&
        (provider.cashierStatus == LoadStatus.initial ||
            provider.cashierStatus == LoadStatus.loading)) {
      return const Center(child: CircularProgressIndicator());
    }
    if (summary == null) {
      return FeedTrackEmptyState(
        provider.cashierError ?? 'Sales summary unavailable.',
        retry: provider.loadCashierSummary,
      );
    }
    return FeedTrackKpiGrid(
      values: [
        if (report == null)
          (
            "Today's Total Sales",
            summary.todayRevenue == null
                ? 'Unavailable'
                : feedTrackMoney(summary.todayRevenue!),
          ),
        ('Transactions', summary.transactions.toString()),
        if (report == null)
          if (summary.todayTransactions case final count?)
            ('Transactions today', count.toString()),
        ('Total Revenue', feedTrackMoney(summary.totalRevenue)),
        if (report == null)
          ('Pending Customer Orders', summary.pendingOrders.toString()),
        if (report == null)
          if (summary.awaitingDelivery case final count?)
            ('Awaiting Delivery', count.toString()),
        if (report != null)
          (
            'Average Transaction',
            summary.transactions == 0
                ? feedTrackMoney(0)
                : feedTrackMoney(summary.totalRevenue / summary.transactions),
          ),
      ],
    );
  }

  Widget _buildNewSaleView() {
    final feedProvider = context.watch<FeedProvider>();
    final saleStatus = context.watch<SaleProvider>().status;
    final feeds = _saleFeeds(feedProvider);
    final totalAmount = _cartTotal;
    final cash = _cashReceivedController.text.trim();
    final paymentAmount = CashierAmounts.parse(cash);
    final changeAmount = (paymentAmount ?? 0) - totalAmount;
    final isSubmitting = saleStatus == LoadStatus.loading || _confirmingSale;
    final canEdit = !isSubmitting && !_checkingSaleOutcome;
    final offline = context.watch<OfflineSync?>()?.isOffline == true;
    final onlineOnlyCart = _cartItems.any((line) => line.requiresOnline);
    final canComplete =
        !isSubmitting &&
        (!offline || !onlineOnlyCart) &&
        _cartItems.isNotEmpty &&
        totalAmount <= CashierAmounts.max &&
        paymentAmount != null &&
        paymentAmount >= totalAmount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => _openTab(0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.chevron_left, color: Theme.of(context).primaryColor),
              Text(
                'Back to dashboard',
                style: TextStyle(
                  color: Theme.of(context).primaryColor,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const DashboardSectionTitle('Sale Cart'),
                const SizedBox(height: 8),
                if (_cartItems.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'No items added yet.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey),
                    ),
                  )
                else
                  ..._cartItems.asMap().entries.map((entry) {
                    final index = entry.key;
                    final item = entry.value;

                    return Padding(
                      padding: const EdgeInsets.only(bottom: AppTheme.cardGap),
                      child: FeedTrackSurface(
                        color: AppTheme.platinum,
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                if (item.feed case final feed?)
                                  SizedBox.square(
                                    dimension: 40,
                                    child: Image.asset(
                                      FeedAssets.sackForCategory(feed.category),
                                      excludeFromSemantics: true,
                                    ),
                                  )
                                else
                                  const SizedBox.square(
                                    dimension: 40,
                                    child: Icon(Icons.grain),
                                  ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      Text(
                                        item.quantityLabel,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        '${CashierAmounts.money(item.unitPrice)} / ${item.unit ?? 'unit'}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                      if (item.materialTypeLabel
                                          case final type?)
                                        Text(type),
                                      if (item.processingCharge > 0)
                                        Text(
                                          'Processing Included: ${CashierAmounts.money(item.processingCharge)} per kg',
                                        ),
                                      if (item.labor > 0)
                                        Text(
                                          'Labor: ${CashierAmounts.money(item.labor)}',
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            FeedTrackAmountRow(
                              'Line Total',
                              CashierAmounts.money(item.lineTotal),
                            ),
                            Wrap(
                              alignment: WrapAlignment.end,
                              children: [
                                IconButton(
                                  tooltip: 'Decrease quantity',
                                  onPressed: canEdit && item.quantity > 100
                                      ? () => _decrementCartItem(index)
                                      : null,
                                  icon: const Icon(Icons.remove_circle_outline),
                                ),
                                IconButton(
                                  tooltip: 'Edit quantity',
                                  onPressed: canEdit
                                      ? () => _editQuantity(item)
                                      : null,
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                                IconButton(
                                  tooltip: 'Increase quantity',
                                  onPressed:
                                      canEdit &&
                                          item.quantity + 100 <= item.available
                                      ? () => _incrementCartItem(index)
                                      : null,
                                  icon: const Icon(Icons.add_circle_outline),
                                ),
                                IconButton(
                                  tooltip: 'Remove item',
                                  onPressed: canEdit
                                      ? () => _removeCartItem(index)
                                      : null,
                                  icon: const Icon(Icons.delete_outline),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                const SizedBox(height: 12),
                if (feedProvider.status == LoadStatus.loading)
                  const LinearProgressIndicator()
                else if (feeds.isEmpty)
                  FeedTrackEmptyState(
                    feedProvider.error ?? 'No products with available stock.',
                    retry: feedProvider.loadFeeds,
                  ),
                OutlinedButton.icon(
                  onPressed: !canEdit || feeds.isEmpty
                      ? null
                      : () => _showAddItemSheet(feeds, offline: offline),
                  icon: const Icon(Icons.add),
                  label: const Text('Add item'),
                ),
                OutlinedButton.icon(
                  onPressed: canEdit && !offline ? _showRawMaterials : null,
                  icon: const Icon(Icons.add),
                  label: const Text('Add Raw Material'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        FeedTrackSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const DashboardSectionTitle('Payment'),
              const SizedBox(height: 12),
              TextField(
                controller: _cashReceivedController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                enabled: canEdit,
                onChanged: (_) => setState(() => _saleRequest = null),
                decoration: InputDecoration(
                  labelText: 'Payment amount',
                  border: const OutlineInputBorder(),
                  hintText: '0.00',
                  errorMaxLines: 2,
                  errorText: cash.isEmpty
                      ? null
                      : paymentAmount == null
                      ? 'Enter cash with no more than two decimal places.'
                      : paymentAmount < totalAmount
                      ? 'Cash received must cover the sale total.'
                      : null,
                ),
              ),
              const SizedBox(height: 12),
              FeedTrackAmountRow(
                'Total Amount Due',
                CashierAmounts.money(totalAmount),
                emphasized: true,
              ),
              const SizedBox(height: 8),
              FeedTrackAmountRow(
                'Expected Change',
                CashierAmounts.money(changeAmount < 0 ? 0 : changeAmount),
              ),
              const SizedBox(height: 12),
              if (totalAmount > CashierAmounts.max)
                const Text(
                  'The sale total exceeds the maximum allowed amount.',
                ),
              if (_checkingSaleOutcome)
                const Text(
                  'The last sale could not be confirmed. Retry the same sale before changing it.',
                ),
              if (offline && onlineOnlyCart)
                const Text(
                  'Reconnect to complete a sale with raw materials or alternate feed units.',
                ),
              ElevatedButton(
                onPressed: canComplete
                    ? () => _completeWalkInSale(paymentAmount)
                    : null,
                child: Text(
                  isSubmitting
                      ? 'Completing sale...'
                      : _checkingSaleOutcome
                      ? 'Retry same sale'
                      : offline
                      ? 'Prepare sale offline'
                      : 'Complete sale',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _showAddItemSheet(
    List<FeedProduct> feeds, {
    required bool offline,
  }) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => FractionallySizedBox(
        heightFactor: 0.82,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              DashboardPageTitle(
                title: 'Choose Feed Item',
                action: IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(sheetContext),
                  icon: const Icon(Icons.close),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  itemCount: feeds.length,
                  itemBuilder: (context, index) {
                    final feed = feeds[index];
                    final price = CashierAmounts.parse(feed.price);
                    final available = CashierAmounts.parse(feed.stockQuantity)!;
                    final unit = feed.unit?.trim();
                    final hasUnit = unit != null && unit.isNotEmpty;
                    final alternateUnit = feed.saleUnit == 'sack'
                        ? 'kg'
                        : 'sack';
                    final alternatePrice = CashierAmounts.parse(
                      alternateUnit == 'kg'
                          ? feed.pricePerKg
                          : feed.pricePerSack,
                    );
                    final alternateStock = alternateUnit == 'kg'
                        ? available * 50
                        : available ~/ 50;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: AppTheme.cardGap),
                      child: FeedProductCard(
                        name: feed.name,
                        actionLabel: 'Select Item',
                        image: Image.asset(
                          FeedAssets.sackForCategory(feed.category),
                          fit: BoxFit.contain,
                          excludeFromSemantics: true,
                        ),
                        metadata: [
                          feed.category,
                          feed.density,
                        ].nonNulls.join(' · '),
                        prices: [
                          if (price == null || price <= 0)
                            'Price unavailable'
                          else if (!hasUnit)
                            'Selling unit unavailable'
                          else
                            '${CashierAmounts.money(price)} / $unit',
                        ],
                        stock:
                            '${CashierAmounts.quantity(available)} ${unit ?? ''} in stock'
                                .trim(),
                        onOpen: price == null || price <= 0 || !hasUnit
                            ? null
                            : () {
                                Navigator.pop(sheetContext);
                                _addToCart(
                                  _SaleCartLine(
                                    feed: feed,
                                    name: feed.name,
                                    unit: unit,
                                    unitPrice: price,
                                    available: available,
                                  ),
                                );
                              },
                        trailingAction:
                            (feed.saleUnit != null &&
                                alternatePrice != null &&
                                alternatePrice > 0 &&
                                alternateStock > 0)
                            ? TextButton(
                                onPressed: offline
                                    ? null
                                    : () {
                                        Navigator.pop(sheetContext);
                                        _addToCart(
                                          _SaleCartLine(
                                            feed: feed,
                                            name: feed.name,
                                            unit: alternateUnit,
                                            selectedUnit: alternateUnit,
                                            unitPrice: alternatePrice,
                                            available: alternateStock,
                                            quantityStep: alternateUnit == 'kg'
                                                ? 50
                                                : 1,
                                          ),
                                        );
                                      },
                                child: Text(
                                  'Add by ${alternateUnit == 'sack' ? '50 kg sack' : 'kg'} · '
                                  '${CashierAmounts.money(alternatePrice)}',
                                ),
                              )
                            : null,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showRawMaterials() async {
    final service = context.read<SaleProvider>().saleService;
    final catalog = service.getRawMaterialCatalog();
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => FutureBuilder(
        future: catalog,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return FeedTrackEmptyState(snapshot.error.toString());
          }
          final materials = snapshot.data!.where((item) => item.stock > 0);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              const DashboardSectionTitle('Choose Raw Material'),
              if (materials.isEmpty)
                const FeedTrackEmptyState(
                  'No saleable raw materials in stock.',
                ),
              for (final material in materials)
                FeedTrackRecordCard(
                  title: material.name,
                  subtitle: [
                    material.typeLabel,
                    if (material.rawMaterialName case final name?
                        when name != material.name)
                      name,
                    if (material.optionName case final option?
                        when option != material.name &&
                            option != material.rawMaterialName)
                      option,
                    '${CashierAmounts.money(material.price)} per kg',
                    if (material.processingCharge > 0)
                      'Processing Included: ${CashierAmounts.money(material.processingCharge)} per kg',
                    if (material.labor > 0)
                      'Labor per Line: ${CashierAmounts.money(material.labor)}',
                    'Stock: ${CashierAmounts.quantity(material.stock)} kg',
                  ].join('\n'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _addToCart(
                      _SaleCartLine(
                        rawMaterialId: material.id,
                        sellingOptionId: material.sellingOptionId,
                        materialTypeLabel: material.typeLabel,
                        name: material.name,
                        unit: 'kg',
                        selectedUnit: 'kg',
                        labor: material.labor,
                        processingCharge: material.processingCharge,
                        unitPrice: material.price,
                        available: material.stock,
                      ),
                    );
                  },
                ),
            ],
          );
        },
      ),
    );
  }

  void _addToCart(_SaleCartLine line) {
    final index = _cartItems.indexWhere(
      (item) =>
          item.feed?.id == line.feed?.id &&
          item.rawMaterialId == line.rawMaterialId &&
          item.sellingOptionId == line.sellingOptionId,
    );
    if (index >= 0) {
      if (_cartItems[index].unit == line.unit &&
          _cartItems[index].unitPrice == line.unitPrice &&
          _cartItems[index].labor == line.labor &&
          _cartItems[index].processingCharge == line.processingCharge) {
        _incrementCartItem(index);
      } else {
        _showSaleMessage(
          'Remove the existing line before changing its unit or price.',
        );
      }
      return;
    }
    setState(() {
      _saleRequest = null;
      _cartItems.add(line);
    });
  }

  void _incrementCartItem(int index) {
    final line = _cartItems[index];
    if (line.quantity + 100 > line.available) {
      _showSaleMessage('The quantity exceeds the available stock.');
      return;
    }
    setState(() {
      _saleRequest = null;
      line.quantity += 100;
    });
  }

  void _decrementCartItem(int index) {
    setState(() {
      if (_cartItems[index].quantity > 100) {
        _saleRequest = null;
        _cartItems[index].quantity -= 100;
      }
    });
  }

  void _removeCartItem(int index) {
    setState(() {
      _saleRequest = null;
      _cartItems.removeAt(index);
    });
  }

  Future<void> _editQuantity(_SaleCartLine line) async {
    final form = GlobalKey<FormState>();
    var quantity = line.quantity;
    final selected = await showDialog<int>(
      context: context,
      builder: (dialogContext) => FeedTrackDetailDialog(
        title: Text('Quantity for ${line.name}'),
        content: Form(
          key: form,
          child: TextFormField(
            initialValue: CashierAmounts.quantity(quantity),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Sale quantity',
              helperText:
                  'Available: ${CashierAmounts.quantity(line.available)} ${line.unit}',
              errorMaxLines: 2,
            ),
            onChanged: (value) => quantity = CashierAmounts.parse(value) ?? 0,
            validator: (_) => quantity <= 0
                ? 'Enter a positive quantity with up to two decimal places.'
                : quantity > line.available
                ? 'The quantity exceeds the available stock.'
                : quantity % line.quantityStep != 0
                ? 'Enter a multiple of ${CashierAmounts.quantity(line.quantityStep)} ${line.unit}.'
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
    if (!mounted || selected == null || selected == line.quantity) return;
    setState(() {
      _saleRequest = null;
      line.quantity = selected;
    });
  }

  void _openTab(int index, {bool refresh = false}) {
    if (_openingReceipt ||
        context.read<SaleProvider>().status == LoadStatus.loading ||
        context.read<OrderProvider>().actionStatus == LoadStatus.loading) {
      return;
    }
    if (index == 2) {
      final orders = context.read<OrderProvider>();
      if (orders.status != LoadStatus.loading) orders.loadOrders();
    }
    final dashboard = context.read<DashboardProvider>();
    if ((index == 0 || index == 3) &&
        dashboard.cashierStatus == LoadStatus.error) {
      dashboard.loadCashierSummary();
    }
    setState(() => _currentTabIndex = index);
    if ((index == 0 || index == 3) && (refresh || _salesHistory == null)) {
      _refreshSalesHistory(afterCurrent: refresh);
    }
  }

  Future<void> _refreshSalesHistory({bool afterCurrent = false}) {
    if (!mounted) return Future.value();
    if (_salesHistoryFlight case final active?) {
      return afterCurrent ? active.then((_) => _refreshSalesHistory()) : active;
    }
    final request = context.read<SaleProvider>().saleService.getSales();
    setState(() {
      _salesHistory = request;
    });
    return _salesHistoryFlight = request
        .then<void>((_) {}, onError: (Object _) {})
        .whenComplete(() => _salesHistoryFlight = null);
  }

  Future<void> _completeWalkInSale(int paymentAmount) async {
    final provider = context.read<SaleProvider>();
    if (_openingReceipt ||
        provider.status == LoadStatus.loading ||
        _cartItems.isEmpty) {
      return;
    }

    if (_confirmingSale) return;
    final sync = context.read<OfflineSync?>();
    final offline = sync?.isOffline == true;
    final onlineOnly = _cartItems.any((line) => line.requiresOnline);
    if (offline && onlineOnly) return;
    setState(() => _confirmingSale = true);
    final confirmed = await feedTrackConfirm(
      context,
      title: offline ? 'Save Walk-In Sale Draft?' : 'Complete Walk-In Sale?',
      message: _checkingSaleOutcome
          ? 'Check the original submission without creating a second sale.'
          : offline
          ? 'Save this draft for ${CashierAmounts.money(_cartTotal)}. The sale and payment are unconfirmed until FeedTrack synchronizes it.'
          : 'Record this walk-in sale for ${CashierAmounts.money(_cartTotal)}.',
      action: _checkingSaleOutcome
          ? 'Check sale'
          : offline
          ? 'Save draft'
          : 'Record sale',
    );
    if (!mounted) return;
    if (!confirmed) {
      setState(() => _confirmingSale = false);
      return;
    }
    int? saleId;
    OfflineOperation? saved;
    try {
      final request = _saleRequest ??= CreateWalkInSaleRequest(
        saleDate: CashierAmounts.businessDate(DateTime.now()),
        paymentAmount: paymentAmount / 100,
        submissionToken: newSubmissionToken(),
        items: [
          for (final item in _cartItems)
            SaleLineItemRequest(
              feedId: item.feed?.id,
              rawMaterialId: item.rawMaterialId,
              sellingOptionId: item.sellingOptionId,
              unit:
                  item.selectedUnit ??
                  (onlineOnly ? item.feed?.saleUnit : null),
              quotedLaborCharge: item.rawMaterialId == null
                  ? null
                  : item.labor / 100,
              quantity: item.quantity / 100,
              unitPrice: item.unitPrice / 100,
            ),
        ],
      );
      if (sync == null || onlineOnly) {
        saleId = await provider.createWalkInSale(request);
      } else {
        saved = await sync.submit(OfflineKind.sale, {
          ...request.toJson(),
          'offline_expectations': catalogExpectations(
            _cartItems.map((item) => catalogSnapshot(item.feed!)),
          ),
        });
        saleId = saved.serverId;
      }
    } catch (error) {
      if (mounted) {
        final status = error is ApiException ? error.statusCode : null;
        final uncertain = status == null || status == 408 || status >= 500;
        setState(() => _checkingSaleOutcome = uncertain);
        _showSaleMessage(
          provider.error ??
              (error is ApiException
                  ? error.message
                  : 'FeedTrack could not confirm this sale.'),
          uncertain: uncertain,
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _confirmingSale = false);
    }
    if (!mounted) return;
    if (saved?.errorCode == 'validation') {
      _showSaleMessage(saved?.error ?? 'Check the sale details and try again.');
      return;
    }
    setState(() {
      _saleRequest = null;
      _checkingSaleOutcome = false;
      _cartItems.clear();
      _cashReceivedController.clear();
    });
    if (saved != null && saved.status != OfflineStatus.synced) {
      await showLocalOperation(context, saved);
      return;
    }
    if (saleId == null) {
      _showSaleMessage('FeedTrack did not return a saved sale reference.');
      return;
    }
    _refreshAfterSale();
    await _openReceipt(saleId, newlyRecorded: true);
  }

  void _refreshAfterSale() {
    if (_currentTabIndex == 0 || _currentTabIndex == 3) {
      _openTab(_currentTabIndex, refresh: true);
    } else {
      _salesHistory = null;
    }
    context.read<DashboardProvider>().reloadCashierSummaryAfterAction();
    _refreshReport();
    final inventory = context.read<InventoryProvider>();
    inventory.reloadAlertsAfterAction();
    inventory.reloadInventoryAfterAction();
    context.read<FeedProvider>().reloadFeedsAfterAction();
  }

  void _showSaleMessage(String message, {bool uncertain = false}) =>
      feedTrackResult(
        context,
        title: uncertain ? 'Sale Not Yet Confirmed' : 'Sale Could Not Be Saved',
        message: message,
        success: false,
      );

  Future<void> _openReceipt(int saleId, {bool newlyRecorded = false}) async {
    if (_openingReceipt) return;
    _openingReceipt = true;
    try {
      final service = context.read<SaleProvider>().saleService;
      await showDialog<void>(
        context: context,
        builder: (_) => SaleReceiptLoader(
          saleId: saleId,
          newlyRecorded: newlyRecorded,
          load: () => service.getReceipt(saleId),
          download: () => service.downloadReceipt(saleId),
        ),
      );
    } finally {
      _openingReceipt = false;
    }
  }

  Future<void> _takeOrderPayment(OrderSummary order) async {
    if (_takingOrderPayment) return;
    _takingOrderPayment = true;
    try {
      await _showOrderPayment(order);
    } finally {
      _takingOrderPayment = false;
    }
  }

  Future<void> _showOrderPayment(OrderSummary order) async {
    if (context.read<OfflineSync?>()?.isOffline == true) {
      await feedTrackResult(
        context,
        title: 'Connection Required',
        message: 'Connect to FeedTrack to take payment for an existing customer order.',
        success: false,
      );
      return;
    }
    final provider = context.read<OrderProvider>();
    if (_openingReceipt || provider.actionStatus == LoadStatus.loading) return;
    final due = CashierAmounts.parse(order.totalAmount);
    if (due == null) {
      _showSaleMessage('The order total is unavailable. Refresh the order.');
      return;
    }
    final form = GlobalKey<FormState>();
    int? payment;
    final amount = await showDialog<int>(
      context: context,
      builder: (dialogContext) => FeedTrackDetailDialog(
        title: Text('Cash Payment · ${order.orderNumber}'),
        content: StatefulBuilder(
          builder: (context, update) => Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FeedTrackAmountRow(
                  'Total Amount Due',
                  CashierAmounts.money(due),
                  emphasized: true,
                ),
                const SizedBox(height: AppTheme.cardGap),
                TextFormField(
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Cash received',
                    errorMaxLines: 2,
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (value) =>
                      update(() => payment = CashierAmounts.parse(value)),
                  validator: (_) {
                    final cash = payment;
                    if (cash == null) {
                      return 'Enter cash with no more than two decimal places.';
                    }
                    return cash < due
                        ? 'Enter an amount that covers the order total.'
                        : null;
                  },
                ),
                if (payment case final cash? when cash >= due) ...[
                  const SizedBox(height: AppTheme.cardGap),
                  FeedTrackAmountRow(
                    'Expected Change',
                    CashierAmounts.money(cash - due),
                  ),
                ],
              ],
            ),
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
                Navigator.pop(dialogContext, payment);
              }
            },
            child: const Text('Complete sale'),
          ),
        ],
      ),
    );
    if (amount == null ||
        !mounted ||
        provider.actionStatus == LoadStatus.loading) {
      return;
    }
    final int saleId;
    try {
      final previous = _orderPayments[order.id];
      final request = CashierAmounts.parse(previous?.paymentAmount) == amount
          ? previous!
          : CompleteOrderSaleRequest(
              saleDate: CashierAmounts.businessDate(DateTime.now()),
              paymentAmount: amount / 100,
              submissionToken: newSubmissionToken(),
            );
      _orderPayments[order.id] = request;
      saleId = await provider.completeSale(orderId: order.id, request: request);
      _orderPayments.remove(order.id);
    } catch (_) {
      if (mounted) {
        _showSaleMessage(
          provider.actionError ?? 'Unable to complete order sale.',
        );
      }
      return;
    }
    if (!mounted) return;
    provider.reloadOrdersAfterAction();
    _refreshAfterSale();
    await _openReceipt(saleId, newlyRecorded: true);
  }

  Widget _buildCustomerOrdersView() {
    final provider = context.watch<OrderProvider>();
    final orders = _showDeliveries
        ? provider.orders
              .where((order) => order.canConfirmDelivery || order.isDelivered)
              .toList()
        : provider.orders;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Order Payments')),
            ButtonSegment(value: true, label: Text('Deliveries')),
          ],
          selected: {_showDeliveries},
          onSelectionChanged: (value) =>
              setState(() => _showDeliveries = value.single),
        ),
        const SizedBox(height: 8),
        if (provider.status == LoadStatus.loading && provider.orders.isEmpty)
          const Center(child: CircularProgressIndicator())
        else if (provider.status == LoadStatus.error)
          FeedTrackEmptyState(
            provider.error ?? 'Unable to load customer orders.',
            retry: provider.loadOrders,
          )
        else if (orders.isEmpty)
          FeedTrackEmptyState(
            _showDeliveries
                ? 'No paid orders for delivery.'
                : 'No customer orders.',
          ),
        for (final order in orders)
          FeedTrackRecordCard(
            title: order.orderNumber,
            subtitle: [
              order.customerName,
              ?order.orderDate,
              ?order.saleNumber,
              for (final item in order.items)
                '${item.feedName}: ${item.quantity.toStringAsFixed(2)} ${item.unit ?? ''}'
                    .trim(),
            ].join(' · '),
            value: feedTrackMoney(order.totalAmount),
            statuses: feedTrackOrderBadges(order),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => OrderDetailsScreen(
                  orderId: order.id,
                  service: provider.orderService,
                ),
              ),
            ),
            actions: [
              if (!_showDeliveries &&
                  order.orderStatus == 'approved' &&
                  order.paymentStatus == 'pending')
                TextButton(
                  onPressed: provider.actionStatus == LoadStatus.loading
                      ? null
                      : () => _takeOrderPayment(order),
                  child: const Text('Take payment'),
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildReportsView() {
    final provider = context.watch<DashboardProvider>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<Object>(
          isExpanded: true,
          key: ValueKey((_reportPeriod ?? _reportDays, _reportPickerRevision)),
          initialValue: _reportPeriod ?? _reportDays,
          decoration: const InputDecoration(labelText: 'Report Period'),
          items: [
            const DropdownMenuItem(value: 0, child: Text('All Time')),
            const DropdownMenuItem(value: 1, child: Text('Today')),
            const DropdownMenuItem(value: 7, child: Text('Last 7 days')),
            const DropdownMenuItem(value: 30, child: Text('Last 30 days')),
            for (final period in ReportPeriod.values)
              DropdownMenuItem(value: period, child: Text(period.label)),
          ],
          onChanged: (value) {
            if (value is int) _loadReport(value);
            if (value is ReportPeriod) _selectReport(value);
          },
        ),
        if (_reportPeriod case final period?)
          TextButton(
            onPressed: () => _selectReport(period),
            child: const Text('Change report dates'),
          ),
        const SizedBox(height: 12),
        FutureBuilder<DashboardSummary>(
          future: _salesReport,
          builder: (context, snapshot) {
            if (_hasReportRange &&
                snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (_hasReportRange && snapshot.hasError) {
              return FeedTrackEmptyState(
                snapshot.error.toString(),
                retry: _refreshReport,
              );
            }
            final summary = !_hasReportRange
                ? provider.cashierSummary
                : snapshot.data;
            if (summary == null) {
              return Column(
                children: [
                  _buildCashierSummary(),
                  if (!_hasReportRange) ...[
                    _buildHistoryHeader(),
                    _buildSalesHistory(),
                  ],
                ],
              );
            }
            final start = summary.periodStart;
            final end = summary.periodEnd ?? summary.businessDate;
            if (_hasReportRange && (start == null || end == null)) {
              return const FeedTrackEmptyState(
                'The report dates are unavailable.',
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_reportDays == 1)
                  DashboardSectionTitle('Daily Sales - $end'),
                if (_reportPeriod != null)
                  DashboardSectionTitle(
                    '${_reportPeriod!.label} · $start to $end',
                  ),
                _buildCashierSummary(report: summary),
                FeedTrackMetrics(
                  'Quantity Sold by Unit',
                  summary.salesUnits,
                  format: (value) => value.toStringAsFixed(2),
                ),
                FeedTrackMetrics(
                  'Recent Sales by Date',
                  summary.dailySales,
                  format: feedTrackMoney,
                ),
                FeedTrackMetrics(
                  'Revenue by feed category',
                  summary.salesCategories,
                  format: feedTrackMoney,
                ),
                FeedTrackMetrics(
                  _reportDays == 1
                      ? 'Sales by feed product'
                      : 'Top Products by Revenue',
                  summary.bestSellingProducts,
                  format: feedTrackMoney,
                ),
                _buildHistoryHeader(),
                _buildSalesHistory(
                  startDate: _hasReportRange ? start : null,
                  endDate: end,
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildHistoryHeader() => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      const Expanded(child: DashboardSectionTitle('Sales History')),
      IconButton(
        tooltip: 'Refresh sales',
        onPressed: () {
          _openTab(3, refresh: true);
          _refreshReport();
          context.read<DashboardProvider>().loadCashierSummary();
        },
        icon: const Icon(Icons.refresh),
      ),
    ],
  );

  void _loadReport(int days, {bool refresh = false}) {
    if (!refresh &&
        _reportPeriod == null &&
        days == _reportDays &&
        _salesReport != null) {
      return;
    }
    final service = context.read<DashboardProvider>().dashboardService;
    setState(() {
      _reportDays = days;
      _reportPeriod = null;
      _reportQuery = null;
      _salesReport = days == 0 ? null : service.getCashierReport(days);
    });
  }

  Future<void> _selectReport(ReportPeriod period) async {
    final query = await period.select(context);
    if (!mounted) return;
    setState(() {
      _reportPickerRevision++;
      if (query == null) return;
      _reportDays = 0;
      _reportPeriod = period;
      _reportQuery = query;
      _salesReport = context
          .read<DashboardProvider>()
          .dashboardService
          .getCashierPeriod(query);
    });
  }

  void _refreshReport() {
    if (_reportQuery case final query?) {
      setState(() {
        _salesReport = context
            .read<DashboardProvider>()
            .dashboardService
            .getCashierPeriod(query);
      });
    } else if (_reportDays > 0) {
      _loadReport(_reportDays, refresh: true);
    }
  }

  Widget _buildSalesHistory({
    int? limit,
    String? startDate,
    String? endDate,
  }) => FutureBuilder<List<SaleReceipt>>(
    future: _salesHistory,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting &&
          !snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        return FeedTrackEmptyState(
          snapshot.error is ApiException
              ? (snapshot.error as ApiException).message
              : 'Unable to load sales.',
          retry: () => _openTab(_currentTabIndex, refresh: true),
        );
      }
      final byId = {
        for (final sale in snapshot.data ?? const <SaleReceipt>[])
          if (startDate == null ||
              (sale.saleDate != null &&
                  sale.saleDate!.compareTo(startDate) >= 0 &&
                  endDate != null &&
                  sale.saleDate!.compareTo(endDate) <= 0))
            sale.id: sale,
      };
      final sales = byId.values;
      if (sales.isEmpty) return const FeedTrackEmptyState('No recorded sales.');
      final localizations = MaterialLocalizations.of(context);
      return Column(
        children: [
          for (final sale in (limit == null ? sales : sales.take(limit)))
            FeedTrackRecordCard(
              title: sale.number,
              subtitle: [
                sale.customer.isEmpty ? 'Customer unavailable' : sale.customer,
                ?sale.saleDate,
                ?sale.orderNumber,
                if (sale.recordedAt != null)
                  localizations.formatTimeOfDay(
                    TimeOfDay.fromDateTime(sale.recordedAt!.toLocal()),
                  ),
              ].join(' · '),
              value: feedTrackMoney(sale.total),
              statuses: [
                FeedTrackStatusBadge(
                  sale.payment >= sale.total ? 'paid' : 'pending',
                  label: 'Payment',
                ),
              ],
              onTap: () => _openReceipt(sale.id),
            ),
        ],
      );
    },
  );

  Widget _buildProfileView() {
    final user = context.watch<AuthProvider>().user;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(6)),
          ),
          elevation: 0,
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildProfileRow('FULL NAME', user?.name ?? 'Cashier'),
                const Divider(),
                _buildProfileRow('ROLE', 'Cashier'),
                const Divider(),
                _buildProfileRow('POS TERMINAL', 'Terminal #01'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        TextButton(
          onPressed: () async {
            await context.read<AuthProvider>().logout();
          },
          child: const Text(
            'Sign out',
            style: TextStyle(color: Colors.red, fontSize: 16),
          ),
        ),
      ],
    );
  }

  // --- Reusable UI Elements ---

  Widget _buildProfileRow(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Colors.grey,
            fontSize: 10,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final (title, content) = switch (_currentTabIndex) {
      1 => ('New Sale Transaction', _buildNewSaleView()),
      2 => ('Customer Orders', _buildCustomerOrdersView()),
      3 => ('Sales Reports', _buildReportsView()),
      4 => ('Profile', _buildProfileView()),
      _ => ('Home', _buildHomeView()),
    };
    final user = context.watch<AuthProvider>().user;
    final offline = context.watch<OfflineSync?>()?.isOffline == true;
    final refresh = switch (_currentTabIndex) {
      0 || 3 => _refreshSalesHistory,
      2 => context.read<OrderProvider>().loadOrders,
      _ => null,
    };
    final scroll = SingleChildScrollView(
      physics: refresh == null ? null : const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: content,
    );

    return Scaffold(
      backgroundColor: AppTheme.platinum,
      appBar: DashboardIdentityHeader(
        textScale: MediaQuery.textScalerOf(context).scale(16) / 16,
        identity: user?.name ?? 'Cashier',
        subtitle: 'FeedTrack Mill Operations',
      ),
      body: SafeArea(
        child: Column(
          children: [
            DashboardPageTitle(
              title: title,
              action: const DashboardSyncCenterAction(),
            ),
            OfflineSyncBanner(
              onSynchronized: _refreshAfterSale,
              onReconnect: _refreshAfterSale,
              visible: offline,
              showSyncAction: false,
            ),
            Expanded(
              child: refresh == null
                  ? scroll
                  : DashboardRefresh(
                      key: ValueKey(_currentTabIndex),
                      onRefresh: refresh,
                      child: scroll,
                    ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentTabIndex,
        type: BottomNavigationBarType.fixed,
        backgroundColor: AppTheme.blackForest,
        selectedItemColor: AppTheme.yellowGreen,
        unselectedItemColor: Colors.white70,
        onTap: _openTab,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_outlined),
            label: 'Home',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.receipt_long_outlined),
            label: 'Sales',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.shopping_cart_outlined),
            label: 'Orders',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.bar_chart_outlined),
            label: 'Reports',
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

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/dashboard_page_chrome.dart';
import '../../app/dashboard_refresh.dart';
import '../../app/feedtrack_ui.dart';
import '../../app/theme.dart';
import '../../models/production_lifecycle_capabilities.dart';

import '../../models/dashboard_summary.dart';
import '../../models/feed_product.dart';
import '../../models/inventory_item.dart';
import '../../models/load_status.dart';
import '../../models/order_summary.dart';
import '../../models/production_batch.dart';
import '../../models/report_period.dart';

import '../../offline/offline_sync.dart';
import '../../offline/offline_widgets.dart';
import '../../providers/auth_provider.dart';
import '../../providers/dashboard_provider.dart';
import '../../providers/feed_provider.dart';
import '../../providers/inventory_provider.dart';
import '../../providers/mobile_production_provider.dart';
import '../../providers/order_provider.dart';
import '../../providers/production_batch_provider.dart';
import '../../providers/production_offline_provider.dart';
import '../../widgets/production_offline_status_card.dart';

import '../orders/order_details.dart';
import 'inventory_preview.dart';
import 'production_batch_history.dart';
import 'production_entry_form.dart';
import 'production_feed_category.dart';
import 'production_lifecycle_workspace.dart';
import 'widgets/production_allocation_status.dart';

class ProductionDashboardScreen extends StatefulWidget {
  const ProductionDashboardScreen({super.key});

  @override
  State<ProductionDashboardScreen> createState() =>
      _ProductionDashboardScreenState();
}

class _ProductionDashboardScreenState extends State<ProductionDashboardScreen> {
  int _activeTabIndex = 1;
  bool _deliveriesOnly = false;
  final _inventorySearch = TextEditingController();
  String _inventoryType = 'raw_material';
  String _inventoryStatus = 'all';
  String? _feedCategory;
  int? _focusedInventoryId;
  bool _syncingHome = false;
  final _orderFlowBusy = ValueNotifier(false);
  bool _confirmingOrderAction = false;
  Future<void>? _refreshFlight;
  bool _refreshRequested = false;
  ReportPeriod? _reportPeriod;
  Map<String, String>? _reportQuery;
  Future<DashboardSummary>? _productionReport;
  OfflineConnection? _connectionNotice;
  Timer? _noticeTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      final batches = context.read<ProductionBatchProvider>();
      if (batches.historyStatus == LoadStatus.initial) batches.loadHistory();

      final feedProvider = context.read<FeedProvider>();
      if (feedProvider.status == LoadStatus.initial) {
        feedProvider.loadFeeds();
      }

      final inventoryProvider = context.read<InventoryProvider>();
      if (inventoryProvider.alertStatus == LoadStatus.initial) {
        inventoryProvider.loadCriticalAlerts();
      }
    });
  }

  void _openTab(int index, {bool deliveriesOnly = false}) {
    setState(() {
      _activeTabIndex = index;
      _deliveriesOnly = deliveriesOnly;
    });
    switch (index) {
      case 1:
        final production = context.read<MobileProductionProvider?>();

        if (production != null &&
            production.isAvailable &&
            !production.loading) {
          unawaited(production.refresh());
        }
      case 0 || 4:
        final dashboard = context.read<DashboardProvider>();
        if (dashboard.productionStatus == LoadStatus.initial ||
            dashboard.productionStatus == LoadStatus.error) {
          dashboard.loadProductionSummary();
        }
        _loadInventoryIfNeeded();
      case 2:
        final orders = context.read<OrderProvider>();
        if (orders.status == LoadStatus.initial ||
            orders.status == LoadStatus.error) {
          orders.loadOrders();
        }
      case 3:
        _loadInventoryIfNeeded();
    }
  }

  void _loadInventoryIfNeeded() {
    final inventory = context.read<InventoryProvider>();
    if (inventory.inventoryStatus == LoadStatus.initial ||
        inventory.inventoryStatus == LoadStatus.error) {
      inventory.loadInventory();
    }
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    _inventorySearch.dispose();
    _orderFlowBusy.dispose();
    super.dispose();
  }

  void _showConnectionNotice(OfflineConnection connection) {
    _noticeTimer?.cancel();
    setState(() => _connectionNotice = connection);
    _noticeTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _connectionNotice = null);
    });
  }

  Future<void> _syncNow(OfflineSync manager) async {
    final scope = manager.reads.scope;
    if (_syncingHome || scope == null) return;
    final generation = manager.reads.generation;
    setState(() => _syncingHome = true);
    final previouslySynced = {
      for (final op in manager.operations)
        if (op.status == OfflineStatus.synced) op.id,
    };
    String message;
    try {
      await manager.check(resetProbeFailures: true);
      final operations = manager.operations;
      final lifecycle = manager.lifecycle;
      if ((lifecycle?.review ?? 0) > 0 ||
          (lifecycle?.recoveryIssues ?? 0) > 0 ||
          operations.any((op) => op.status == OfflineStatus.requiresReview)) {
        message = 'Requires review. Open Sync Center for details.';
      } else if (manager.error != null ||
          lifecycle?.error != null ||
          (lifecycle?.failed ?? 0) > 0 ||
          operations.any((op) => op.status == OfflineStatus.failed)) {
        message = 'Sync failed. Open Sync Center for details.';
      } else if ((lifecycle?.remaining ?? 0) > 0 ||
          operations.any((op) => op.isQueued)) {
        message = 'Sync pending. Open Sync Center for details.';
      } else if (manager.connection != OfflineConnection.online) {
        message = 'Sync failed. Open Sync Center for details.';
      } else if (lifecycle?.inventoryPending == true) {
        message =
            'Production receipts are saved. The inventory refresh is pending.';
      } else if ((lifecycle?.newlyConfirmed ?? 0) > 0 ||
          operations.any((op) => !previouslySynced.contains(op.id))) {
        message = 'Sync completed';
      } else {
        message = 'No pending operations';
      }
    } catch (_) {
      message = 'Sync failed. Open Sync Center for details.';
    } finally {
      if (mounted) setState(() => _syncingHome = false);
    }
    if (!mounted ||
        manager.reads.scope != scope ||
        manager.reads.generation != generation) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'Sync Center',
            onPressed: () => showSyncCenter(context, manager),
          ),
        ),
      );
  }

  Future<void> _updateOrder(
    BuildContext detailContext,
    OrderSummary order,
    Future<void> Function() reload,
  ) async {
    final delivery = order.canConfirmDelivery;
    final provider = context.read<OrderProvider>();
    if (context.read<OfflineSync?>()?.isOffline == true) {
      await feedTrackResult(
        detailContext,
        title: 'Connection Required',
        message:
            'Connect to FeedTrack to approve an order or confirm a delivery.',
        success: false,
      );
      return;
    }
    if (_confirmingOrderAction || provider.actionStatus == LoadStatus.loading) {
      return;
    }
    final dashboard = context.read<DashboardProvider>();
    final action = delivery ? 'Confirm delivery' : 'Approve order';
    _confirmingOrderAction = true;
    try {
      final confirmed = await feedTrackConfirm(
        detailContext,
        title: action,
        message: delivery
            ? 'Confirm that ${order.orderNumber} was physically delivered.'
            : 'Approve ${order.orderNumber} for payment.',
        action: action,
      );
      if (!confirmed || !mounted || !detailContext.mounted) return;
      _orderFlowBusy.value = true;
      if (delivery) {
        await provider.confirmDelivery(order.id);
      } else {
        await provider.updateDeliveryStatus(orderId: order.id, completed: true);
      }
      unawaited(dashboard.reloadProductionSummaryAfterAction());
      await Future.wait([
        provider.reloadOrdersAfterAction(),
        if (detailContext.mounted) reload(),
      ]);
      if (mounted) _orderFlowBusy.value = false;
      if (detailContext.mounted) {
        await feedTrackResult(
          detailContext,
          title: delivery ? 'Delivery Recorded' : 'Order Approved',
          message: order.orderNumber,
        );
      }
    } catch (error) {
      if (mounted) _orderFlowBusy.value = false;
      if (detailContext.mounted) {
        await feedTrackResult(
          detailContext,
          title: 'Unable to Update Order',
          message: error.toString(),
          success: false,
        );
      }
    } finally {
      _confirmingOrderAction = false;
      if (mounted) _orderFlowBusy.value = false;
    }
  }

  Widget _buildHomeView() {
    final dashboard = context.watch<DashboardProvider>();
    final inventory = context.watch<InventoryProvider>();
    final summary = dashboard.productionSummary;
    final loading =
        dashboard.productionStatus == LoadStatus.initial ||
        dashboard.productionStatus == LoadStatus.loading;
    final unavailable = dashboard.productionStatus == LoadStatus.error;
    final incomplete = summary?.completedDeliveries == null;
    final offline = context.watch<OfflineSync?>()?.isOffline ?? false;
    final productionOffline = context.read<ProductionOfflineProvider?>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _homePair(
          _summaryCard(
            label: 'Production',
            caption: 'Feed produced',
            value: unavailable || summary == null
                ? null
                : _homeWeight(summary.feedProduced),
            tint: Color.alphaBlend(
              AppTheme.seaGreen.withValues(alpha: .12),
              AppTheme.white,
            ),
            icon: Icons.science_outlined,
            color: AppTheme.blackForest,
            loading: loading,
          ),
          _summaryCard(
            label: 'Deliveries',
            caption: 'Completed Deliveries',
            value: unavailable
                ? null
                : summary?.completedDeliveries?.toString(),
            tint: Color.alphaBlend(
              AppTheme.darkTeal.withValues(alpha: .10),
              AppTheme.white,
            ),
            icon: Icons.local_shipping_outlined,
            color: AppTheme.darkTeal,
            loading: loading,
          ),
        ),
        if (unavailable || (!loading && incomplete)) ...[
          const SizedBox(height: 8),
          FeedTrackEmptyState(
            dashboard.productionError ??
                (unavailable
                    ? 'Unable to load the production summary.'
                    : 'Some operations metrics are unavailable.'),
            retry: dashboard.loadProductionSummary,
          ),
        ],
        const SizedBox(height: 12),
        _homePair(
          _homeShortcut(
            'Production',
            Icons.science_outlined,
            () => _openTab(1),
          ),
          _homeShortcut(
            'Deliveries',
            Icons.local_shipping_outlined,
            () => _openTab(2, deliveriesOnly: true),
          ),
        ),
        const SizedBox(height: 12),
        if (productionOffline != null)
          ProductionOfflineStatusCard(
            provider: productionOffline,
            offline: offline,
          ),
        const ProductionAllocationStatus(),
        Row(
          children: [
            const Expanded(child: DashboardSectionTitle('Inventory')),
            TextButton(
              onPressed: () {
                _inventoryType = 'raw_material';
                _focusedInventoryId = null;
                _inventorySearch.clear();
                _inventoryStatus = 'all';
                _feedCategory = null;
                _openTab(3);
              },
              child: const Text('View All'),
            ),
          ],
        ),
        if (inventory.inventoryStatus == LoadStatus.initial ||
            inventory.inventoryStatus == LoadStatus.loading)
          const LinearProgressIndicator()
        else if (inventory.inventoryStatus == LoadStatus.error)
          FeedTrackEmptyState(
            inventory.inventoryError ?? 'Unable to load inventory.',
            retry: inventory.loadInventory,
          )
        else if (inventory.items.isEmpty)
          const FeedTrackEmptyState('No inventory records.')
        else
          for (final item in productionInventoryPreview(inventory.items))
            _buildInventoryPreviewRow(item),
        if (!loading && !unavailable && summary != null) ...[
          const SizedBox(height: 12),
          if (summary.productionToday case final day?) ...[
            _buildDailyProduction(day),
            const SizedBox(height: 8),
          ],
          FeedTrackKpiCard(
            label: 'Orders awaiting approval',
            value: summary.pendingOrders.toString(),
          ),
        ],
        const SizedBox(height: 12),
        const ProductionBatchPreview(),
      ],
    );
  }

  Widget _buildInventoryPreviewRow(InventoryItem item) {
    final category = switch (item.itemType) {
      'raw_material' => 'Raw Material',
      'feed_product' => 'Finished Feed',
      _ => item.category,
    };
    return Material(
      color: AppTheme.white,
      child: Column(
        children: [
          ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            title: Text(item.name),
            subtitle: Text(
              [
                ?category,
                if (item.status != null || item.hasReorderLevel)
                  item.displayStatus,
              ].join(' · '),
            ),
            trailing: Text(
              '${item.stockQuantity.toStringAsFixed(2)} ${item.unit ?? ''}'
                  .trim(),
              style: const TextStyle(
                color: AppTheme.darkTeal,
                fontWeight: FontWeight.w700,
              ),
            ),
            onTap: () => _openInventoryItem(item),
          ),
          const Divider(height: 1),
        ],
      ),
    );
  }

  String _homeWeight(double kg) {
    final [whole, ...fraction] = kg
        .toStringAsFixed(kg == kg.truncateToDouble() ? 0 : 2)
        .split('.');
    final grouped = MaterialLocalizations.of(context)
        .formatDecimal(int.parse(whole));
    return '$grouped${fraction.isEmpty ? '' : '.${fraction.single}'} kg';
  }

  Widget _homePair(Widget left, Widget right) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      if (constraints.maxWidth < 310 * scale) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppTheme.cardGap,
          children: [left, right],
        );
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppTheme.cardGap,
          children: [
            Expanded(child: left),
            Expanded(child: right),
          ],
        ),
      );
    },
  );

  Widget _homeShortcut(String label, IconData icon, VoidCallback onPressed) =>
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 54),
        child: FilledButton(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 54),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 21),
              const SizedBox(width: 7),
              Flexible(child: Text(label, textAlign: TextAlign.center)),
            ],
          ),
        ),
      );

  Widget _buildEntryView() {
    const lifecycleEnabled = ProductionLifecycleCapabilities.controlledRollout;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ProductionLifecycleWorkspace(),

        if (!lifecycleEnabled) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppTheme.seaGreen.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Text(
                  'Feed Category',
                  style: TextStyle(
                    color: AppTheme.blackForest,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(height: 8),
          const Text('Legacy production entry'),
          const SizedBox(height: 8),

          for (final category in ProductionFeedCategory.values)
            _FeedNavigationRow(
              title: category.label,
              asset: category.animal,
              onTap: () => _openFeedCategory(category),
            ),
        ],

        const SizedBox(height: 12),

        const ProductionBatchPreview(),
      ],
    );
  }

  void _openFeedCategory(ProductionFeedCategory category) {
    if (ProductionLifecycleCapabilities.controlledRollout) {
      return;
    }
    final feeds = context.read<FeedProvider>();
    final batches = context.read<ProductionBatchProvider>();
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ChangeNotifierProvider.value(
          value: feeds,
          child: _FeedCategoryPage(
            category: category,
            batches: batches,
            onRecorded: _refreshSyncedBatches,
          ),
        ),
      ),
    );
  }

  Widget _buildOrdersView() {
    final provider = context.watch<OrderProvider>();
    final orders = _deliveriesOnly
        ? provider.orders.where(
            (order) => order.canConfirmDelivery || order.isDelivered,
          )
        : provider.orders;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _offlineRecordsNotice(),
        if (provider.status == LoadStatus.loading && provider.orders.isEmpty)
          const Center(child: CircularProgressIndicator())
        else if (provider.status == LoadStatus.error)
          FeedTrackEmptyState(
            provider.error ?? 'Unable to load orders.',
            retry: provider.loadOrders,
          )
        else if (orders.isEmpty)
          FeedTrackEmptyState(
            _deliveriesOnly
                ? 'No applicable deliveries.'
                : 'No orders in the queue.',
          ),
        for (final order in orders)
          FeedTrackRecordCard(
            title: order.orderNumber,
            subtitle: [
              order.customerName,
              for (final item in order.items)
                '${item.feedName}: ${item.quantity.toStringAsFixed(2)} ${item.unit ?? ''}'
                    .trim(),
              if (order.orderDate != null) order.orderDate!,
            ].join('\n'),
            leading: const Icon(Icons.receipt_long_outlined),
            statuses: feedTrackOrderBadges(order),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (detailsContext) => OrderDetailsScreen(
                  orderId: order.id,
                  service: provider.orderService,
                  actions: (current, reload) => ListenableBuilder(
                    listenable: Listenable.merge([provider, _orderFlowBusy]),
                    builder: (detailContext, _) {
                      if (!current.canConfirmDelivery &&
                          current.orderStatus != 'pending') {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: FilledButton(
                          onPressed:
                              _orderFlowBusy.value ||
                                  provider.actionStatus == LoadStatus.loading
                              ? null
                              : () => _updateOrder(
                                  detailsContext,
                                  current,
                                  reload,
                                ),
                          child: _orderFlowBusy.value
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    semanticsLabel: 'Updating order',
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  current.canConfirmDelivery
                                      ? 'Confirm delivery'
                                      : 'Approve order',
                                ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _offlineRecordsNotice() {
    final offline = context.watch<OfflineSync?>()?.reads.offline == true;
    return offline
        ? const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('Offline · Records may be out of date.'),
          )
        : const SizedBox.shrink();
  }

  String _stockStatus(InventoryItem item) => switch (item.status) {
    'in_stock' || 'low_stock' || 'out_of_stock' => item.status!,
    _ when item.stockQuantity <= 0 => 'out_of_stock',
    _ when item.isCritical => 'low_stock',
    _ => 'in_stock',
  };

  Widget _buildInventoryView() {
    final inventory = context.watch<InventoryProvider>();
    final search = _inventorySearch.text.trim().toLowerCase();
    final finished = _inventoryType == 'feed_product';
    final categories =
        inventory.items
            .where((item) => item.itemType == 'feed_product')
            .map((item) => item.category?.trim())
            .nonNulls
            .where((category) => category.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    final category = categories.contains(_feedCategory) ? _feedCategory : null;
    final items = inventory.items.where(
      (item) =>
          item.itemType == _inventoryType &&
          (_focusedInventoryId == null || item.id == _focusedInventoryId) &&
          (_inventoryStatus == 'all' ||
              _stockStatus(item) == _inventoryStatus) &&
          (!finished ||
              category == null ||
              item.category?.trim() == category) &&
          (search.isEmpty ||
              [
                item.name,
                item.category,
                item.density,
                item.supplierName,
              ].nonNulls.any((value) => value.toLowerCase().contains(search))),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _inventorySearch,
          onChanged: (_) => setState(() => _focusedInventoryId = null),
          decoration: InputDecoration(
            labelText: 'Search inventory',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _inventorySearch.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear inventory search',
                    onPressed: () => setState(() {
                      _inventorySearch.clear();
                      _focusedInventoryId = null;
                    }),
                    icon: const Icon(Icons.clear),
                  ),
          ),
        ),
        const SizedBox(height: 10),
        SegmentedButton<String>(
          expandedInsets: EdgeInsets.zero,
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'raw_material', label: Text('Raw Materials')),
            ButtonSegment(value: 'feed_product', label: Text('Finished Feeds')),
          ],
          selected: {_inventoryType},
          onSelectionChanged: (selected) => setState(() {
            _inventoryType = selected.single;
            _focusedInventoryId = null;
          }),
          style: ButtonStyle(
            backgroundColor: WidgetStateProperty.resolveWith(
              (state) => state.contains(WidgetState.selected)
                  ? AppTheme.blackForest
                  : AppTheme.platinum,
            ),
            foregroundColor: WidgetStateProperty.resolveWith(
              (state) => state.contains(WidgetState.selected)
                  ? AppTheme.white
                  : AppTheme.blackForest,
            ),
            minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 8),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey(_inventoryStatus),
                initialValue: _inventoryStatus,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Stock Status'),
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('All Stock')),
                  DropdownMenuItem(value: 'in_stock', child: Text('In Stock')),
                  DropdownMenuItem(
                    value: 'low_stock',
                    child: Text('Low Stock'),
                  ),
                  DropdownMenuItem(
                    value: 'out_of_stock',
                    child: Text('Out of Stock'),
                  ),
                ],
                onChanged: (value) => setState(() {
                  _inventoryStatus = value ?? 'all';
                  _focusedInventoryId = null;
                }),
              ),
            ),
            if (finished && categories.isNotEmpty) ...[
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: ValueKey(category),
                  initialValue: category ?? '',
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Feed Category'),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('All Categories'),
                    ),
                    for (final name in categories)
                      DropdownMenuItem(
                        value: name,
                        child: Text(name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (value) => setState(() {
                    _feedCategory = value == '' ? null : value;
                    _focusedInventoryId = null;
                  }),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        _offlineRecordsNotice(),
        if (inventory.inventoryStatus == LoadStatus.error)
          FeedTrackEmptyState(
            inventory.inventoryError ?? 'Unable to load inventory.',
            retry: _refreshInventory,
          )
        else if (inventory.inventoryStatus == LoadStatus.loading &&
            inventory.items.isEmpty)
          const LinearProgressIndicator()
        else if (items.isEmpty)
          const FeedTrackEmptyState('No matching inventory records.'),
        for (final item in items)
          FeedTrackRecordCard(
            title: item.name,
            leading: Icon(
              finished ? Icons.inventory_2_outlined : Icons.grain,
              color: AppTheme.darkTeal,
            ),
            subtitle: [
              if (finished) ...[
                ?item.category,
                ?item.density,
              ] else
                ?item.supplierName,
              if (item.hasReorderLevel)
                'Reorder threshold ${item.reorderLevel.toStringAsFixed(2)} ${item.unit ?? ''}'
                    .trim(),
            ].join(' · '),
            value: '${item.stockQuantity.toStringAsFixed(2)} ${item.unit ?? ''}'
                .trim(),
            statuses: [FeedTrackStatusBadge(_stockStatus(item))],
            onTap: () => _openInventoryDetails(item),
          ),
      ],
    );
  }

  Future<void> _refreshInventory() {
    final inventory = context.read<InventoryProvider>();
    return Future.wait([
      inventory.loadInventory(),
      inventory.loadCriticalAlerts(),
    ]);
  }

  Future<void> _openInventoryDetails(InventoryItem item) => showDialog<void>(
    context: context,
    builder: (context) => FeedTrackDetailDialog(
      title: Text(item.name),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (item.category case final category?) Text(category),
          if (item.density case final density?) Text(density),
          if (item.supplierName case final supplier?)
            Text('Supplier: $supplier'),
          Text(
            'Current stock ${item.stockQuantity.toStringAsFixed(2)} ${item.unit ?? ''}',
          ),
          if (item.hasReorderLevel)
            Text(
              'Reorder threshold ${item.reorderLevel.toStringAsFixed(2)} ${item.unit ?? ''}',
            ),
          if (item.lastUpdated case final updated?) Text('Updated $updated'),
          const SizedBox(height: 8),
          FeedTrackStatusBadge(item.status ?? item.displayStatus),
        ],
      ),
    ),
  );

  Future<void> _showStockNotifications() async {
    final inventory = context.read<InventoryProvider>();
    final selected = await showModalBottomSheet<InventoryItem>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: 0.65,
          child: ListenableBuilder(
            listenable: inventory,
            builder: (context, _) => Column(
              children: [
                ListTile(
                  title: const Text('Stock Notifications'),
                  trailing: IconButton(
                    tooltip: 'Refresh stock notifications',
                    onPressed: inventory.loadCriticalAlerts,
                    icon: const Icon(Icons.refresh),
                  ),
                  leading: IconButton(
                    tooltip: 'Close notifications',
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ),
                if (inventory.alertStatus == LoadStatus.initial ||
                    inventory.alertStatus == LoadStatus.loading)
                  const Center(child: CircularProgressIndicator())
                else if (inventory.alertStatus == LoadStatus.error)
                  _buildInlineMessage(
                    inventory.alertError ??
                        'Unable to load stock notifications.',
                  )
                else if (inventory.criticalAlerts.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No stock notifications.'),
                  )
                else
                  Expanded(
                    child: ListView(
                      children: [
                        for (final item in inventory.criticalAlerts)
                          ListTile(
                            title: Text(item.name),
                            subtitle: Text(
                              [
                                '${item.stockQuantity.toStringAsFixed(2)} ${item.unit ?? ''} available',
                                if (item.hasReorderLevel)
                                  'Reorder threshold ${item.reorderLevel.toStringAsFixed(2)} ${item.unit ?? ''}',
                                item.displayStatus,
                              ].join(' · '),
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.of(sheetContext).pop(item),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || selected == null) return;
    _openInventoryItem(selected, lowStockOnly: true);
  }

  void _openInventoryItem(InventoryItem item, {bool lowStockOnly = false}) {
    _inventoryType = item.itemType == 'feed_product'
        ? 'feed_product'
        : 'raw_material';
    _focusedInventoryId = item.id;
    _inventorySearch.text = item.name;
    _inventoryStatus = lowStockOnly ? _stockStatus(item) : 'all';
    _feedCategory = null;
    _openTab(3);
  }

  Widget _buildReportsView() {
    final dashboardProvider = context.watch<DashboardProvider>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PopupMenuButton<Object>(
          tooltip: 'Report Period',
          position: PopupMenuPosition.under,
          onSelected: (value) =>
              _selectReport(value is ReportPeriod ? value : null),
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'all', child: Text('All Time')),
            for (final period in ReportPeriod.values)
              PopupMenuItem(value: period, child: Text(period.label)),
          ],
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Report Period'),
            subtitle: Text(_reportPeriod?.label ?? 'All Time'),
            trailing: const Icon(Icons.arrow_drop_down),
          ),
        ),
        FutureBuilder<DashboardSummary>(
          future: _productionReport,
          builder: (context, snapshot) {
            if (_reportPeriod == null) {
              return _buildReportSummary(dashboardProvider.productionSummary);
            }
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return FeedTrackEmptyState(
                snapshot.error.toString(),
                retry: _refreshProductionReport,
              );
            }
            return _buildReportSummary(snapshot.data);
          },
        ),
      ],
    );
  }

  Future<void> _selectReport(ReportPeriod? period) async {
    final query = await period?.select(context);
    if (!mounted || (period != null && query == null)) return;
    final service = context.read<DashboardProvider>().dashboardService;
    setState(() {
      _reportPeriod = period;
      _reportQuery = query;
      _productionReport = query == null
          ? null
          : service.getProductionPeriod(query);
    });
  }

  Future<void> _refreshProductionReport() async {
    if (_reportQuery case final query?) {
      final request = context
          .read<DashboardProvider>()
          .dashboardService
          .getProductionPeriod(query);
      setState(() => _productionReport = request);
      await request.then<void>((_) {}, onError: (Object _) {});
    } else {
      await context.read<DashboardProvider>().loadProductionSummary();
    }
  }

  Widget _buildReportSummary(DashboardSummary? summary) {
    final dashboardProvider = context.watch<DashboardProvider>();
    final inventory = context.watch<InventoryProvider>();
    final alerts = inventory.criticalAlerts.where(
      (item) => item.itemType == 'raw_material',
    );
    final usageByUnit = <String, double>{};
    for (final row in summary?.rawMaterialUsage ?? []) {
      final unit = row.unit?.trim();
      final quantity = double.tryParse(row.quantity);
      if (unit == null ||
          unit.isEmpty ||
          quantity == null ||
          !quantity.isFinite) {
        continue;
      }
      usageByUnit.update(
        unit,
        (total) => total + quantity,
        ifAbsent: () => quantity,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Production Summary',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
            IconButton(
              tooltip: 'Refresh production summary',
              onPressed: () {
                _refreshProductionReport();
                inventory.loadInventory();
                inventory.loadCriticalAlerts();
              },
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (_reportPeriod == null) _buildSummaryStatus(dashboardProvider),
        if (summary != null) ...[
          if (summary.periodStart != null && summary.periodEnd != null)
            Text('${summary.periodStart} to ${summary.periodEnd} (PHT)'),
          FeedTrackKpiGrid(
            values: [
              ('Produced', _weightLabel(summary.feedProduced)),
              ('Batches', summary.productionBatches.toString()),
              for (final total in usageByUnit.entries)
                (
                  'Materials consumed',
                  '${total.value.toStringAsFixed(2)} ${total.key}',
                ),
              if (summary.completedDeliveries case final count?)
                ('Completed Deliveries', count.toString()),
              if (inventory.alertStatus == LoadStatus.success ||
                  inventory.alertStatus == LoadStatus.empty)
                ('Low-Stock Materials', alerts.length.toString()),
            ],
          ),
          FeedTrackMetrics(
            'Production by Category',
            summary.productionCategories,
            format: _weightLabel,
          ),
          if ((_reportPeriod == null ? summary.productionToday : null)
              case final day?) ...[
            _buildDailyProduction(day),
            _buildMaterialUsage(
              'Daily Raw Material Usage',
              day.materialUsage,
              day.missingSnapshots,
            ),
          ],
          FeedTrackMetrics(
            _reportPeriod == null
                ? 'Production by Date · Last 14 Days'
                : 'Production by Date',
            summary.dailyProduction,
            format: _weightLabel,
          ),
          _buildMaterialUsage(
            'Recorded Raw Material Usage',
            summary.rawMaterialUsage,
            summary.missingMaterialSnapshots,
          ),
          _buildStockSummary(inventory),
          const Text(
            'Low-Stock Materials',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          if (inventory.alertStatus == LoadStatus.error)
            _buildInlineMessage('Unable to load inventory alerts.')
          else if (inventory.alertStatus == LoadStatus.loading)
            const Center(child: CircularProgressIndicator())
          else if (alerts.isEmpty)
            _buildInlineMessage('No low-stock materials.')
          else
            for (final item in alerts)
              FeedTrackRecordCard(
                title: item.name,
                value: '${item.stockQuantity} ${item.unit ?? ''}',
                statuses: [
                  FeedTrackStatusBadge(item.displayStatus.toLowerCase()),
                ],
              ),
        ],
      ],
    );
  }

  String _weightLabel(double kg) =>
      '${kg.toStringAsFixed(kg == kg.truncateToDouble() ? 0 : 2)} kg';

  Widget _buildDailyProduction(ProductionDaySummary day) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Daily Production (${day.date})',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      FeedTrackKpiGrid(
        values: [
          ('Daily Output', _weightLabel(day.kilograms)),
          ('Daily Batches', day.batches.toString()),
        ],
      ),
    ],
  );

  Widget _buildMaterialUsage(
    String title,
    List<ProductionMaterialUsage>? rows,
    int missingSnapshots,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      if (rows == null)
        _buildInlineMessage('Material usage summary unavailable.')
      else if (rows.isEmpty)
        _buildInlineMessage('No recorded material deductions.')
      else
        for (final row in rows)
          FeedTrackRecordCard(
            title: row.name ?? 'Material name unavailable',
            value: '${row.quantity} ${row.unit ?? ''}',
          ),
      if (missingSnapshots > 0)
        Text(
          'Material usage is missing for $missingSnapshots recorded batches.',
        ),
    ],
  );

  Widget _buildStockSummary(InventoryProvider inventory) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Inventory Snapshot',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const Text('Current stock · independent of report dates'),
      switch (inventory.inventoryStatus) {
        LoadStatus.initial ||
        LoadStatus.loading => const LinearProgressIndicator(),
        LoadStatus.error => FeedTrackEmptyState(
          inventory.inventoryError ?? 'Unable to load inventory.',
          retry: inventory.loadInventory,
        ),
        LoadStatus.empty => _buildInlineMessage('No inventory records.'),
        LoadStatus.success => FeedTrackKpiGrid(
          values: [
            (
              'Raw Material Records',
              inventory.items
                  .where((item) => item.itemType == 'raw_material')
                  .length
                  .toString(),
            ),
            (
              'Finished Feed Records',
              inventory.items
                  .where((item) => item.itemType == 'feed_product')
                  .length
                  .toString(),
            ),
          ],
        ),
      },
    ],
  );

  Widget _buildSummaryStatus(DashboardProvider provider) {
    return switch (provider.productionStatus) {
      LoadStatus.initial ||
      LoadStatus.loading => const Center(child: CircularProgressIndicator()),
      LoadStatus.error => _buildInlineMessage(
        provider.productionError ?? 'Unable to load the production summary.',
      ),
      _ => const SizedBox.shrink(),
    };
  }

  Widget _buildProfileView() {
    final user = context.watch<AuthProvider>().user;
    final sync = context.watch<OfflineSync?>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FeedTrackSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Full Name',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.darkTeal,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                user?.name ?? 'Production Staff',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.darkTeal,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Role',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.darkTeal,
                ),
              ),
              const SizedBox(height: 2),
              const Text(
                'Production Staff',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.darkTeal,
                ),
              ),
            ],
          ),
        ),
        if (sync != null && sync.reads.scope != null)
          TextButton.icon(
            onPressed: () => showSyncCenter(context, sync),
            icon: const Icon(Icons.sync),
            label: const Text('Sync Center'),
          ),
        const SizedBox(height: 20),
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: Colors.red,
            padding: const EdgeInsets.symmetric(vertical: 12),
          ),
          onPressed: () async {
            await context.read<AuthProvider>().logout();
          },
          child: const Text(
            'Sign out',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }

  // --- Helper Layout Widgets ---

  Future<void> _refreshSyncedBatches() {
    _refreshRequested = true;
    return _refreshFlight ??= Future<void>.microtask(_refreshProductionData)
        .whenComplete(() => _refreshFlight = null);
  }

  Future<void> _refreshProductionData() async {
    // A sync completed during a reconnect refresh needs a fresh, later read.
    while (mounted && _refreshRequested) {
      _refreshRequested = false;
      await Future.wait([
        context.read<FeedProvider>().reloadFeedsAfterAction(),
        context.read<ProductionBatchProvider>().reloadHistoryAfterAction(),
        context.read<InventoryProvider>().reloadInventoryAfterAction(),
        context.read<InventoryProvider>().reloadAlertsAfterAction(),
        context.read<DashboardProvider>().reloadProductionSummaryAfterAction(),
      ]);
    }
  }

  Widget _buildInlineMessage(String message) => FeedTrackEmptyState(message);

  Widget _summaryCard({
    required String label,
    required String caption,
    required String? value,
    required IconData icon,
    required Color tint,
    required Color color,
    required bool loading,
  }) => Material(
    key: ValueKey('production-home-$label'),
    color: tint,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Icon(icon, color: color, size: 27),
          const SizedBox(height: 7),
          Text(
            label,
            style: TextStyle(color: color, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 3),
          if (loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: LinearProgressIndicator(semanticsLabel: 'Loading metric'),
            )
          else
            Text(
              value ?? 'Unavailable',
              style: TextStyle(
                color: color,
                fontSize: value == null ? 14 : 24,
                fontWeight: FontWeight.w800,
              ),
            ),
          const SizedBox(height: 3),
          Text(caption, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    ),
  );

  Widget _buildConnectionNotice(OfflineConnection connection) {
    final online = connection == OfflineConnection.online;
    final foreground = online ? AppTheme.blackForest : const Color(0xFF703C00);
    return IgnorePointer(
      child: Semantics(
        liveRegion: true,
        child: Material(
          elevation: 2,
          color: online ? const Color(0xFFDDF3E8) : const Color(0xFFFFF1D7),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(
                  online ? Icons.check_circle : Icons.warning_amber_rounded,
                  color: online ? AppTheme.seaGreen : foreground,
                  size: 21,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    online
                        ? 'Connected to FeedTrack'
                        : connection == OfflineConnection.unavailable
                        ? 'FeedTrack is unavailable. Use Synchronize to retry.'
                        : 'You are offline. Some data may be outdated.',
                    style: TextStyle(
                      color: foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final alerts = context.watch<InventoryProvider>().criticalAlerts;
    final manager = context.watch<OfflineSync?>();
    final title = switch (_activeTabIndex) {
      0 => 'Home',
      1 => 'Production',
      2 => _deliveriesOnly ? 'Deliveries' : 'Orders',
      3 => 'Inventory',
      4 => 'Reports',
      _ => 'Profile',
    };
    final notice = _connectionNotice;
    final view = switch (_activeTabIndex) {
      0 => _buildHomeView(),
      1 => _buildEntryView(),
      2 => _buildOrdersView(),
      3 => _buildInventoryView(),
      4 => _buildReportsView(),
      _ => _buildProfileView(),
    };
    final Future<void> Function()? refresh = switch (_activeTabIndex) {
      1 => context.read<ProductionBatchProvider>().loadHistory,
      2 => context.read<OrderProvider>().loadOrders,
      3 => _refreshInventory,
      4 => () async {
        await Future.wait([
          _refreshProductionReport(),
          context.read<InventoryProvider>().loadCriticalAlerts(),
        ]);
      },
      _ => null,
    };
    final scroll = SingleChildScrollView(
      key: ValueKey(_activeTabIndex),
      physics: refresh == null ? null : const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: view,
    );

    return Scaffold(
      backgroundColor: AppTheme.platinum,
      appBar: DashboardIdentityHeader(
        textScale: MediaQuery.textScalerOf(context).scale(16) / 16,
        key: const ValueKey('production-header'),
        identity: 'Production Staff',
        subtitle: 'FeedTrack Mill Operations',
        avatar: const CircleAvatar(
          backgroundColor: Colors.white24,
          child: Icon(Icons.person, color: AppTheme.white),
        ),
        actions: [
          IconButton(
            tooltip: 'Stock Notifications',
            onPressed: _showStockNotifications,
            icon: Badge(
              isLabelVisible: alerts.isNotEmpty,
              label: Text('${alerts.length}'),
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SafeArea(
            top: false,
            bottom: false,
            child: DashboardPageTitle(
              title: title,
              action: IconButton(
                tooltip: _syncingHome ? 'Synchronizing' : 'Synchronize',
                color: AppTheme.blackForest,
                onPressed: manager?.reads.scope == null || _syncingHome
                    ? null
                    : () => _syncNow(manager!),
                icon: _syncingHome
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.sync),
              ),
            ),
          ),
          OfflineSyncBanner(
            visible: manager?.reads.offline == true,
            showSyncAction: false,
            onConnectionChanged: _showConnectionNotice,
            onSynchronized: _refreshSyncedBatches,
            onReconnect: _refreshSyncedBatches,
          ),
          Expanded(
            child: Container(
              key: const ValueKey('production-content'),
              color: AppTheme.platinum,
              child: SafeArea(
                top: false,
                bottom: false,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (refresh == null)
                      scroll
                    else
                      DashboardRefresh(
                        key: ValueKey(_activeTabIndex),
                        onRefresh: refresh,
                        child: scroll,
                      ),
                    if (notice != null)
                      Positioned(
                        top: 4,
                        left: 16,
                        right: 16,
                        child: _buildConnectionNotice(notice),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),

      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
        ),
        position: DecorationPosition.foreground,
        child: BottomNavigationBar(
          currentIndex: _activeTabIndex,
          onTap: _openTab,
          elevation: 0,
          iconSize: 22,
          selectedFontSize: 11,
          unselectedFontSize: 11,
          showUnselectedLabels: true,
          type: BottomNavigationBarType.fixed,
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.home_outlined),
              activeIcon: Icon(Icons.home),
              label: 'Home',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.science_outlined),
              activeIcon: Icon(Icons.science_outlined),
              label: 'Production',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.receipt_long_outlined),
              activeIcon: Icon(Icons.receipt_long),
              label: 'Orders',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.inventory_2_outlined),
              activeIcon: Icon(Icons.inventory_2),
              label: 'Inventory',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.bar_chart_outlined),
              activeIcon: Icon(Icons.bar_chart),
              label: 'Reports',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.person_outline),
              activeIcon: Icon(Icons.person),
              label: 'Profile',
            ),
          ],
        ),
      ),
    );
  }
}

class _FeedCategoryPage extends StatelessWidget {
  const _FeedCategoryPage({
    required this.category,
    required this.batches,
    required this.onRecorded,
  });

  final ProductionFeedCategory category;
  final ProductionBatchProvider batches;
  final Future<void> Function() onRecorded;

  Future<void> _enterProduction(BuildContext context, FeedProduct feed) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        isDismissible: false,
        enableDrag: false,
        builder: (sheetContext) => FractionallySizedBox(
          heightFactor: .88,
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                child: ProductionEntryForm(
                  feed: feed,
                  category: category.label,
                  batches: batches,
                  onRecorded: onRecorded,
                  onClose: () => Navigator.of(sheetContext).pop(),
                ),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FeedProvider>();
    final feeds = provider.feeds.where(category.includes).toList();
    return Scaffold(
      backgroundColor: AppTheme.platinum,
      appBar: AppBar(
        backgroundColor: AppTheme.platinum,
        foregroundColor: AppTheme.blackForest,
        title: Text(
          '${category.label} Feeds',
          style: const TextStyle(fontSize: 20),
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          children: [
            if (provider.status == LoadStatus.initial ||
                provider.status == LoadStatus.loading)
              const LinearProgressIndicator()
            else if (provider.status == LoadStatus.error)
              FeedTrackEmptyState(
                provider.error ?? 'Unable to load feed products.',
                retry: provider.loadFeeds,
              )
            else if (feeds.isEmpty)
              const FeedTrackEmptyState('No feed products in this category.')
            else
              for (final feed in feeds)
                _FeedNavigationRow(
                  title: feed.name,
                  asset: category.feed,
                  subtitle: feed.density,
                  onTap: () => _enterProduction(context, feed),
                ),
          ],
        ),
      ),
    );
  }
}

class _FeedNavigationRow extends StatelessWidget {
  const _FeedNavigationRow({
    required this.title,
    required this.asset,
    required this.onTap,
    this.subtitle,
  });

  final String title;
  final String asset;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => FeedTrackRecordCard(
    title: title,
    subtitle: subtitle,
    leading: Image.asset(
      asset,
      width: 36,
      height: 36,
      fit: BoxFit.contain,
      excludeFromSemantics: true,
    ),
    onTap: onTap,
  );
}

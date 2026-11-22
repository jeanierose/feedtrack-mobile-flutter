import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/feed_assets.dart';
import '../../app/theme.dart';
import '../../models/feed_formula.dart';
import '../../models/feed_product.dart';
import '../../models/inventory_item.dart';
import '../../models/load_status.dart';
import '../../models/order_summary.dart';
import '../../models/transaction_requests.dart';
import '../../providers/auth_provider.dart';
import '../../providers/dashboard_provider.dart';
import '../../providers/feed_provider.dart';
import '../../providers/inventory_provider.dart';
import '../../providers/order_provider.dart';
import '../../providers/production_batch_provider.dart';
import '../../services/feed_formula_service.dart';

class ProductionDashboardScreen extends StatefulWidget {
  const ProductionDashboardScreen({super.key});

  @override
  State<ProductionDashboardScreen> createState() =>
      _ProductionDashboardScreenState();
}

class _ProductionDashboardScreenState extends State<ProductionDashboardScreen> {
  int _activeTabIndex = 1; // Default to 'entry' tab index (1)

  // Dummy Batch Records
  final List<Map<String, dynamic>> _batchRecords = [
    {
      'id': 'BATCH-1',
      'feedName': 'Broiler Starter Feed',
      'quantity': 10,
      'unit': 'sacks',
      'totalKg': 500,
      'persisted': true,
      'formulationSource': 'api',
    },
    {
      'id': 'BATCH-2',
      'feedName': 'Swine Grower Pellets',
      'quantity': 250,
      'unit': 'kg',
      'totalKg': 250,
      'persisted': false,
      'formulationSource': 'fallback',
    },
  ];

  // --- Modal Controllers & State ---
  final _batchQuantityController = TextEditingController();
  String _batchUnit = 'kg';
  bool _isComputed = false;
  Map<String, dynamic>? _selectedFeedForBatch;
  bool _showLowStockOnly = false;
  final FeedFormulaService _formulaService = FeedFormulaService();

  String _selectedOrderStatus = 'Pending';
  Map<String, dynamic>? _selectedOrderForModal;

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

      final inventoryProvider = context.read<InventoryProvider>();
      if (inventoryProvider.alertStatus == LoadStatus.initial) {
        inventoryProvider.loadCriticalAlerts();
      }
      if (inventoryProvider.inventoryStatus == LoadStatus.initial) {
        inventoryProvider.loadInventory();
      }

      final dashboardProvider = context.read<DashboardProvider>();
      if (dashboardProvider.productionStatus == LoadStatus.initial) {
        dashboardProvider.loadProductionSummary();
      }
    });
  }

  @override
  void dispose() {
    _batchQuantityController.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _feedMaps(FeedProvider feedProvider) {
    if (feedProvider.status != LoadStatus.success) {
      return const [];
    }

    return feedProvider.feeds.map(_feedMap).toList(growable: false);
  }

  Map<String, dynamic> _feedMap(FeedProduct feed) {
    return {
      'id': feed.id.toString(),
      'name': feed.name,
      'category': feed.category ?? 'Other',
      'unit': feed.unit ?? 'kg',
      'price': feed.price ?? 0,
    };
  }

  List<Map<String, dynamic>> _orderMaps(OrderProvider orderProvider) {
    if (orderProvider.status != LoadStatus.success) {
      return const [];
    }

    return orderProvider.orders.map(_orderMap).toList(growable: false);
  }

  Map<String, dynamic> _orderMap(OrderSummary order) {
    final firstItem = order.items.isEmpty ? null : order.items.first;

    return {
      'id': order.id.toString(),
      'orderNumber': order.orderNumber.isEmpty
          ? '#${order.id}'
          : order.orderNumber,
      'customerName': order.customerName,
      'feedName': firstItem?.feedName ?? 'Feed order',
      'quantity': firstItem?.quantity ?? 0,
      'unit': 'sacks',
      'status': _displayOrderStatus(order.orderStatus),
    };
  }

  String _displayOrderStatus(String status) {
    return switch (status) {
      'approved' => 'Pending',
      'completed' => 'Delivered',
      '' => 'Pending',
      _ => status[0].toUpperCase() + status.substring(1),
    };
  }

  void _openBatchModal(Map<String, dynamic> feed) {
    setState(() {
      _selectedFeedForBatch = feed;
      _batchQuantityController.clear();
      _batchUnit = 'kg';
      _isComputed = false;
    });

    final formulaFuture = _formulaService.getFormula(
      int.parse(feed['id'].toString()),
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setModalState) {
            final double totalKg = _batchUnit == 'sacks'
                ? (double.tryParse(_batchQuantityController.text) ?? 0) * 50
                : (double.tryParse(_batchQuantityController.text) ?? 0);

            return Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Production Batch',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF212121),
                      ),
                    ),
                    Text(
                      _selectedFeedForBatch?['name'] ?? '',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF757575),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _batchQuantityController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Quantity',
                        hintText: '0',
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 14,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _batchUnit,
                      decoration: const InputDecoration(
                        labelText: 'Unit',
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 14,
                        ),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'kg', child: Text('kg')),
                        DropdownMenuItem(value: 'sacks', child: Text('sacks')),
                      ],
                      onChanged: (val) {
                        setModalState(() {
                          _batchUnit = val ?? 'kg';
                        });
                      },
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1B5E20),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: () {
                        setModalState(() {
                          _isComputed = true;
                        });
                      },
                      child: const Text('Compute raw materials'),
                    ),
                    if (_isComputed && totalKg > 0) ...[
                      const SizedBox(height: 16),
                      FutureBuilder<FeedFormula>(
                        future: formulaFuture,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState ==
                              ConnectionState.waiting) {
                            return const Center(
                              child: Padding(
                                padding: EdgeInsets.all(16),
                                child: CircularProgressIndicator(),
                              ),
                            );
                          }

                          if (snapshot.hasError || !snapshot.hasData) {
                            return _buildInlineMessage(
                              'Unable to load this feed formulation.',
                            );
                          }

                          return _buildFormulaPreview(snapshot.data!, totalKg);
                        },
                      ),
                    ],
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text(
                            'Close',
                            style: TextStyle(color: Color(0xFF757575)),
                          ),
                        ),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF1B5E20),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: _isComputed
                              ? () async {
                                  final quantity =
                                      double.tryParse(
                                        _batchQuantityController.text,
                                      ) ??
                                      0;
                                  final request = ProductionBatchRequest(
                                    feedId: int.parse(feed['id'].toString()),
                                    batchDate: DateTime.now(),
                                    quantity: quantity,
                                    unit: _batchUnit == 'sacks'
                                        ? ProductionBatchUnit.sacks
                                        : ProductionBatchUnit.kilograms,
                                  );
                                  final batchProvider = this.context
                                      .read<ProductionBatchProvider>();
                                  final dashboardProvider = this.context
                                      .read<DashboardProvider>();
                                  final inventoryProvider = this.context
                                      .read<InventoryProvider>();
                                  final navigator = Navigator.of(context);
                                  final messenger = ScaffoldMessenger.of(
                                    this.context,
                                  );

                                  try {
                                    final formula = await formulaFuture;
                                    final shortage = _formulaShortage(
                                      formula,
                                      totalKg,
                                    );
                                    if (shortage != null) {
                                      messenger.showSnackBar(
                                        SnackBar(content: Text(shortage)),
                                      );
                                      return;
                                    }

                                    final batchId = await batchProvider
                                        .createBatch(request);
                                    await dashboardProvider
                                        .loadProductionSummary();
                                    await inventoryProvider
                                        .loadCriticalAlerts();
                                    if (!mounted) return;
                                    setState(() {
                                      _batchRecords.insert(0, {
                                        'id': 'BATCH-$batchId',
                                        'feedName':
                                            _selectedFeedForBatch!['name'],
                                        'quantity': quantity,
                                        'unit': _batchUnit,
                                        'totalKg': totalKg,
                                        'persisted': true,
                                        'formulationSource': 'api',
                                      });
                                    });
                                    navigator.pop();
                                  } catch (_) {
                                    if (!mounted) return;
                                    messenger.showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          batchProvider.error ?? 'Unable to save production batch.',
                                        ),
                                      ),
                                    );
                                  }
                                }
                              : null,
                          child: const Text('Confirm and save'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _openOrderModal(Map<String, dynamic> order) {
    setState(() {
      _selectedOrderForModal = order;
      _selectedOrderStatus = order['status'];
    });

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setModalState) {
            const statusOptions = [
              'Pending',
              'Preparing',
              'Ready for Dispatch',
              'Delivered',
              'Cancelled',
            ];

            return Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Update Delivery Status',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF212121),
                    ),
                  ),
                  Text(
                    _selectedOrderForModal?['orderNumber'] ?? '',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF757575),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: statusOptions.map((status) {
                      final isActive = _selectedOrderStatus == status;
                      return ChoiceChip(
                        label: Text(status),
                        selected: isActive,
                        selectedColor: const Color(0xFF1B5E20),
                        labelStyle: TextStyle(
                          color: isActive
                              ? Colors.white
                              : const Color(0xFF1B5E20),
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                        onSelected: (selected) {
                          if (selected) {
                            setModalState(() {
                              _selectedOrderStatus = status;
                            });
                          }
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text(
                          'Close',
                          style: TextStyle(color: Color(0xFF757575)),
                        ),
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF1B5E20),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () async {
                          final completed =
                              _selectedOrderStatus == 'Delivered' ||
                              _selectedOrderStatus == 'Completed';
                          final orderProvider = this.context
                              .read<OrderProvider>();
                          final navigator = Navigator.of(context);
                          final messenger = ScaffoldMessenger.of(this.context);

                          try {
                            await orderProvider.updateDeliveryStatus(
                              orderId: int.parse(order['id'].toString()),
                              completed: completed,
                            );
                            await orderProvider.loadOrders();
                            if (!mounted) return;
                            setState(() {
                              order['status'] = completed
                                  ? 'Delivered'
                                  : 'Pending';
                            });
                            navigator.pop();
                          } catch (_) {
                            if (!mounted) return;
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  orderProvider.actionError ??
                                      'Unable to update delivery status.',
                                ),
                              ),
                            );
                          }
                        },
                        child: const Text('Save status'),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  String? _formulaShortage(FeedFormula formula, double totalKg) {
    for (final item in formula.items) {
      final required = item.requiredQuantityFor(
        totalKg,
        baseQuantity: formula.baseQuantity,
      );
      if (required > item.currentStock) {
        return 'Insufficient ${item.materialName}. Required ${required.toStringAsFixed(1)} ${item.unit ?? 'kg'}, available ${item.currentStock.toStringAsFixed(1)} ${item.unit ?? 'kg'}.';
      }
    }

    return null;
  }

  Widget _buildFormulaPreview(FeedFormula formula, double totalKg) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.mutedSurface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.yellowGreen.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Formula for ${formula.feedName}',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w900,
              color: AppTheme.darkTeal,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Total production: ${totalKg.toStringAsFixed(0)} kg',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppTheme.darkTeal,
            ),
          ),
          const SizedBox(height: 10),
          ...formula.items.map((item) {
            final required = item.requiredQuantityFor(
              totalKg,
              baseQuantity: formula.baseQuantity,
            );
            final isShort = required > item.currentStock;

            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      item.materialName,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(
                    '${required.toStringAsFixed(1)} ${item.unit ?? 'kg'}',
                    style: TextStyle(
                      color: isShort ? Colors.red.shade700 : AppTheme.seaGreen,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  // --- Views ---

  Widget _buildHomeView() {
    final dashboardProvider = context.watch<DashboardProvider>();
    final orderProvider = context.watch<OrderProvider>();
    final inventoryProvider = context.watch<InventoryProvider>();
    final summary = dashboardProvider.productionSummary;
    final totalProduced =
        summary?.feedProduced ??
        _batchRecords.fold<double>(
          0,
          (sum, item) => sum + ((item['totalKg'] as num).toDouble()),
        );
    final orderCount =
        summary?.pendingOrders ?? _orderMaps(orderProvider).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Daily Operations Summary',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            color: Color(0xFF212121),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildSummaryCard(
                'Feed Produced',
                '${totalProduced.toStringAsFixed(0)} kg',
                const Color(0xFF1B5E20),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildSummaryCard(
                'Orders',
                '$orderCount',
                const Color(0xFF0288D1),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        const Text(
          'Operational Tasks',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            color: Color(0xFF212121),
          ),
        ),
        const SizedBox(height: 12),
        _buildActionCard(
          icon: Icons.science_outlined,
          title: 'Production',
          onTap: () => setState(() => _activeTabIndex = 1),
        ),
        const SizedBox(height: 10),
        _buildActionCard(
          icon: Icons.alt_route_outlined,
          title: 'Deliveries',
          onTap: () => setState(() => _activeTabIndex = 2),
        ),
        const SizedBox(height: 20),
        const Text(
          'Critical Inventory Alerts',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            color: Color(0xFF212121),
          ),
        ),
        const SizedBox(height: 12),
        _buildCriticalAlerts(inventoryProvider),
      ],
    );
  }

  Widget _buildEntryView() {
    final feedProvider = context.watch<FeedProvider>();
    final feeds = _feedMaps(feedProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Production Batch',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            color: Color(0xFF212121),
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Select a feed product, enter the batch quantity, and compute the raw materials needed from its formulation.',
          style: TextStyle(fontSize: 13, color: Color(0xFF757575), height: 1.4),
        ),
        const SizedBox(height: 16),
        if (feedProvider.status == LoadStatus.loading)
          const Center(child: CircularProgressIndicator())
        else if (feedProvider.status == LoadStatus.error)
          _buildInlineMessage(feedProvider.error ?? 'Unable to load feeds.')
        else if (feeds.isEmpty)
          _buildInlineMessage('No feed products available.')
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 0.9,
            ),
            itemCount: feeds.length,
            itemBuilder: (context, index) {
              final feed = feeds[index];
              return InkWell(
                onTap: () => _openBatchModal(feed),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE0E0E0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF5F5F5),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Image.asset(
                            FeedAssets.animalForCategory(feed['category']),
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        feed['name'],
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF212121),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        feed['category'].toString().toUpperCase(),
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF757575),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'PHP ${(feed['price'] as num).toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF1B5E20),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        const SizedBox(height: 24),
        const Text(
          'Recent Production Batches',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            color: Color(0xFF212121),
          ),
        ),
        const SizedBox(height: 12),
        ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _batchRecords.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final record = _batchRecords[index];
            return Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE0E0E0)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        record['feedName'],
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF212121),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${record['quantity']} ${record['unit']} | Total ${record['totalKg']} kg',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF757575),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    record['persisted'] ? 'SAVED' : 'PENDING',
                    style: const TextStyle(
                      color: Color(0xFF1B5E20),
                      fontWeight: FontWeight.w800,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildOrdersView() {
    final orderProvider = context.watch<OrderProvider>();
    final orders = _orderMaps(orderProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Orders Queue',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            color: Color(0xFF212121),
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Orders loaded from the FeedTrack delivery queue.',
          style: TextStyle(fontSize: 13, color: Color(0xFF757575)),
        ),
        const SizedBox(height: 16),
        if (orderProvider.status == LoadStatus.loading)
          const Center(child: CircularProgressIndicator())
        else if (orderProvider.status == LoadStatus.error)
          _buildInlineMessage(orderProvider.error ?? 'Unable to load orders.')
        else if (orders.isEmpty)
          _buildInlineMessage('No orders in the queue.')
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: orders.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final order = orders[index];
              return InkWell(
                onTap: () => _openOrderModal(order),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE0E0E0)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              order['orderNumber'],
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFF212121),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              order['customerName'],
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF757575),
                              ),
                            ),
                            Text(
                              '${order['feedName']} | ${order['quantity']} ${order['unit']}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF757575),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Row(
                        children: [
                          Text(
                            order['status'].toString().toUpperCase(),
                            style: const TextStyle(
                              color: Color(0xFF1B5E20),
                              fontWeight: FontWeight.w800,
                              fontSize: 11,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.chevron_right,
                            color: Color(0xFF757575),
                            size: 18,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildInventoryView() {
    final inventoryProvider = context.watch<InventoryProvider>();
    final items = _showLowStockOnly
        ? inventoryProvider.items.where((item) => item.isCritical).toList()
        : inventoryProvider.items;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Inventory Records',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            color: Color(0xFF212121),
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Review raw-material and finished-feed inventory from Laravel.',
          style: TextStyle(fontSize: 13, color: Color(0xFF757575)),
        ),
        const SizedBox(height: 12),
        FilterChip(
          label: const Text('Low stock only'),
          selected: _showLowStockOnly,
          selectedColor: AppTheme.yellowGreen.withValues(alpha: 0.35),
          checkmarkColor: AppTheme.blackForest,
          onSelected: (selected) {
            setState(() => _showLowStockOnly = selected);
          },
        ),
        const SizedBox(height: 12),
        if (inventoryProvider.inventoryStatus == LoadStatus.loading)
          const Center(child: CircularProgressIndicator())
        else if (inventoryProvider.inventoryStatus == LoadStatus.error)
          _buildInlineMessage(
            inventoryProvider.inventoryError ?? 'Unable to load inventory.',
          )
        else if (items.isEmpty)
          _buildInlineMessage(
            _showLowStockOnly
                ? 'No low-stock inventory records.'
                : 'No inventory records available.',
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final item = items[index];
              final accent = item.isCritical
                  ? Colors.red.shade700
                  : AppTheme.seaGreen;

              return Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE0E0E0)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF212121),
                            ),
                          ),
                          Text(
                            '${item.stockQuantity.toStringAsFixed(2)} ${item.unit ?? ''} | Reorder ${item.reorderLevel.toStringAsFixed(2)}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF757575),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      item.displayStatus,
                      style: TextStyle(
                        color: accent,
                        fontWeight: FontWeight.w900,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildReportsView() {
    final dashboardProvider = context.watch<DashboardProvider>();
    final summary = dashboardProvider.productionSummary;
    final totalProduced =
        summary?.feedProduced ??
        _batchRecords.fold<double>(
          0,
          (sum, item) => sum + ((item['totalKg'] as num).toDouble()),
        );
    final batchCount = summary?.productionBatches ?? _batchRecords.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Production Summary',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            color: Color(0xFF212121),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildSummaryCard(
                'Batches',
                '$batchCount',
                const Color(0xFF1B5E20),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildSummaryCard(
                'Produced',
                '${totalProduced.toStringAsFixed(0)} kg',
                const Color(0xFF0288D1),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildProfileView() {
    final user = context.watch<AuthProvider>().user;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Production Profile',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            color: Color(0xFF212121),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE0E0E0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'FULL NAME',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF1B5E20),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                user?.name ?? 'Production Staff',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF212121),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'ROLE',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF1B5E20),
                ),
              ),
              const SizedBox(height: 2),
              const Text(
                'Production Staff',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF212121),
                ),
              ),
            ],
          ),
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

  Widget _buildCriticalAlerts(InventoryProvider inventoryProvider) {
    if (inventoryProvider.alertStatus == LoadStatus.loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (inventoryProvider.alertStatus == LoadStatus.error) {
      return _buildInlineMessage(
        inventoryProvider.alertError ?? 'Unable to load inventory alerts.',
      );
    }

    if (inventoryProvider.criticalAlerts.isEmpty) {
      return _buildInlineMessage('No critical inventory alerts.');
    }

    return Column(
      children: inventoryProvider.criticalAlerts
          .take(3)
          .map(_buildCriticalAlertCard)
          .toList(growable: false),
    );
  }

  Widget _buildCriticalAlertCard(InventoryItem item) {
    final accentColor = item.status == 'out_of_stock'
        ? Colors.red
        : Colors.orange;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          left: BorderSide(color: accentColor, width: 4),
          top: const BorderSide(color: Color(0xFFE0E0E0)),
          right: const BorderSide(color: Color(0xFFE0E0E0)),
          bottom: const BorderSide(color: Color(0xFFE0E0E0)),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF212121),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Current stock: ${item.stockQuantity.toStringAsFixed(2)} ${item.unit ?? ''}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF757575),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            item.displayStatus,
            style: TextStyle(
              color: accentColor,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInlineMessage(String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE0E0E0)),
      ),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Color(0xFF757575),
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _buildSummaryCard(String title, String value, Color accentColor) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE0E0E0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF757575),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: accentColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionCard({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE0E0E0)),
        ),
        child: Row(
          children: [
            Icon(icon, color: const Color(0xFF1B5E20), size: 24),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF212121),
                ),
              ),
            ),
            const Icon(Icons.chevron_right, color: Color(0xFF757575)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final views = [
      _buildHomeView(),
      _buildEntryView(),
      _buildOrdersView(),
      _buildInventoryView(),
      _buildReportsView(),
      _buildProfileView(),
    ];

    return Scaffold(
      backgroundColor: AppTheme.blackForest,
      body: SafeArea(
        child: Column(
          children: [
            // Header User Card
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              color: AppTheme.blackForest,
              child: Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: Colors.white24,
                    child: Icon(Icons.person, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Production Staff',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'FeedTrack Mill Operations',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Main Stage Sheet
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: const BoxDecoration(
                  color: AppTheme.platinum,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: views[_activeTabIndex],
                ),
              ),
            ),
          ],
        ),
      ),

      // Bottom Navigation Bar
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _activeTabIndex,
        onTap: (index) => setState(() => _activeTabIndex = index),
        selectedItemColor: AppTheme.seaGreen,
        unselectedItemColor: const Color(0xFF757575),
        showUnselectedLabels: true,
        type: BottomNavigationBarType.fixed,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_outlined),
            activeIcon: Icon(Icons.home),
            label: 'Home',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.edit_note_outlined),
            activeIcon: Icon(Icons.edit_note),
            label: 'Entry',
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
    );
  }
}

import 'package:flutter/material.dart';

class ProductionDashboardScreen extends StatefulWidget {
  const ProductionDashboardScreen({super.key});

  @override
  State<ProductionDashboardScreen> createState() =>
      _ProductionDashboardScreenState();
}

class _ProductionDashboardScreenState
    extends State<ProductionDashboardScreen> {
  int _activeTabIndex = 1; // Default to 'entry' tab index (1)

  // Dummy Feed Items for Batch Entry
  final List<Map<String, dynamic>> _feeds = [
    {
      'id': '1',
      'name': 'Broiler Starter Feed',
      'category': 'Poultry',
      'unit': 'kg',
      'price': 1250.00,
    },
    {
      'id': '2',
      'name': 'Swine Grower Pellets',
      'category': 'Swine',
      'unit': 'sacks',
      'price': 1480.00,
    },
    {
      'id': '3',
      'name': 'Layer Concentrate',
      'category': 'Poultry',
      'unit': 'kg',
      'price': 1100.00,
    },
    {
      'id': '4',
      'name': 'Cattle Fattening Feed',
      'category': 'Ruminant',
      'unit': 'sacks',
      'price': 1350.00,
    },
  ];

  // Dummy Orders List
  final List<Map<String, dynamic>> _orders = [
    {
      'id': 'ORD-101',
      'orderNumber': 'PO-2026-001',
      'customerName': 'AgriFarm Co.',
      'feedName': 'Broiler Starter Feed',
      'quantity': 20,
      'unit': 'sacks',
      'status': 'Pending',
    },
    {
      'id': 'ORD-102',
      'orderNumber': 'PO-2026-002',
      'customerName': 'San Jose Livestock',
      'feedName': 'Swine Grower Pellets',
      'quantity': 500,
      'unit': 'kg',
      'status': 'Preparing',
    },
    {
      'id': 'ORD-103',
      'orderNumber': 'PO-2026-003',
      'customerName': 'Green Valley Feeds',
      'feedName': 'Layer Concentrate',
      'quantity': 15,
      'unit': 'sacks',
      'status': 'Ready for Dispatch',
    },
  ];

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

  String _selectedOrderStatus = 'Pending';
  Map<String, dynamic>? _selectedOrderForModal;

  @override
  void dispose() {
    _batchQuantityController.dispose();
    super.dispose();
  }

  void _openBatchModal(Map<String, dynamic> feed) {
    setState(() {
      _selectedFeedForBatch = feed;
      _batchQuantityController.clear();
      _batchUnit = 'kg';
      _isComputed = false;
    });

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
                            horizontal: 12, vertical: 14),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _batchUnit,
                      decoration: const InputDecoration(
                        labelText: 'Unit',
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(
                            horizontal: 12, vertical: 14),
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
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF5F5F5),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFE0E0E0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Total production: ${totalKg.toStringAsFixed(0)} kg',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF212121),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Yellow Corn',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w700)),
                                Text(
                                    '${(totalKg * 0.55).toStringAsFixed(1)} kg',
                                    style: const TextStyle(
                                        color: Color(0xFF1B5E20),
                                        fontWeight: FontWeight.w800)),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Soybean Meal',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w700)),
                                Text(
                                    '${(totalKg * 0.30).toStringAsFixed(1)} kg',
                                    style: const TextStyle(
                                        color: Color(0xFF1B5E20),
                                        fontWeight: FontWeight.w800)),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Close',
                              style: TextStyle(color: Color(0xFF757575))),
                        ),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF1B5E20),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: _isComputed
                              ? () {
                                  setState(() {
                                    _batchRecords.insert(0, {
                                      'id':
                                          'BATCH-${_batchRecords.length + 1}',
                                      'feedName':
                                          _selectedFeedForBatch!['name'],
                                      'quantity': double.tryParse(
                                              _batchQuantityController.text) ??
                                          0,
                                      'unit': _batchUnit,
                                      'totalKg': totalKg,
                                      'persisted': true,
                                      'formulationSource': 'api',
                                    });
                                  });
                                  Navigator.pop(context);
                                }
                              : null,
                          child: const Text('Confirm and save'),
                        ),
                      ],
                    )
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
              'Cancelled'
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
                          color: isActive ? Colors.white : const Color(0xFF1B5E20),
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
                        child: const Text('Close',
                            style: TextStyle(color: Color(0xFF757575))),
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF1B5E20),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () {
                          setState(() {
                            order['status'] = _selectedOrderStatus;
                          });
                          Navigator.pop(context);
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

  // --- Views ---

  Widget _buildHomeView() {
    final double totalProduced =
        _batchRecords.fold(0, (sum, item) => sum + (item['totalKg'] as double));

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
                '${_orders.length}',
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
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: const Border(
              left: BorderSide(color: Colors.red, width: 4),
              top: BorderSide(color: Color(0xFFE0E0E0)),
              right: BorderSide(color: Color(0xFFE0E0E0)),
              bottom: BorderSide(color: Color(0xFFE0E0E0)),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: const [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Yellow Corn Kernel',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF212121)),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Current stock: 8 sacks',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF757575)),
                  ),
                ],
              ),
              Text(
                'CRITICAL',
                style: TextStyle(
                  color: Colors.red,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              )
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEntryView() {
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
          style: TextStyle(
            fontSize: 13,
            color: Color(0xFF757575),
            height: 1.4,
          ),
        ),
        const SizedBox(height: 16),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: 0.9,
          ),
          itemCount: _feeds.length,
          itemBuilder: (context, index) {
            final feed = _feeds[index];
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
                      child: const Icon(
                        Icons.grass,
                        color: Color(0xFF1B5E20),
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
                      'PHP ${feed['price'].toStringAsFixed(2)}',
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
          style: TextStyle(
            fontSize: 13,
            color: Color(0xFF757575),
          ),
        ),
        const SizedBox(height: 16),
        ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _orders.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final order = _orders[index];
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

  Widget _buildReportsView() {
    final double totalProduced =
        _batchRecords.fold(0, (sum, item) => sum + (item['totalKg'] as double));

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
                '${_batchRecords.length}',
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
            children: const [
              Text(
                'FULL NAME',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF1B5E20),
                ),
              ),
              SizedBox(height: 2),
              Text(
                'Production Staff User',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF212121),
                ),
              ),
              SizedBox(height: 12),
              Text(
                'ROLE',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF1B5E20),
                ),
              ),
              SizedBox(height: 2),
              Text(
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
          onPressed: () {},
          child: const Text(
            'Sign out',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }

  // --- Helper Layout Widgets ---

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
      _buildReportsView(),
      _buildProfileView(),
    ];

    return Scaffold(
      backgroundColor: const Color(0xFF1B5E20),
      body: SafeArea(
        child: Column(
          children: [
            // Header User Card
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              color: const Color(0xFF1B5E20),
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
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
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
                  color: Color(0xFFF9F9F9),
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
        selectedItemColor: const Color(0xFF1B5E20),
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
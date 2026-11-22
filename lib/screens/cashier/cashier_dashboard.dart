import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/feed_product.dart';
import '../../models/load_status.dart';
import '../../models/transaction_requests.dart';
import '../../providers/auth_provider.dart';
import '../../providers/dashboard_provider.dart';
import '../../providers/feed_provider.dart';
import '../../providers/inventory_provider.dart';
import '../../providers/sale_provider.dart';

class _SaleCartLine {
  final FeedProduct feed;
  int quantity = 1;

  _SaleCartLine({required this.feed});

  double get unitPrice => feed.price ?? 0;
  double get lineTotal => unitPrice * quantity;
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
  final TextEditingController _cashReceivedController = TextEditingController(
    text: '3000',
  );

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

  double get _cartTotal =>
      _cartItems.fold(0, (sum, item) => sum + item.lineTotal);

  List<FeedProduct> _saleFeeds(FeedProvider feedProvider) {
    if (feedProvider.status == LoadStatus.success &&
        feedProvider.feeds.isNotEmpty) {
      return feedProvider.feeds;
    }

    return const [
      FeedProduct(
        id: 0,
        name: 'Starter Feed 25kg',
        category: 'Chicken',
        price: 1250,
        unit: 'sack',
      ),
    ];
  }

  String _formatCurrency(double value) {
    final fixed = value.toStringAsFixed(2);
    final parts = fixed.split('.');
    final whole = parts.first;
    final buffer = StringBuffer();

    for (var i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) {
        buffer.write(',');
      }
      buffer.write(whole[i]);
    }

    return 'PHP ${buffer.toString()}.${parts.last}';
  }

  // --- Views ---

  Widget _buildHomeView() {
    final dashboardProvider = context.watch<DashboardProvider>();
    final summary = dashboardProvider.cashierSummary;
    final transactions = summary?.transactions ?? 12;
    final totalRevenue = summary?.totalRevenue ?? 24650;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSectionPill("Today's Sales Summary"),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildSummaryCard(
                'Transactions',
                '$transactions',
                Colors.blue,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildSummaryCard(
                'Total Revenue',
                _formatCurrency(totalRevenue),
                Colors.blue,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
            backgroundColor: Theme.of(context).primaryColor,
          ),
          onPressed: () => setState(() => _currentTabIndex = 1),
          icon: const Icon(Icons.shopping_cart_outlined, color: Colors.white),
          label: const Text(
            'New Sale Transaction',
            style: TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Recent Sales',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            TextButton(
              onPressed: () => setState(() => _currentTabIndex = 1),
              child: const Text('VIEW ALL'),
            ),
          ],
        ),
        _buildStatusRecordCard(
          title: 'SALE #8492',
          subtitle: '10:45 AM | Cash',
          amount: 'PHP 1,250.00',
          status: 'Completed',
          isSuccess: true,
        ),
        _buildStatusRecordCard(
          title: 'SALE #8491',
          subtitle: '10:32 AM | Cash',
          amount: 'PHP 3,400.00',
          status: 'Pending',
          isSuccess: false,
        ),
        const SizedBox(height: 16),
        ListTile(
          tileColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: Colors.grey.shade300),
          ),
          leading: const Icon(Icons.view_in_ar, color: Colors.blue),
          title: const Text(
            'Update Deliveries',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          subtitle: const Text('2 ready for dispatch'),
          onTap: () => setState(() => _currentTabIndex = 2),
        ),
        const SizedBox(height: 8),
        ListTile(
          tileColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: Colors.grey.shade300),
          ),
          leading: const Icon(Icons.bar_chart, color: Colors.blue),
          title: const Text(
            'Daily Sales Report',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          subtitle: const Text('View terminal summary'),
          onTap: () => setState(() => _currentTabIndex = 3),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).primaryColor,
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Row(
            children: [
              Icon(Icons.notifications_outlined, color: Colors.white, size: 20),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'New order dispatch ready!',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNewSaleView() {
    final feedProvider = context.watch<FeedProvider>();
    final saleStatus = context.watch<SaleProvider>().status;
    final feeds = _saleFeeds(feedProvider);
    final totalAmount = _cartTotal;
    final paymentAmount = double.tryParse(_cashReceivedController.text) ?? 0;
    final changeAmount = paymentAmount - totalAmount;
    final isSubmitting = saleStatus == LoadStatus.loading;
    final canComplete =
        !isSubmitting && _cartItems.isNotEmpty && paymentAmount >= totalAmount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => _currentTabIndex = 0),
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
        const SizedBox(height: 12),
        const Text(
          'New Sale Transaction',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Sale cart',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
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
                      padding: const EdgeInsets.symmetric(vertical: 6.0),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.feed.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  '${item.quantity} ${item.quantity == 1 ? 'sack' : 'sacks'}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '${_formatCurrency(item.unitPrice)} each',
                                  style: const TextStyle(
                                    color: Colors.grey,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Decrease quantity',
                            onPressed: () => _decrementCartItem(index),
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                          Text(
                            '${item.quantity}',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          IconButton(
                            tooltip: 'Increase quantity',
                            onPressed: () => _incrementCartItem(index),
                            icon: const Icon(Icons.add_circle_outline),
                          ),
                          IconButton(
                            tooltip: 'Remove item',
                            onPressed: () => _removeCartItem(index),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    );
                  }),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: feeds.isEmpty
                      ? null
                      : () => _showAddItemSheet(feeds),
                  icon: const Icon(Icons.add),
                  label: const Text('Add item'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Payment',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _cashReceivedController,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Payment amount',
                    border: OutlineInputBorder(),
                    hintText: '0.00',
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'TOTAL AMOUNT',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.grey,
                      ),
                    ),
                    Text(
                      _formatCurrency(totalAmount),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).primaryColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'CHANGE AMOUNT',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.grey,
                      ),
                    ),
                    Text(
                      _formatCurrency(changeAmount < 0 ? 0 : changeAmount),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).primaryColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Theme.of(context).primaryColor,
                  ),
                  onPressed: canComplete
                      ? () async {
                          final saleProvider = context.read<SaleProvider>();
                          final dashboardProvider = context
                              .read<DashboardProvider>();
                          final inventoryProvider = context
                              .read<InventoryProvider>();
                          final messenger = ScaffoldMessenger.of(context);

                          try {
                            await saleProvider.createWalkInSale(
                              CreateWalkInSaleRequest(
                                saleDate: DateTime.now(),
                                paymentAmount: paymentAmount,
                                items: _cartItems
                                    .map(
                                      (item) => SaleLineItemRequest(
                                        feedId: item.feed.id,
                                        quantity: item.quantity.toDouble(),
                                        unitPrice: item.unitPrice,
                                      ),
                                    )
                                    .toList(growable: false),
                              ),
                            );
                            await dashboardProvider.loadCashierSummary();
                            await inventoryProvider.loadCriticalAlerts();
                            if (!mounted) return;
                            setState(() => _cartItems.clear());
                            messenger.showSnackBar(
                              const SnackBar(content: Text('Sale completed.')),
                            );
                          } catch (_) {
                            if (!mounted) return;
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  saleProvider.error ??
                                      'Unable to complete sale.',
                                ),
                              ),
                            );
                          }
                        }
                      : null,
                  child: Text(
                    isSubmitting ? 'Completing sale...' : 'Complete sale',
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showAddItemSheet(List<FeedProduct> feeds) async {
    await showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            children: [
              const Text(
                'Choose feed item',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              ...feeds.map(
                (feed) => ListTile(
                  title: Text(feed.name),
                  subtitle: Text(_formatCurrency(feed.price ?? 0)),
                  trailing: const Icon(Icons.add_circle_outline),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _addFeedToCart(feed);
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _addFeedToCart(FeedProduct feed) {
    setState(() {
      final index = _cartItems.indexWhere((item) => item.feed.id == feed.id);
      if (index >= 0) {
        _cartItems[index].quantity++;
      } else {
        _cartItems.add(_SaleCartLine(feed: feed));
      }
    });
  }

  void _incrementCartItem(int index) {
    setState(() => _cartItems[index].quantity++);
  }

  void _decrementCartItem(int index) {
    setState(() {
      if (_cartItems[index].quantity > 1) {
        _cartItems[index].quantity--;
      }
    });
  }

  void _removeCartItem(int index) {
    setState(() => _cartItems.removeAt(index));
  }

  Widget _buildDeliveriesView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Update Deliveries',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Card(
          margin: const EdgeInsets.symmetric(vertical: 6),
          child: ListTile(
            title: const Text(
              '#1001',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: const Text('Customer order\nStarter Feed | 10 bags'),
            trailing: Text(
              'Pending',
              style: TextStyle(
                color: Theme.of(context).primaryColor,
                fontWeight: FontWeight.bold,
              ),
            ),
            onTap: _showDeliveryModal,
          ),
        ),
        Card(
          margin: const EdgeInsets.symmetric(vertical: 6),
          child: ListTile(
            title: const Text(
              '#1002',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: const Text('Customer order\nGrower Mash | 5 bags'),
            trailing: Text(
              'Ready for Dispatch',
              style: TextStyle(
                color: Theme.of(context).primaryColor,
                fontWeight: FontWeight.bold,
              ),
            ),
            onTap: _showDeliveryModal,
          ),
        ),
      ],
    );
  }

  void _showDeliveryModal() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Update Delivery',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                '#1001',
                style: TextStyle(
                  color: Theme.of(context).primaryColor,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Text('Customer order'),
              const Text('Starter Feed'),
              const Text(
                'Current status: Pending',
                style: TextStyle(color: Colors.grey),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Set to Preparing'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildReportsView() {
    final dashboardProvider = context.watch<DashboardProvider>();
    final summary = dashboardProvider.cashierSummary;
    final completedSales = summary?.transactions ?? 12;
    final revenue = summary?.totalRevenue ?? 24650;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Daily Sales Report',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildSummaryCard(
                'Completed Sales',
                '$completedSales',
                Colors.blue,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildSummaryCard(
                'Revenue',
                _formatCurrency(revenue),
                Theme.of(context).primaryColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _buildStatusRecordCard(
          title: 'SALE #8492',
          subtitle: '10:45 AM | Completed',
          amount: 'PHP 1,250.00',
          status: 'Cash',
          isSuccess: true,
        ),
        _buildStatusRecordCard(
          title: 'SALE #8491',
          subtitle: '10:32 AM | Completed',
          amount: 'PHP 3,400.00',
          status: 'Cash',
          isSuccess: true,
        ),
      ],
    );
  }

  Widget _buildProfileView() {
    final user = context.watch<AuthProvider>().user;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Cashier Profile',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Card(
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

  Widget _buildSectionPill(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.grey.shade200,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        label,
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
      ),
    );
  }

  Widget _buildSummaryCard(String title, String value, Color accentColor) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: Colors.grey,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              value,
              style: TextStyle(
                color: accentColor,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusRecordCard({
    required String title,
    required String subtitle,
    required String amount,
    required String status,
    required bool isSuccess,
  }) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(subtitle),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(amount, style: const TextStyle(fontWeight: FontWeight.bold)),
            Text(
              status,
              style: TextStyle(
                color: isSuccess ? Colors.green : Colors.orange,
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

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
    Widget currentContent;
    switch (_currentTabIndex) {
      case 0:
        currentContent = _buildHomeView();
        break;
      case 1:
        currentContent = _buildNewSaleView();
        break;
      case 2:
        currentContent = _buildDeliveriesView();
        break;
      case 3:
        currentContent = _buildReportsView();
        break;
      case 4:
        currentContent = _buildProfileView();
        break;
      default:
        currentContent = _buildHomeView();
    }

    return Scaffold(
      backgroundColor: Colors.grey.shade100,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16.0),
          child: currentContent,
        ),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentTabIndex,
        type: BottomNavigationBarType.fixed,
        selectedItemColor: Theme.of(context).primaryColor,
        unselectedItemColor: Colors.grey,
        onTap: (index) => setState(() => _currentTabIndex = index),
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
            icon: Badge(
              label: Text('2'),
              child: Icon(Icons.shopping_cart_outlined),
            ),
            label: 'Deliveries',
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

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/feed_assets.dart';
import '../../app/theme.dart';
import '../../models/feed_product.dart';
import '../../models/load_status.dart';
import '../../models/order_summary.dart';
import '../../models/transaction_requests.dart';
import '../../providers/auth_provider.dart';
import '../../providers/feed_provider.dart';
import '../../providers/order_provider.dart';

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
  int _selectedQuantity = 1;

  final List<Map<String, dynamic>> _cartItems = [];
  final List<Map<String, dynamic>> _orders = [];
  final List<Map<String, dynamic>> _orderHistory = [];

  Widget _buildFeedProductsContent({int? limit}) {
    final provider = context.watch<FeedProvider>();

    if (provider.status == LoadStatus.initial ||
        provider.status == LoadStatus.loading) {
      return const Padding(
        padding: EdgeInsets.all(30),
        child: Center(
          child: CircularProgressIndicator(
            color: Color(0xFF1E5631),
          ),
        ),
      );
    }

    if (provider.status == LoadStatus.error) {
      return _buildFeedMessage(
        provider.error ?? 'Unable to load feed products.',
      );
    }

    final products = _productsForDisplay();

    if (products.isEmpty) {
      return _buildFeedMessage(
        'No available feed products at the moment.',
      );
    }

    final displayedProducts =
        limit == null ? products : products.take(limit).toList();

    return _buildProductGrid(displayedProducts);
  }

  Widget _buildFeedMessage(String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.inventory_2_outlined,
            color: Colors.grey,
            size: 40,
          ),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () {
              context.read<FeedProvider>().loadFeeds();
            },
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  List<Map<String, dynamic>> _productsForDisplay() {
    final feedProvider = context.watch<FeedProvider>();

    return feedProvider.feeds
        .where((feed) => feed.isAvailable)
        .map(_productFromFeed)
        .toList(growable: false);
  }

  // Controllers for Request Form
  final TextEditingController _feedTypeController = TextEditingController();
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
    });
  }

  @override
  void dispose() {
    _feedTypeController.dispose();
    _quantityController.dispose();
    _detailsController.dispose();
    super.dispose();
  }

  // Helper Computations
  int get _cartCount =>
      _cartItems.fold(0, (sum, item) => sum + (item['quantity'] as int));

  double get _cartTotal => _cartItems.fold(
        0.0,
        (sum, item) =>
            sum + ((item['price'] as double) * (item['quantity'] as int)),
      );

  String _formatCurrency(double? value) =>
      value == null ? 'Ask for price' : 'PHP ${value.toStringAsFixed(2)}';

  List<Map<String, dynamic>> _ordersForDisplay() {
    final orderProvider = context.watch<OrderProvider>();

    if (orderProvider.status == LoadStatus.success) {
      return orderProvider.orders.map(_orderMap).toList(growable: false);
    }

    return _orders;
  }

  Map<String, dynamic> _orderMap(OrderSummary order) {
    return {
      'id': order.orderNumber.isEmpty ? '#${order.id}' : order.orderNumber,
      'createdAt': order.orderDate ?? '',
      'itemCount': order.items.length,
      'kind': 'feed_order',
      'status': order.orderStatus.isEmpty ? 'pending' : order.orderStatus,
      'total': order.totalAmount,
    };
  }

  Map<String, dynamic> _productFromFeed(FeedProduct feed) {
    return {
      'id': feed.id.toString(),
      'name': feed.name,
      'category': feed.category ?? 'Other',
      'price': feed.price,
      'unit': feed.unit ?? 'sack',
      'description': feed.description ?? feed.density ?? '',
    };
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'completed':
        return AppTheme.seaGreen;
      case 'processing':
        return AppTheme.darkTeal;
      case 'pending':
        return AppTheme.yellowGreen;
      case 'cancelled':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  // Actions
  void _openProduct(Map<String, dynamic> product) {
    setState(() {
      _selectedProduct = product;
      _selectedQuantity = 1;
      _activeView = 'details';
    });
  }

  void _addToCart() {
    if (_selectedProduct == null) return;

    setState(() {
      final index = _cartItems.indexWhere(
        (item) => item['id'] == _selectedProduct!['id'],
      );

      if (index >= 0) {
        _cartItems[index]['quantity'] += _selectedQuantity;
      } else {
        _cartItems.add({..._selectedProduct!, 'quantity': _selectedQuantity});
      }

      _activeView = 'cart';
    });
  }

  Future<void> _checkout() async {
    if (_cartItems.isEmpty) return;

    final orderItems = _cartItems
        .map(
          (item) => OrderLineItemRequest(
            feedId: int.parse(item['id'].toString()),
            quantity: (item['quantity'] as num).toDouble(),
            unitPrice: ((item['price'] as num?)?.toDouble()) ?? 0,
          ),
        )
        .toList(growable: false);

    try {
      final orderProvider = context.read<OrderProvider>();

      await orderProvider.createOrder(
        CreateOrderRequest(
          orderDate: DateTime.now(),
          items: orderItems,
        ),
      );

      await orderProvider.loadOrders();
    } catch (_) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.read<OrderProvider>().actionError ??
                'Unable to submit order.',
          ),
        ),
      );

      return;
    }

    if (!mounted) return;

    setState(() {
      _orders.insert(0, {
        'id': 'ORD-${2055 + _orders.length}',
        'createdAt': 'Just now',
        'itemCount': _cartCount,
        'kind': 'feed_order',
        'status': 'pending',
        'total': _cartTotal,
      });

      _cartItems.clear();
      _activeView = 'orders';
      _currentTabIndex = 3;
    });
  }

  void _submitServiceRequest() {
    if (_feedTypeController.text.trim().isEmpty) return;

    setState(() {
      _orders.insert(0, {
        'id': 'REQ-${4001 + _orders.length}',
        'createdAt': 'Just now',
        'itemCount': int.tryParse(_quantityController.text) ?? 1,
        'kind': 'service_request',
        'status': 'pending',
        'summary': _detailsController.text.trim().isNotEmpty
            ? _detailsController.text.trim()
            : _feedTypeController.text.trim(),
        'total': 0.0,
      });

      _feedTypeController.clear();
      _quantityController.clear();
      _detailsController.clear();

      _activeView = 'orders';
      _currentTabIndex = 3;
    });
  }

  // --- UI Views ---

  Widget _buildHomeView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeaderSection(
          'Available Feed Products',
          'Feed products loaded directly from system inventory.',
        ),
        const SizedBox(height: 12),

        _buildFeedProductsContent(limit: 4),

        const SizedBox(height: 16),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF1E293B),
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
          onPressed: () {
            setState(() {
              _activeView = 'products';
              _currentTabIndex = 1;
            });
          },
          child: const Text(
            'Browse all products',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(height: 24),

        const Text(
          'Quick Actions',
          style: TextStyle(
            color: AppTheme.darkTeal,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 12),

        _buildActionTile(
          Icons.grid_view_rounded,
          'Browse Products',
          'See all feeds for sale',
          Colors.green,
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
          Colors.blue,
          () {
            setState(() => _activeView = 'cart');
          },
        ),
        _buildActionTile(
          Icons.build_outlined,
          'Request Service',
          'Submit custom feed requests',
          Colors.orange,
          () {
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
          Colors.orange,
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
          Colors.green,
          () {
            setState(() => _activeView = 'history');
          },
        ),
      ],
    );
  }

  Widget _buildProductsView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeaderSection(
          'Available Feed Products',
          'Browse all feed products available for order.',
        ),
        const SizedBox(height: 12),
        _buildFeedProductsContent(),
      ],
    );
  }

  Widget _buildDetailsView() {
    final product = _selectedProduct;

    if (product == null) {
      return _buildFeedMessage('No product selected.');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IconButton(
          alignment: Alignment.centerLeft,
          onPressed: () {
            setState(() => _activeView = 'products');
          },
          icon: const Icon(Icons.arrow_back),
        ),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 180,
                child: Image.asset(
                  FeedAssets.sackForCategory(product['category']),
                  fit: BoxFit.contain,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                product['name'].toString(),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                product['category'].toString().toUpperCase(),
                style: const TextStyle(color: Colors.grey),
              ),
              const SizedBox(height: 8),
              Text(
                _formatCurrency((product['price'] as num?)?.toDouble()),
                style: const TextStyle(
                  color: AppTheme.seaGreen,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text('Per ${product['unit']}'),
              const SizedBox(height: 12),
              Text(
                product['description']?.toString() ?? '',
                style: const TextStyle(color: Colors.grey),
              ),
              const Divider(height: 28),
              const Text(
                'Quantity',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Row(
                children: [
                  IconButton(
                    onPressed: () {
                      if (_selectedQuantity > 1) {
                        setState(() => _selectedQuantity--);
                      }
                    },
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  Text(
                    '$_selectedQuantity',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  IconButton(
                    onPressed: () {
                      setState(() => _selectedQuantity++);
                    },
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: _addToCart,
                icon: const Icon(Icons.shopping_cart_outlined),
                label: const Text('Add to Cart'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.blackForest,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCartView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              onPressed: () {
                setState(() => _activeView = 'products');
              },
              icon: const Icon(Icons.arrow_back),
            ),
            const Text(
              'My Cart',
              style: TextStyle(
                color: AppTheme.darkTeal,
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        if (_cartItems.isEmpty)
          _buildFeedMessage('Your cart is currently empty.')
        else ...[
          ..._cartItems.map((item) {
            final price = (item['price'] as num?)?.toDouble() ?? 0;
            final quantity = item['quantity'] as int;

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item['name'].toString(),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          '${_formatCurrency(price)} × $quantity',
                          style: const TextStyle(color: Colors.grey),
                        ),
                        Text(
                          'Subtotal: ${_formatCurrency(price * quantity)}',
                          style: const TextStyle(
                            color: AppTheme.seaGreen,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove item',
                    onPressed: () {
                      setState(() => _cartItems.remove(item));
                    },
                    icon: const Icon(
                      Icons.delete_outline,
                      color: Colors.red,
                    ),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Total',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  _formatCurrency(_cartTotal),
                  style: const TextStyle(
                    color: AppTheme.seaGreen,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: _checkout,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.blackForest,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: const Text('Place Order'),
          ),
        ],
      ],
    );
  }

  Widget _buildOrdersView(
    List<Map<String, dynamic>> itemsList,
    String title,
    String emptyMsg,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: AppTheme.darkTeal,
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 12),
        if (itemsList.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              emptyMsg,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.grey),
            ),
          )
        else
          ...itemsList.map((order) {
            final statusColor = _getStatusColor(order['status']);

            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border(
                  left: BorderSide(color: statusColor, width: 4),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          order['id'],
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          '${order['createdAt']} | ${order['itemCount']} items',
                          style: const TextStyle(
                            color: Colors.grey,
                            fontSize: 12,
                          ),
                        ),
                        if (order['summary'] != null)
                          Text(
                            order['summary'],
                            style: const TextStyle(
                              color: Colors.grey,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        order['kind'] == 'service_request'
                            ? 'For review'
                            : _formatCurrency(order['total']),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        order['status'].toString().toUpperCase(),
                        style: TextStyle(
                          color: statusColor,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _buildRequestServiceView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Request Service',
          style: TextStyle(
            color: AppTheme.darkTeal,
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Ask for special feed types or custom service requirements.',
          style: TextStyle(
            color: AppTheme.darkTeal,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _feedTypeController,
                decoration: const InputDecoration(
                  labelText: 'Requested feed type',
                  hintText: 'e.g. Custom layer booster',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _quantityController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Estimated quantity',
                  hintText: 'Optional quantity',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _detailsController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Special instructions',
                  hintText: 'Describe special services needed',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: _submitServiceRequest,
                child: const Text(
                  'Submit request',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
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
          'Customer Profile',
          style: TextStyle(
            color: AppTheme.darkTeal,
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildProfileRow('FULL NAME', user?.name ?? 'Customer'),
              const Divider(),
              _buildProfileRow('EMAIL', user?.email ?? ''),
              const Divider(),
              _buildProfileRow('PHONE', user?.phone ?? ''),
              const Divider(),
              _buildProfileRow('ADDRESS', user?.address ?? ''),
            ],
          ),
        ),
        const SizedBox(height: 16),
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

  Widget _buildHeaderSection(String title, String subtitle) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: AppTheme.darkTeal,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: const TextStyle(
            color: AppTheme.darkTeal,
            fontSize: 12,
          ),
        ),
      ],
    );
  }

  Widget _buildProductGrid(List<Map<String, dynamic>> productsList) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: 0.75,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: productsList.length,
      itemBuilder: (context, index) {
        final product = productsList[index];

        return InkWell(
          onTap: () => _openProduct(product),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: AppTheme.mutedSurface,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Image.asset(
                        FeedAssets.sackForCategory(product['category']),
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  product['name'],
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  product['category'].toString().toUpperCase(),
                  style: const TextStyle(
                    color: Colors.grey,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _formatCurrency(product['price']),
                  style: const TextStyle(
                    color: AppTheme.seaGreen,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                Text(
                  'Per ${product['unit']}',
                  style: const TextStyle(
                    color: Colors.grey,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildActionTile(
    IconData icon,
    String title,
    String subtitle,
    Color color,
    VoidCallback onTap,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        tileColor: Colors.white,
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.1),
          child: Icon(icon, color: color),
        ),
        title: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(fontSize: 12),
        ),
        trailing: const Icon(
          Icons.chevron_right,
          color: Colors.grey,
        ),
        onTap: onTap,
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
            color: Colors.green,
            fontSize: 10,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  // --- Main Build ---

  @override
  Widget build(BuildContext context) {
    Widget content;

    switch (_activeView) {
      case 'home':
        content = _buildHomeView();
        break;
      case 'products':
        content = _buildProductsView();
        break;
      case 'request':
        content = _buildRequestServiceView();
        break;
      case 'details':
        content = _buildDetailsView();
        break;
      case 'cart':
        content = _buildCartView();
        break;
      case 'orders':
        content = _buildOrdersView(
          _ordersForDisplay(),
          'My Orders',
          'No active orders found.',
        );
        break;
      case 'history':
        content = _buildOrdersView(
          _orderHistory,
          'Order History',
          'No completed orders yet.',
        );
        break;
      case 'profile':
        content = _buildProfileView();
        break;
      default:
        content = _buildHomeView();
    }

    return Scaffold(
      backgroundColor: AppTheme.platinum,
      appBar: AppBar(
        backgroundColor: AppTheme.blackForest,
        elevation: 0,
        title: Row(
          children: [
            Image.asset(
              'assets/images/mbrlc.png',
              width: 34,
              height: 34,
              errorBuilder: (_, _, _) => const CircleAvatar(
                backgroundColor: Colors.white24,
                child: Icon(
                  Icons.storefront,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'FeedTrack',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const Text(
                  'Customer mobile',
                  style: TextStyle(
                    fontSize: 10,
                    color: Colors.white70,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          Stack(
            children: [
              IconButton(
                icon: const Icon(
                  Icons.shopping_cart_outlined,
                  color: Colors.white,
                ),
                onPressed: () => setState(() => _activeView = 'cart'),
              ),
              if (_cartCount > 0)
                Positioned(
                  right: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(
                      color: AppTheme.yellowGreen,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '$_cartCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
            ],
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
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16.0),
            child: content,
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
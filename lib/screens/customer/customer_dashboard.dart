import 'package:flutter/material.dart';

class CustomerDashboardUI extends StatefulWidget {
  const CustomerDashboardUI({super.key});

  @override
  State<CustomerDashboardUI> createState() => _CustomerDashboardUIState();
}

class _CustomerDashboardUIState extends State<CustomerDashboardUI> {
  // Navigation State: 0: Home, 1: Products, 2: Request, 3: Orders, 4: Profile
  int _currentTabIndex = 0;
  String _activeView = 'home'; // 'home', 'products', 'request', 'details', 'cart', 'orders', 'history', 'profile'

  // Local State Data
  Map<String, dynamic>? _selectedProduct;
  int _selectedQuantity = 1;

  final List<Map<String, dynamic>> _cartItems = [
    {
      'id': '1',
      'name': 'Chick Starter Feed 25kg',
      'category': 'Poultry',
      'price': 1250.00,
      'quantity': 2,
    }
  ];

  final List<Map<String, dynamic>> _orders = [
    {
      'id': 'ORD-2054',
      'createdAt': 'Today, 9:20 AM',
      'itemCount': 3,
      'kind': 'feed_order',
      'status': 'processing',
      'total': 2450.00,
    },
    {
      'id': 'ORD-2048',
      'createdAt': 'Yesterday, 2:35 PM',
      'itemCount': 2,
      'kind': 'feed_order',
      'status': 'pending',
      'total': 1680.00,
    },
  ];

  final List<Map<String, dynamic>> _orderHistory = [
    {
      'id': 'ORD-2031',
      'createdAt': 'June 29, 2026, 4:10 PM',
      'itemCount': 4,
      'kind': 'feed_order',
      'status': 'completed',
      'total': 3820.00,
    },
    {
      'id': 'ORD-2024',
      'createdAt': 'June 25, 2026, 10:45 AM',
      'itemCount': 1,
      'kind': 'feed_order',
      'status': 'completed',
      'total': 1490.00,
    },
  ];

  final List<Map<String, dynamic>> _products = [
    {'id': '1', 'name': 'Chick Starter Feed 25kg', 'category': 'Poultry', 'price': 1250.00, 'unit': 'bag', 'description': 'High-protein starter feed for chicks.'},
    {'id': '2', 'name': 'Grower Mash 50kg', 'category': 'Poultry', 'price': 2100.00, 'unit': 'bag', 'description': 'Balanced formula for growing poultry.'},
    {'id': '3', 'name': 'Layer Pellets 50kg', 'category': 'Poultry', 'price': 1950.00, 'unit': 'bag', 'description': 'Enriched with calcium for egg production.'},
    {'id': '4', 'name': 'Hog Grower Pellets 50kg', 'category': 'Swine', 'price': 2300.00, 'unit': 'bag', 'description': 'Optimal swine growth formula.'},
  ];

  // Controllers for Request Form
  final TextEditingController _feedTypeController = TextEditingController();
  final TextEditingController _quantityController = TextEditingController();
  final TextEditingController _detailsController = TextEditingController();

  @override
  void dispose() {
    _feedTypeController.dispose();
    _quantityController.dispose();
    _detailsController.dispose();
    super.dispose();
  }

  // Helper Computations
  int get _cartCount => _cartItems.fold(0, (sum, item) => sum + (item['quantity'] as int));

  double get _cartTotal => _cartItems.fold(0.0, (sum, item) => sum + ((item['price'] as double) * (item['quantity'] as int)));

  String _formatCurrency(double? value) => value == null ? 'Ask for price' : 'PHP ${value.toStringAsFixed(2)}';

  Color _getStatusColor(String status) {
    switch (status) {
      case 'completed':
        return Colors.green;
      case 'processing':
        return Colors.blue;
      case 'pending':
        return Colors.orange;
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
      final index = _cartItems.indexWhere((item) => item['id'] == _selectedProduct!['id']);
      if (index >= 0) {
        _cartItems[index]['quantity'] += _selectedQuantity;
      } else {
        _cartItems.add({
          ..._selectedProduct!,
          'quantity': _selectedQuantity,
        });
      }
      _activeView = 'cart';
    });
  }

  void _checkout() {
    if (_cartItems.isEmpty) return;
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
        'summary': _detailsController.text.trim().isNotEmpty ? _detailsController.text.trim() : _feedTypeController.text.trim(),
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
        _buildHeaderSection('Available Feed Products', 'Feed products loaded directly from system inventory.'),
        const SizedBox(height: 12),
        _buildProductGrid(_products.take(4).toList()),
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
          child: const Text('Browse all products', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ),
        const SizedBox(height: 24),
        const Text('Quick Actions', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        _buildActionTile(Icons.grid_view_rounded, 'Browse Products', 'See all feeds for sale', Colors.green, () {
          setState(() {
            _activeView = 'products';
            _currentTabIndex = 1;
          });
        }),
        _buildActionTile(Icons.shopping_cart_outlined, 'My Cart', '$_cartCount items ready', Colors.blue, () {
          setState(() => _activeView = 'cart');
        }),
        _buildActionTile(Icons.build_outlined, 'Request Service', 'Submit custom feed requests', Colors.orange, () {
          setState(() {
            _activeView = 'request';
            _currentTabIndex = 2;
          });
        }),
        _buildActionTile(Icons.receipt_long_outlined, 'My Orders', 'Track active requests', Colors.orange, () {
          setState(() {
            _activeView = 'orders';
            _currentTabIndex = 3;
          });
        }),
        _buildActionTile(Icons.history_outlined, 'Order History', 'Completed purchases', Colors.green, () {
          setState(() => _activeView = 'history');
        }),
      ],
    );
  }

  Widget _buildProductsView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeaderSection('Available Feed Products', 'Browse all feed products available for order.'),
        const SizedBox(height: 12),
        _buildProductGrid(_products),
      ],
    );
  }

  Widget _buildDetailsView() {
    if (_selectedProduct == null) return _buildProductsView();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => _activeView = 'products'),
          child: const Row(
            children: [
              Icon(Icons.arrow_back, color: Colors.green, size: 18),
              SizedBox(width: 4),
              Text('Back to products', style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
          child: Column(
            children: [
              Container(
                height: 80,
                width: 80,
                decoration: BoxDecoration(color: Colors.grey.shade100, shape: BoxShape.circle),
                child: const Icon(Icons.grass, size: 40, color: Colors.green),
              ),
              const SizedBox(height: 12),
              Text(_selectedProduct!['name'], style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
              Text(_selectedProduct!['category'].toString().toUpperCase(), style: const TextStyle(color: Colors.green, fontSize: 12, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(_selectedProduct!['description'] ?? '', style: const TextStyle(color: Colors.grey), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              Text(_formatCurrency(_selectedProduct!['price']), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.green)),
              Text('Available per ${_selectedProduct!['unit']}', style: const TextStyle(color: Colors.grey, fontSize: 12)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Quantity', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    onPressed: () => setState(() => _selectedQuantity = _selectedQuantity > 1 ? _selectedQuantity - 1 : 1),
                    icon: const Icon(Icons.remove_circle_outline, color: Colors.green),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16.0),
                    child: Text('$_selectedQuantity', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  ),
                  IconButton(
                    onPressed: () => setState(() => _selectedQuantity++),
                    icon: const Icon(Icons.add_circle_outline, color: Colors.green),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.green, padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: _addToCart,
                child: const Text('Add to cart', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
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
        const Text('Cart', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        if (_cartItems.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
            child: Column(
              children: [
                const Icon(Icons.shopping_cart_outlined, size: 48, color: Colors.grey),
                const SizedBox(height: 12),
                const Text('Your cart is empty. Browse available feeds and add items.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey)),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => setState(() => _activeView = 'products'),
                  child: const Text('Browse products'),
                )
              ],
            ),
          )
        else ...[
          ..._cartItems.map((item) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(8)),
                      child: const Icon(Icons.grass, color: Colors.green),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item['name'], style: const TextStyle(fontWeight: FontWeight.bold)),
                          Text('${item['quantity']} x ${_formatCurrency(item['price'])}', style: const TextStyle(color: Colors.grey, fontSize: 12)),
                        ],
                      ),
                    ),
                    Text(_formatCurrency((item['price'] as double) * (item['quantity'] as int)), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green)),
                  ],
                ),
              )),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Cart total', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    Text(_formatCurrency(_cartTotal), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.green)),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.green, padding: const EdgeInsets.symmetric(vertical: 14)),
                    onPressed: _checkout,
                    child: const Text('Checkout', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          )
        ]
      ],
    );
  }

  Widget _buildOrdersView(List<Map<String, dynamic>> itemsList, String title, String emptyMsg) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        if (itemsList.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
            child: Text(emptyMsg, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey)),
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
                border: Border(left: BorderSide(color: statusColor, width: 4)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(order['id'], style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                        Text('${order['createdAt']} | ${order['itemCount']} items', style: const TextStyle(color: Colors.grey, fontSize: 12)),
                        if (order['summary'] != null) Text(order['summary'], style: const TextStyle(color: Colors.grey, fontSize: 12)),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(order['kind'] == 'service_request' ? 'For review' : _formatCurrency(order['total']), style: const TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text(order['status'].toString().toUpperCase(), style: TextStyle(color: statusColor, fontSize: 10, fontWeight: FontWeight.bold)),
                    ],
                  )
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
        const Text('Request Service', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        const Text('Ask for special feed types or custom service requirements.', style: TextStyle(color: Colors.white70, fontSize: 12)),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _feedTypeController,
                decoration: const InputDecoration(labelText: 'Requested feed type', hintText: 'e.g. Custom layer booster', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _quantityController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Estimated quantity', hintText: 'Optional quantity', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _detailsController,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Special instructions', hintText: 'Describe special services needed', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.green, padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: _submitServiceRequest,
                child: const Text('Submit request', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        )
      ],
    );
  }

  Widget _buildProfileView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Customer Profile', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildProfileRow('FULL NAME', 'Jane Doe'),
              const Divider(),
              _buildProfileRow('EMAIL', 'jane.doe@example.com'),
              const Divider(),
              _buildProfileRow('PHONE', '+63 912 345 6789'),
              const Divider(),
              _buildProfileRow('ADDRESS', '123 Farm Road, Sector 4'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        TextButton(
          onPressed: () {},
          child: const Text('Sign out', style: TextStyle(color: Colors.redAccent, fontSize: 16, fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }

  // --- Helper Layout Builders ---

  Widget _buildHeaderSection(String title, String subtitle) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text(subtitle, style: const TextStyle(color: Colors.white70, fontSize: 12)),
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
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(12)),
                    child: const Icon(Icons.grass, size: 40, color: Colors.green),
                  ),
                ),
                const SizedBox(height: 8),
                Text(product['name'], style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14), maxLines: 2, overflow: TextOverflow.ellipsis),
                Text(product['category'].toString().toUpperCase(), style: const TextStyle(color: Colors.grey, fontSize: 10, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(_formatCurrency(product['price']), style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 13)),
                Text('Per ${product['unit']}', style: const TextStyle(color: Colors.grey, fontSize: 10)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildActionTile(IconData icon, String title, String subtitle, Color color, VoidCallback onTap) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        tileColor: Colors.white,
        leading: CircleAvatar(backgroundColor: color.withValues(alpha: 0.1), child: Icon(icon, color: color)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
        trailing: const Icon(Icons.chevron_right, color: Colors.grey),
        onTap: onTap,
      ),
    );
  }

  Widget _buildProfileRow(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Colors.green, fontSize: 10, fontWeight: FontWeight.bold)),
        const SizedBox(height: 2),
        Text(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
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
        content = _buildOrdersView(_orders, 'My Orders', 'No active orders found.');
        break;
      case 'history':
        content = _buildOrdersView(_orderHistory, 'Order History', 'No completed orders yet.');
        break;
      case 'profile':
        content = _buildProfileView();
        break;
      default:
        content = _buildHomeView();
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0F172A), // Dark slate background
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        elevation: 0,
        title: const Row(
          children: [
            CircleAvatar(backgroundColor: Colors.white24, child: Icon(Icons.person, color: Colors.white)),
            SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Jane Doe', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white)),
                Text('Customer', style: TextStyle(fontSize: 10, color: Colors.white70)),
              ],
            )
          ],
        ),
        actions: [
          Stack(
            children: [
              IconButton(
                icon: const Icon(Icons.shopping_cart_outlined, color: Colors.white),
                onPressed: () => setState(() => _activeView = 'cart'),
              ),
              if (_cartCount > 0)
                Positioned(
                  right: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                    child: Text('$_cartCount', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                  ),
                )
            ],
          )
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16.0),
          child: content,
        ),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentTabIndex,
        type: BottomNavigationBarType.fixed,
        backgroundColor: const Color(0xFF1E293B),
        selectedItemColor: Colors.greenAccent,
        unselectedItemColor: Colors.white54,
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
          BottomNavigationBarItem(icon: Icon(Icons.home_outlined), label: 'Home'),
          BottomNavigationBarItem(icon: Icon(Icons.grid_view_outlined), label: 'Products'),
          BottomNavigationBarItem(icon: Icon(Icons.build_outlined), label: 'Request'),
          BottomNavigationBarItem(icon: Icon(Icons.receipt_long_outlined), label: 'Orders'),
          BottomNavigationBarItem(icon: Icon(Icons.person_outline), label: 'Profile'),
        ],
      ),
    );
  }
}
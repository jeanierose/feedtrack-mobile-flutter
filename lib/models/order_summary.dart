class OrderSummary {
  final int id;
  final String orderNumber;
  final String customerName;
  final String? orderDate;
  final String orderStatus;
  final String paymentStatus;
  final double totalAmount;
  final List<OrderItemSummary> items;

  const OrderSummary({
    required this.id,
    required this.orderNumber,
    required this.customerName,
    required this.orderStatus,
    required this.paymentStatus,
    required this.totalAmount,
    required this.items,
    this.orderDate,
  });

  factory OrderSummary.fromJson(Map<String, dynamic> json) {
    return OrderSummary(
      id: _readInt(json['id']),
      orderNumber: json['order_number']?.toString() ?? '',
      customerName: json['customer_name']?.toString() ?? 'Customer',
      orderDate: json['order_date']?.toString(),
      orderStatus: json['order_status']?.toString() ?? '',
      paymentStatus: json['payment_status']?.toString() ?? '',
      totalAmount: _readDouble(json['total_amount']),
      items: _readItems(json['items_summary']),
    );
  }

  static List<OrderItemSummary> _readItems(Object? value) {
    if (value is! List) {
      return const [];
    }

    return value
        .whereType<Map>()
        .map(
          (item) => OrderItemSummary.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(growable: false);
  }

  static int _readInt(Object? value) {
    if (value is int) {
      return value;
    }

    final parsed = int.tryParse(value?.toString() ?? '');
    if (parsed == null) {
      throw const FormatException('Invalid order id.');
    }

    return parsed;
  }

  static double _readDouble(Object? value) {
    if (value is num) {
      return value.toDouble();
    }

    return double.tryParse(value?.toString() ?? '') ?? 0;
  }
}

class OrderItemSummary {
  final String feedName;
  final double quantity;

  const OrderItemSummary({required this.feedName, required this.quantity});

  factory OrderItemSummary.fromJson(Map<String, dynamic> json) {
    return OrderItemSummary(
      feedName: json['feed_name']?.toString() ?? 'Feed product',
      quantity: _readDouble(json['quantity']),
    );
  }

  static double _readDouble(Object? value) {
    if (value is num) {
      return value.toDouble();
    }

    return double.tryParse(value?.toString() ?? '') ?? 0;
  }
}

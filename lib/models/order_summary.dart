class OrderSummary {
  final int id;
  final String orderNumber;
  final String customerName;
  final String? orderDate;
  final String? createdAt;
  final String orderStatus;
  final String paymentStatus;
  final String? paymentStatusDisplay;
  final String? paymentStatusLabel;
  final double totalAmount;
  final List<OrderItemSummary> items;
  final String? deliveryStatus;
  final String? deliveredAt;
  final String? saleNumber;
  final bool canConfirmDelivery;
  final bool canCustomerEdit;
  final bool receiptAvailable;

  bool get isPaid => paymentStatus == 'completed' || paymentStatus == 'paid';
  String get effectivePaymentStatus =>
      paymentStatusDisplay ??
      (orderStatus == 'cancelled' && paymentStatus == 'pending'
          ? 'not_applicable'
          : paymentStatus);
  bool get isDelivered => deliveryStatus == 'delivered';
  String get deliveryLabel => switch (deliveryStatus) {
    'delivered' => 'Delivered',
    'pending' when canConfirmDelivery => 'Awaiting confirmation',
    'pending' => 'Unconfirmed',
    _ => 'Unavailable',
  };

  const OrderSummary({
    required this.id,
    required this.orderNumber,
    required this.customerName,
    required this.orderStatus,
    required this.paymentStatus,
    required this.totalAmount,
    required this.items,
    this.paymentStatusDisplay,
    this.paymentStatusLabel,
    this.orderDate,
    this.createdAt,
    this.deliveryStatus,
    this.deliveredAt,
    this.saleNumber,
    this.canConfirmDelivery = false,
    this.canCustomerEdit = false,
    this.receiptAvailable = false,
  });

  factory OrderSummary.fromJson(Map<String, dynamic> json) {
    return OrderSummary(
      id: _readInt(json['id']),
      orderNumber: json['order_number']?.toString() ?? '',
      customerName: json['customer_name']?.toString() ?? 'Customer',
      orderDate: json['order_date']?.toString(),
      createdAt: json['created_at']?.toString(),
      orderStatus: json['order_status']?.toString() ?? '',
      paymentStatus: json['payment_status']?.toString() ?? '',
      paymentStatusDisplay: json['payment_status_display'] as String?,
      paymentStatusLabel: json['payment_status_label'] as String?,
      totalAmount: _requiredDecimal(json['total_amount']),
      items: _readItems(json['items_summary'] ?? json['items']),
      deliveryStatus: json['delivery_status'] as String?,
      deliveredAt: json['delivered_at'] as String?,
      saleNumber: json['sale_number'] as String?,
      canConfirmDelivery: json['can_confirm_delivery'] == true,
      canCustomerEdit: json['can_customer_edit'] == true,
      receiptAvailable: json['receipt_available'] == true,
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
}

class OrderItemSummary {
  final int? feedId;
  final int? rawMaterialId;
  final int? sellingOptionId;
  final String? optionName;
  final String? processingType;
  final String feedName;
  final double quantity;
  final String? unit;
  final double? unitPrice;
  final double? lineTotal;
  final double? laborCharge;
  final double? processingCharge;

  const OrderItemSummary({
    required this.feedName,
    required this.quantity,
    this.unit,
    this.feedId,
    this.rawMaterialId,
    this.sellingOptionId,
    this.optionName,
    this.processingType,
    this.unitPrice,
    this.lineTotal,
    this.laborCharge,
    this.processingCharge,
  });

  factory OrderItemSummary.fromJson(Map<String, dynamic> json) {
    final rawMaterialId = int.tryParse(json['raw_material_id'].toString());
    return OrderItemSummary(
      feedName:
          (json['item_name'] ?? json['feed_name'])?.toString() ??
          (rawMaterialId == null ? 'Feed Product' : 'Raw Material'),
      quantity: _requiredDecimal(json['quantity']),
      unit: json['unit'] as String?,
      feedId: int.tryParse(json['feed_id'].toString()),
      rawMaterialId: rawMaterialId,
      sellingOptionId: int.tryParse(json['selling_option_id'].toString()),
      optionName: json['option_name'] as String?,
      processingType: json['processing_type'] as String?,
      unitPrice: _optionalDecimal(json['unit_price']),
      lineTotal: _optionalDecimal(json['line_total']),
      laborCharge: _optionalDecimal(json['labor_charge']),
      processingCharge: _optionalDecimal(json['processing_charge_per_kg']),
    );
  }
}

double? _optionalDecimal(Object? value) =>
    value == null ? null : _requiredDecimal(value);

double _requiredDecimal(Object? value) {
  final parsed = double.tryParse(value?.toString() ?? '');
  if (parsed == null || !parsed.isFinite) {
    throw const FormatException('Invalid order amount or quantity.');
  }
  return parsed;
}

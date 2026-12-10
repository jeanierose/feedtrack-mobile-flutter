class SaleReceipt {
  SaleReceipt.fromJson(Map<String, dynamic> json)
    : id = int.parse(json['id'].toString()),
      orderId = int.tryParse(json['order_id'].toString()),
      number = json['receipt_number'] as String,
      customer = json['customer_name'] as String? ?? '',
      saleDate = json['sale_date'] as String?,
      orderNumber = json['order_number'] as String?,
      recordedAt = DateTime.tryParse(json['recorded_at']?.toString() ?? ''),
      paymentMethod = json['payment_method'] as String?,
      cashier = json['cashier'] as String? ?? '',
      total = _amount(json['total_amount']),
      laborCharge = _amount(json['labor_charge'] ?? 0),
      receiptAvailable = json['receipt_available'] == true,
      payment = _amount(json['payment_amount']),
      change = _amount(json['change_amount']),
      lines = (json['items'] as List)
          .cast<Map<String, dynamic>>()
          .map(SaleReceiptLine.fromJson)
          .toList(growable: false);

  final int id;
  final int? orderId;
  final String number;
  final String customer;
  final String? saleDate;
  final String? orderNumber;
  final DateTime? recordedAt;
  final String? paymentMethod;
  final String cashier;
  final double total;
  final double laborCharge;
  final bool receiptAvailable;
  final double payment;
  final double change;
  final List<SaleReceiptLine> lines;
}

class SaleReceiptLine {
  SaleReceiptLine.fromJson(Map<String, dynamic> json)
    : name = (json['item_name'] ?? json['feed_name']) as String?,
      rawMaterialId = int.tryParse(json['raw_material_id'].toString()),
      optionName = json['option_name'] as String?,
      processingType = json['processing_type'] as String?,
      quantity = json['quantity'].toString(),
      unit = json['unit'] as String?,
      unitPrice = _amount(json['unit_price']),
      subtotal = _amount(json['subtotal'] ?? json['line_total']),
      laborCharge = _amount(json['labor_charge'] ?? 0),
      processingCharge = _amount(json['processing_charge_per_kg'] ?? 0);

  final String? name;
  final int? rawMaterialId;
  final String? optionName;
  final String? processingType;
  final String quantity;
  final String? unit;
  final double unitPrice;
  final double subtotal;
  final double laborCharge;
  final double processingCharge;
}

double _amount(Object? value) {
  final amount = double.tryParse(value?.toString() ?? '');
  if (amount == null || !amount.isFinite) {
    throw const FormatException('Invalid sale amount.');
  }
  return amount;
}

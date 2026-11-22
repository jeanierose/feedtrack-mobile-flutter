enum ProductionBatchUnit { kilograms, sacks }

class ProductionBatchRequest {
  final int feedId;
  final DateTime batchDate;
  final double quantity;
  final ProductionBatchUnit unit;
  final String? remarks;

  const ProductionBatchRequest({
    required this.feedId,
    required this.batchDate,
    required this.quantity,
    required this.unit,
    this.remarks,
  });

  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{
      'feed_id': feedId,
      'batch_date': _dateOnly(batchDate),
      if (remarks != null && remarks!.trim().isNotEmpty)
        'remarks': remarks!.trim(),
    };

    if (unit == ProductionBatchUnit.sacks) {
      json['sacks'] = quantity;
    } else {
      json['target_quantity'] = quantity;
    }

    return json;
  }
}

class OrderLineItemRequest {
  final int feedId;
  final double quantity;
  final double unitPrice;

  const OrderLineItemRequest({
    required this.feedId,
    required this.quantity,
    required this.unitPrice,
  });

  Map<String, dynamic> toJson() {
    return {'feed_id': feedId, 'quantity': quantity, 'unit_price': unitPrice};
  }
}

class CreateOrderRequest {
  final DateTime orderDate;
  final List<OrderLineItemRequest> items;
  final int? customerId;

  const CreateOrderRequest({
    required this.orderDate,
    required this.items,
    this.customerId,
  });

  Map<String, dynamic> toJson() {
    return {
      if (customerId != null) 'customer_id': customerId,
      'order_date': _dateOnly(orderDate),
      'items': items.map((item) => item.toJson()).toList(growable: false),
    };
  }
}

class CompleteOrderSaleRequest {
  final DateTime saleDate;
  final double paymentAmount;
  final String paymentMethod;

  const CompleteOrderSaleRequest({
    required this.saleDate,
    required this.paymentAmount,
    this.paymentMethod = 'cash',
  });

  Map<String, dynamic> toJson() {
    return {
      'sale_date': _dateOnly(saleDate),
      'payment_method': paymentMethod,
      'payment_amount': paymentAmount,
    };
  }
}

class SaleLineItemRequest {
  final int feedId;
  final double quantity;
  final double unitPrice;

  const SaleLineItemRequest({
    required this.feedId,
    required this.quantity,
    required this.unitPrice,
  });

  Map<String, dynamic> toJson() {
    return {'feed_id': feedId, 'quantity': quantity, 'unit_price': unitPrice};
  }
}

class CreateWalkInSaleRequest {
  final DateTime saleDate;
  final double paymentAmount;
  final String paymentMethod;
  final List<SaleLineItemRequest> items;

  const CreateWalkInSaleRequest({
    required this.saleDate,
    required this.paymentAmount,
    required this.items,
    this.paymentMethod = 'cash',
  });

  Map<String, dynamic> toJson() {
    return {
      'walk_in': true,
      'sale_date': _dateOnly(saleDate),
      'payment_method': paymentMethod,
      'payment_amount': paymentAmount,
      'items': items.map((item) => item.toJson()).toList(growable: false),
    };
  }
}

String _dateOnly(DateTime value) {
  return value.toIso8601String().split('T').first;
}

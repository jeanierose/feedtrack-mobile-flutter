import 'production_quantities.dart';

enum ProductionBatchUnit { kilograms, sacks }

class ProductionBatchRequest {
  final int feedId;
  final DateTime batchDate;
  final double? _legacyQuantity;
  final ProductionBatchUnit unit;
  final String? remarks;
  final String? submissionToken;
  final String? formulaVersion;
  final int? formulaId;
  final int? plannedKg;
  final int? outputKg;
  final int? recoverableKg;
  final Map<int, int>? actualIngredientsKg;
  final String? lossReason;
  final String? lossRemarks;

  double get quantity => _legacyQuantity ?? plannedKg! / 1000;

  const ProductionBatchRequest({
    required this.feedId,
    required this.batchDate,
    required double quantity,
    required this.unit,
    this.remarks,
    this.submissionToken,
    this.formulaVersion,
  }) : _legacyQuantity = quantity,
       formulaId = null,
       plannedKg = null,
       outputKg = null,
       recoverableKg = null,
       actualIngredientsKg = null,
       lossReason = null,
       lossRemarks = null;

  ProductionBatchRequest.measured({
    required this.feedId,
    required this.batchDate,
    required int this.formulaId,
    required String this.formulaVersion,
    required int this.plannedKg,
    required int this.outputKg,
    required int this.recoverableKg,
    required Map<int, int> actualIngredientsKg,
    required String this.submissionToken,
    this.remarks,
    this.lossReason,
    this.lossRemarks,
  }) : unit = ProductionBatchUnit.kilograms,
       _legacyQuantity = null,
       actualIngredientsKg = Map.unmodifiable(actualIngredientsKg);

  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{
      'feed_id': feedId,
      'batch_date': _dateOnly(batchDate),
      if (formulaVersion != null) 'formula_version': formulaVersion,
      if (submissionToken != null) 'submission_token': submissionToken,
      if (remarks != null && remarks!.trim().isNotEmpty)
        'remarks': remarks!.trim(),
    };

    if (plannedKg case final planned?) {
      return {
        ...json,
        'formula_id': formulaId,
        'target_quantity': formatProductionKg(planned),
        'actual_output_kg': formatProductionKg(outputKg!),
        'recoverable_kg': formatProductionKg(recoverableKg!),
        'ingredients': [
          for (final entry in actualIngredientsKg!.entries)
            {
              'raw_material_id': entry.key,
              'actual_quantity_kg': formatProductionKg(entry.value),
            },
        ],
        if (lossReason != null) 'loss_reason': lossReason,
        if (lossRemarks != null && lossRemarks!.trim().isNotEmpty)
          'loss_remarks': lossRemarks!.trim(),
      };
    }

    if (unit == ProductionBatchUnit.sacks) {
      json['sacks'] = quantity;
    } else {
      json['target_quantity'] = quantity;
    }

    return json;
  }
}

class OrderLineItemRequest {
  final int? feedId;
  final int? rawMaterialId;
  final int? sellingOptionId;
  final double quantity;
  final double? unitPrice;

  const OrderLineItemRequest({
    this.feedId,
    this.rawMaterialId,
    this.sellingOptionId,
    required this.quantity,
    this.unitPrice,
  }) : assert((feedId == null) != (rawMaterialId == null)),
       assert(sellingOptionId == null || rawMaterialId != null);

  Map<String, dynamic> toJson() {
    return {
      if (feedId != null) 'feed_id': feedId,
      if (rawMaterialId != null) 'raw_material_id': rawMaterialId,
      if (sellingOptionId != null) 'selling_option_id': sellingOptionId,
      'quantity': quantity,
      if (unitPrice != null) 'unit_price': unitPrice,
    };
  }
}

class CreateOrderRequest {
  final DateTime orderDate;
  final List<OrderLineItemRequest> items;
  final int? customerId;
  final String? submissionToken;

  const CreateOrderRequest({
    required this.orderDate,
    required this.items,
    this.customerId,
    this.submissionToken,
  });

  Map<String, dynamic> toJson() {
    return {
      if (customerId != null) 'customer_id': customerId,
      if (submissionToken != null) 'submission_token': submissionToken,
      'order_date': _dateOnly(orderDate),
      'items': items.map((item) => item.toJson()).toList(growable: false),
    };
  }
}

class CompleteOrderSaleRequest {
  final DateTime saleDate;
  final double paymentAmount;
  final String paymentMethod;
  final String? submissionToken;

  const CompleteOrderSaleRequest({
    required this.saleDate,
    required this.paymentAmount,
    this.paymentMethod = 'cash',
    this.submissionToken,
  });

  Map<String, dynamic> toJson() {
    return {
      if (submissionToken != null) 'submission_token': submissionToken,
      'sale_date': _dateOnly(saleDate),
      'payment_method': paymentMethod,
      'payment_amount': paymentAmount,
    };
  }
}

class SaleLineItemRequest {
  final int? feedId;
  final int? rawMaterialId;
  final int? sellingOptionId;
  final String? unit;
  final double? quotedLaborCharge;
  final double quantity;
  final double unitPrice;

  const SaleLineItemRequest({
    this.feedId,
    this.rawMaterialId,
    this.sellingOptionId,
    this.unit,
    this.quotedLaborCharge,
    required this.quantity,
    required this.unitPrice,
  }) : assert((feedId == null) != (rawMaterialId == null)),
       assert(sellingOptionId == null || rawMaterialId != null);

  Map<String, dynamic> toJson() {
    return {
      if (feedId != null) 'feed_id': feedId,
      if (rawMaterialId != null) 'raw_material_id': rawMaterialId,
      if (sellingOptionId != null) 'selling_option_id': sellingOptionId,
      if (unit != null) 'unit': unit,
      if (unit != null || rawMaterialId != null) 'quoted_unit_price': unitPrice,
      if (quotedLaborCharge != null) 'quoted_labor_charge': quotedLaborCharge,
      'quantity': quantity,
      'unit_price': unitPrice,
    };
  }
}

class CreateWalkInSaleRequest {
  final DateTime saleDate;
  final double paymentAmount;
  final String paymentMethod;
  final List<SaleLineItemRequest> items;
  final String? submissionToken;

  const CreateWalkInSaleRequest({
    required this.saleDate,
    required this.paymentAmount,
    required this.items,
    this.paymentMethod = 'cash',
    this.submissionToken,
  });

  Map<String, dynamic> toJson() {
    return {
      'walk_in': true,
      'sale_date': _dateOnly(saleDate),
      'payment_method': paymentMethod,
      'payment_amount': paymentAmount,
      if (submissionToken != null) 'submission_token': submissionToken,
      'items': items.map((item) => item.toJson()).toList(growable: false),
    };
  }
}

String _dateOnly(DateTime value) {
  return value.toIso8601String().split('T').first;
}

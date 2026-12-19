class ProductionBatch {
  ProductionBatch.fromJson(Map<String, dynamic> json)
    : id = int.parse(json['id'].toString()),
      code = json['batch_code'] as String?,
      date = json['batch_date'] as String?,
      recordedAt = DateTime.tryParse(json['created_at']?.toString() ?? ''),
      voidedAt = DateTime.tryParse(json['voided_at']?.toString() ?? ''),
      producerName = json['producer_name'] as String?,
      feedName = json['feed_name'] as String?,
      category = json['category'] as String?,
      weightKg = json['total_weight']?.toString(),
      fullSacks = json['full_sacks'] == null
          ? null
          : int.parse(json['full_sacks'].toString()),
      remainingKg = json['remaining_kg']?.toString(),
      status = json['status'] as String,
      plannedKg = json['target_quantity']?.toString(),
      inputKg = json['actual_input_kg']?.toString(),
      recoverableKg = json['recoverable_kg']?.toString(),
      weightDifferenceKg = json['weight_difference_kg']?.toString(),
      lossKg = json['production_loss_kg']?.toString(),
      lossRate = json['loss_rate']?.toString(),
      yieldRate = json['yield_rate']?.toString(),
      expectedLossPercent = json['expected_loss_percent']?.toString(),
      lossReason = json['loss_reason']?.toString(),
      lossRemarks = json['loss_remarks']?.toString(),
      ingredientRemarks = json['remarks']?.toString(),
      formulaVersion = json['formula_version_number']?.toString(),
      hasMaterialSnapshot = json['raw_materials'] != null,
      inventoryMovements = (json['inventory_movements'] as List?)
          ?.cast<Map<String, dynamic>>()
          .map(ProductionInventoryMovement.fromJson)
          .toList(growable: false),
      materials = (json['raw_materials'] as List? ?? const [])
          .cast<Map<String, dynamic>>()
          .map(ProductionMaterialUsage.fromJson)
          .toList(growable: false);

  final int id;
  final String? code;
  final String? date;
  final DateTime? recordedAt;
  final DateTime? voidedAt;
  final String? producerName;
  final String? feedName;
  final String? category;
  final String? weightKg;
  final int? fullSacks;
  final String? remainingKg;
  final String status;
  final String? plannedKg;
  final String? inputKg;
  final String? recoverableKg;
  final String? weightDifferenceKg;
  final String? lossKg;
  final String? lossRate;
  final String? yieldRate;
  final String? expectedLossPercent;
  final String? lossReason;
  final String? lossRemarks;
  final String? ingredientRemarks;
  final String? formulaVersion;
  final bool hasMaterialSnapshot;
  final List<ProductionMaterialUsage> materials;
  final List<ProductionInventoryMovement>? inventoryMovements;

  String get reference => code ?? '#$id';
}

class ProductionInventoryMovement {
  ProductionInventoryMovement.fromJson(Map<String, dynamic> json)
    : material = json['material_name'] as String?,
      unit = json['unit'] as String?,
      before = json['stock_before'].toString(),
      after = json['stock_after'].toString();

  final String? material;
  final String? unit;
  final String before;
  final String after;
}

class ProductionMaterialUsage {
  ProductionMaterialUsage.summaryFromJson(Map<String, dynamic> json)
    : name = json['material_name'] as String?,
      quantity = json['total_used'] as String,
      unit = json['unit'] as String?,
      requiredQuantity = null;

  ProductionMaterialUsage.fromJson(Map<String, dynamic> json)
    : name = json['material_name'] as String?,
      quantity = json['deducted_quantity'].toString(),
      unit = json['unit'] as String?,
      requiredQuantity = json['required_quantity']?.toString();

  final String? name;
  final String quantity;
  final String? unit;
  final String? requiredQuantity;
}

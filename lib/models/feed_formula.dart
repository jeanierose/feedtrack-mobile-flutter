class FeedFormula {
  final int id;
  final int feedId;
  final String feedName;
  final double baseQuantity;
  final String baseUnit;
  final String? notes;
  final List<FeedFormulaItem> items;

  const FeedFormula({
    required this.id,
    required this.feedId,
    required this.feedName,
    required this.baseQuantity,
    required this.baseUnit,
    required this.items,
    this.notes,
  });

  factory FeedFormula.fromJson(Map<String, dynamic> json) {
    final items = json['items'];

    return FeedFormula(
      id: _readInt(json['id']),
      feedId: _readInt(json['feed_id']),
      feedName: json['feed_name']?.toString() ?? 'Feed product',
      baseQuantity: _readDouble(json['base_quantity']),
      baseUnit: json['base_unit']?.toString() ?? 'kg',
      notes: json['notes']?.toString(),
      items: items is List
          ? items
                .whereType<Map>()
                .map(
                  (item) =>
                      FeedFormulaItem.fromJson(Map<String, dynamic>.from(item)),
                )
                .toList(growable: false)
          : const [],
    );
  }
}

class FeedFormulaItem {
  final int id;
  final int rawMaterialId;
  final String materialName;
  final double quantityKg;
  final double currentStock;
  final String? unit;
  final double reorderLevel;

  const FeedFormulaItem({
    required this.id,
    required this.rawMaterialId,
    required this.materialName,
    required this.quantityKg,
    required this.currentStock,
    required this.reorderLevel,
    this.unit,
  });

  double requiredQuantityFor(double totalKg, {double baseQuantity = 100}) {
    if (baseQuantity <= 0) {
      return 0;
    }

    return quantityKg * (totalKg / baseQuantity);
  }

  factory FeedFormulaItem.fromJson(Map<String, dynamic> json) {
    return FeedFormulaItem(
      id: _readInt(json['id']),
      rawMaterialId: _readInt(json['raw_material_id']),
      materialName: json['material_name']?.toString() ?? 'Raw material',
      quantityKg: _readDouble(json['quantity_kg']),
      currentStock: _readDouble(json['current_stock']),
      unit: json['unit']?.toString(),
      reorderLevel: _readDouble(json['reorder_level']),
    );
  }
}

int _readInt(Object? value) {
  if (value is int) {
    return value;
  }

  final parsed = int.tryParse(value?.toString() ?? '');
  if (parsed == null) {
    throw const FormatException('Invalid feed formula id.');
  }

  return parsed;
}

double _readDouble(Object? value) {
  if (value is num) {
    return value.toDouble();
  }

  return double.tryParse(value?.toString() ?? '') ?? 0;
}

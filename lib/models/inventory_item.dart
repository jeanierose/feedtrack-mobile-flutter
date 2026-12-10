class InventoryItem {
  final int id;
  final String itemType;
  final String name;
  final String? category;
  final String? density;
  final String? supplierName;
  final double stockQuantity;
  final String? unit;
  final double reorderLevel;
  final bool hasReorderLevel;
  final String? status;
  final String? lastUpdated;

  const InventoryItem({
    required this.id,
    required this.itemType,
    required this.name,
    required this.stockQuantity,
    required this.reorderLevel,
    this.category,
    this.density,
    this.supplierName,
    this.hasReorderLevel = true,
    this.unit,
    this.status,
    this.lastUpdated,
  });

  bool get isCritical {
    return switch (status) {
      'out_of_stock' || 'low_stock' => true,
      'in_stock' => false,
      _ => stockQuantity <= reorderLevel || stockQuantity <= 0,
    };
  }

  String get displayStatus {
    return switch (status) {
      'out_of_stock' => 'OUT OF STOCK',
      'low_stock' => 'LOW STOCK',
      _ when stockQuantity <= 0 && isCritical => 'OUT OF STOCK',
      _ when isCritical => 'LOW STOCK',
      _ => 'OK',
    };
  }

  factory InventoryItem.fromJson(Map<String, dynamic> json) {
    return InventoryItem(
      id: _readInt(json['id']),
      itemType: json['item_type']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Inventory item',
      category: json['category']?.toString(),
      density: json['density']?.toString(),
      supplierName: json['supplier_name']?.toString(),
      stockQuantity: _readDouble(json['stock_quantity']),
      unit: json['unit']?.toString(),
      reorderLevel: json['reorder_level'] == null
          ? 0
          : _readDouble(json['reorder_level']),
      hasReorderLevel: json['reorder_level'] != null,
      status: json['status']?.toString(),
      lastUpdated: json['last_updated']?.toString(),
    );
  }

  static int _readInt(Object? value) {
    if (value is int) {
      return value;
    }

    final parsed = int.tryParse(value?.toString() ?? '');
    if (parsed == null) {
      throw const FormatException('Invalid inventory item id.');
    }

    return parsed;
  }

  static double _readDouble(Object? value) {
    final parsed = double.tryParse(value?.toString() ?? '');
    if (parsed == null || !parsed.isFinite) {
      throw const FormatException('Invalid inventory quantity.');
    }
    return parsed;
  }
}

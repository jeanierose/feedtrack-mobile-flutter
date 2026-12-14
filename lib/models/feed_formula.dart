import 'production_quantities.dart';

class FeedFormulaOption {
  FeedFormulaOption.fromJson(Map<String, dynamic> json)
    : id = _readInt(json['id']),
      name = json['name']?.toString() ?? 'Formulation',
      version = _readInt(json['version']),
      baseQuantityKg = _readKg(json['base_quantity']),
      revision =
          _readVersion(json['formula_version']) ??
          (throw const FormatException('Missing formulation revision.'));

  final int id;
  final String name;
  final int version;
  final int baseQuantityKg;
  final String revision;

  String get label =>
      '$name · v$version · ${formatProductionKg(baseQuantityKg)} kg';
}

class FeedFormula {
  final int id;
  final int feedId;
  final String feedName;
  final int baseQuantityKg;
  final String baseUnit;
  final String? notes;
  final String? version;
  final String? name;
  final int? versionNumber;
  final String? expectedLossPercent;
  final List<FeedFormulaItem> items;

  double get baseQuantity => baseQuantityKg / 1000;

  bool matchesOption(FeedFormulaOption option) =>
      option.id == id && option.revision == version;

  const FeedFormula._({
    required this.id,
    required this.feedId,
    required this.feedName,
    required this.baseQuantityKg,
    required this.baseUnit,
    required this.items,
    this.notes,
    this.version,
    this.name,
    this.versionNumber,
    this.expectedLossPercent,
  });

  factory FeedFormula.fromJson(Map<String, dynamic> json) {
    final items = json['items'];
    final baseQuantityKg = _readKg(json['base_quantity']);
    if (items is! List ||
        items.any((item) => item is! Map<String, dynamic>) ||
        baseQuantityKg <= 0) {
      throw const FormatException('Invalid feed formulation.');
    }

    return FeedFormula._(
      id: _readInt(json['id']),
      feedId: _readInt(json['feed_id']),
      feedName: json['feed_name']?.toString() ?? 'Feed product',
      baseQuantityKg: baseQuantityKg,
      baseUnit: json['base_unit']?.toString() ?? 'kg',
      notes: json['notes']?.toString(),
      version: _readVersion(json['formula_version']),
      name: json['name']?.toString(),
      versionNumber: json['version'] == null ? null : _readInt(json['version']),
      expectedLossPercent: json['expected_loss_percent']?.toString(),
      items: items
          .cast<Map<String, dynamic>>()
          .map(FeedFormulaItem.fromJson)
          .toList(growable: false),
    );
  }
}

class FeedFormulaItem {
  final int id;
  final int rawMaterialId;
  final String materialName;
  final int referenceKg;
  final int stockKg;
  final int? reservedStockKg;
  final int? availableStockKg;
  final String? unit;
  final int reorderKg;

  double get quantityKg => referenceKg / 1000;
  double get currentStock => stockKg / 1000;
  double get reorderLevel => reorderKg / 1000;

  int? get verifiedProductionAvailableKg {
    final reserved = reservedStockKg;
    final available = availableStockKg;
    final stockUnit = unit?.trim().toLowerCase();
    if (reserved == null ||
        available == null ||
        available != stockKg - reserved ||
        (stockUnit != null &&
            !const {'kg', 'kilogram', 'kilograms'}.contains(stockUnit))) {
      return null;
    }
    return available;
  }

  const FeedFormulaItem._({
    required this.id,
    required this.rawMaterialId,
    required this.materialName,
    required this.referenceKg,
    required this.stockKg,
    required this.reservedStockKg,
    required this.availableStockKg,
    required this.reorderKg,
    this.unit,
  });

  double requiredQuantityFor(double totalKg, {double baseQuantity = 100}) {
    if (baseQuantity <= 0) {
      return 0;
    }

    return quantityKg * (totalKg / baseQuantity);
  }

  factory FeedFormulaItem.fromJson(Map<String, dynamic> json) {
    final stock = _readKg(json['current_stock']);
    final reserved = json['reserved_stock'] == null
        ? null
        : _readKg(json['reserved_stock']);
    final suppliedAvailability = json['available_stock'];
    return FeedFormulaItem._(
      id: _readInt(json['id']),
      rawMaterialId: _readInt(json['raw_material_id']),
      materialName: json['material_name']?.toString() ?? 'Raw material',
      referenceKg: _readKg(json['quantity_kg']),
      stockKg: stock,
      reservedStockKg: reserved,
      availableStockKg: suppliedAvailability != null
          ? _readKg(suppliedAvailability, signed: true)
          : reserved != null
          ? stock - reserved
          : null,
      unit: json['unit']?.toString(),
      reorderKg: _readKg(json['reorder_level']),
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

int _readKg(Object? value, {bool signed = false}) {
  final text = value?.toString().replaceFirstMapped(
    RegExp(r'(\.\d{3})0+$'),
    (match) => match.group(1)!,
  );
  final negative = signed && text?.startsWith('-') == true;
  final weight = parseProductionKg(negative ? text!.substring(1) : text ?? '');
  if (weight == null) {
    throw const FormatException('Invalid feed formulation quantity.');
  }
  return negative ? -weight : weight;
}

String? _readVersion(Object? value) {
  if (value == null) return null;
  if (value is String && RegExp(r'^[a-f0-9]{64}$').hasMatch(value)) {
    return value;
  }
  throw const FormatException('Invalid formulation revision.');
}

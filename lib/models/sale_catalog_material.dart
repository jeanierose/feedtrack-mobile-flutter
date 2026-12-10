import 'cashier_amounts.dart';

class SaleCatalogMaterial {
  SaleCatalogMaterial.fromJson(Map<String, dynamic> json)
    : id = int.parse(json['id'].toString()),
      name = json['material_name'] as String,
      rawMaterialName = json['raw_material_name'] as String?,
      sellingOptionId = json['selling_option_id'] == null
          ? null
          : int.parse(json['selling_option_id'].toString()),
      optionName = json['option_name'] as String?,
      processingType = json['processing_type'] as String?,
      processingCharge = _amount(json['processing_charge_per_kg'] ?? 0),
      price = _amount(json['selling_price_per_kg']),
      labor = _amount(json['sale_labor_charge'] ?? 0),
      stock = _amount(json['stock_quantity']) {
    if (json['unit'] != 'kg' || price <= 0) {
      throw const FormatException('Invalid raw material selling price.');
    }
  }

  final int id;
  final String name;
  final String? rawMaterialName;
  final int? sellingOptionId;
  final String? optionName;
  final String? processingType;
  final int processingCharge;
  final int price;
  final int labor;
  final int stock;

  String get typeLabel => rawMaterialTypeLabel(processingType);

  static int _amount(Object? value) =>
      CashierAmounts.parse(value) ??
      (throw const FormatException('Invalid raw material amount.'));
}

String rawMaterialTypeLabel(String? processingType) => switch (processingType) {
  'cracking' => 'Cracked Raw Material',
  'milling' => 'Milled Raw Material',
  _ => 'Whole Raw Material',
};

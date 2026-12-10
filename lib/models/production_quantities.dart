final _kgPattern = RegExp(r'^(?:\d+(?:\.\d{1,3})?|\.\d{1,3})$');
const maxProductionMilliKg = 99999999999;

/// Stores quantities in thousandths of a kilogram, including on Flutter Web.
int? parseProductionKg(String value) {
  final text = value.trim();
  if (!_kgPattern.hasMatch(text)) return null;
  final parts = text.split('.');
  final whole = parts.first.isEmpty ? 0 : int.tryParse(parts.first);
  if (whole == null || whole > maxProductionMilliKg ~/ 1000) return null;
  final fraction = parts.length == 2 ? int.parse(parts[1].padRight(3, '0')) : 0;
  return whole * 1000 + fraction;
}

String formatProductionKg(int quantity) {
  final absolute = quantity.abs();
  final fraction = (absolute % 1000).toString().padLeft(3, '0');
  return '${quantity < 0 ? '-' : ''}${absolute ~/ 1000}.$fraction';
}

int? scaleIngredientKg(
  int referenceIngredient,
  int referenceBatch,
  int planned,
) {
  final numerator = BigInt.from(referenceIngredient) * BigInt.from(planned);
  final denominator = BigInt.from(referenceBatch);
  final scaled = (numerator + (denominator ~/ BigInt.two)) ~/ denominator;
  return scaled <= BigInt.from(maxProductionMilliKg) ? scaled.toInt() : null;
}

String productionPercentage(int part, int total) {
  final numerator = BigInt.from(part) * BigInt.from(10000);
  final denominator = BigInt.from(total);
  final hundredths = ((numerator + (denominator ~/ BigInt.two)) ~/ denominator)
      .toInt();
  return '${hundredths ~/ 100}.${(hundredths % 100).toString().padLeft(2, '0')}%';
}

const productionLossReasons = {
  'grinding': 'Grinding loss',
  'mixing': 'Mixing loss',
  'spillage': 'Material spillage',
  'moisture': 'Moisture loss',
  'handling': 'Transfer and handling loss',
  'equipment': 'Equipment residue',
  'packaging': 'Packaging loss',
  'other': 'Other / unidentified',
};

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

/// Mirrors Laravel's largest-remainder allocation for offline batch previews.
Map<int, int>? scaleProductionIngredients(
  Map<int, int> referenceIngredients,
  int referenceBatch,
  int planned,
) {
  if (referenceBatch <= 0 ||
      referenceBatch > maxProductionMilliKg ||
      planned <= 0 ||
      planned > maxProductionMilliKg) {
    return null;
  }
  final denominator = BigInt.from(referenceBatch);
  final target = BigInt.from(planned);
  final remainders = <({int materialId, BigInt remainder})>[];
  final requirements = <int, int>{};
  var numeratorTotal = BigInt.zero;
  var allocated = BigInt.zero;

  for (final MapEntry(:key, :value) in referenceIngredients.entries) {
    if (key <= 0 || value <= 0 || value > maxProductionMilliKg) return null;
    final numerator = BigInt.from(value) * target;
    final whole = numerator ~/ denominator;
    if (whole > BigInt.from(maxProductionMilliKg)) return null;
    requirements[key] = whole.toInt();
    remainders.add((
      materialId: key,
      remainder: numerator.remainder(denominator),
    ));
    numeratorTotal += numerator;
    allocated += whole;
  }
  final roundedTotal =
      (numeratorTotal + (denominator ~/ BigInt.two)) ~/ denominator;
  if (numeratorTotal < denominator * target ||
      roundedTotal > BigInt.from(maxProductionMilliKg)) {
    return null;
  }
  remainders.sort((a, b) {
    final byRemainder = b.remainder.compareTo(a.remainder);
    return byRemainder == 0
        ? a.materialId.compareTo(b.materialId)
        : byRemainder;
  });
  for (final allocation in remainders.take(
    (roundedTotal - allocated).toInt(),
  )) {
    requirements.update(allocation.materialId, (quantity) => quantity + 1);
  }
  return requirements.values.contains(0) ? null : requirements;
}

String productionPercentage(int part, int total) {
  final numerator = BigInt.from(part) * BigInt.from(10000);
  final denominator = BigInt.from(total);
  final hundredths = ((numerator + (denominator ~/ BigInt.two)) ~/ denominator)
      .toInt();
  return '${hundredths ~/ 100}.${(hundredths % 100).toString().padLeft(2, '0')}%';
}

class ProductionOutput {
  const ProductionOutput({
    required this.actualGrams,
    required this.formulatedGrams,
  });

  static const sackWeightGrams = 50000;

  final int actualGrams;
  final int formulatedGrams;

  int get differenceGrams => formulatedGrams - actualGrams;
  int get fullSacks => actualGrams ~/ sackWeightGrams;
  int get remainingGrams => actualGrams % sackWeightGrams;
  double get yieldPercent => actualGrams * 100 / formulatedGrams;
  String get formattedYield =>
      productionPercentage(actualGrams, formulatedGrams);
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

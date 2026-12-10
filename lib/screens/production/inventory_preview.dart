import '../../models/inventory_item.dart';

List<InventoryItem> productionInventoryPreview(List<InventoryItem> inventory) {
  // Rank stock inside each compatible unit. Unit groups have a stable order
  // so a large count of sacks is never ranked against kilograms.
  final ranked = inventory.map((item) {
    final unit = item.unit?.trim().toLowerCase() ?? '';
    final (group, factor) = switch (unit) {
      'kg' || 'kgs' || 'kilogram' || 'kilograms' => ('0:mass', 1.0),
      'g' || 'gram' || 'grams' => ('0:mass', .001),
      't' || 'tonne' || 'tonnes' => ('0:mass', 1000.0),
      'sack' || 'sacks' => ('1:sack', 1.0),
      '' => ('2:unknown', 0.0),
      _ => ('1:$unit', 1.0),
    };
    return (item: item, group: group, quantity: item.stockQuantity * factor);
  }).toList();
  ranked.sort((a, b) {
    final byUnit = a.group.compareTo(b.group);
    if (byUnit != 0) return byUnit;
    final byQuantity = b.quantity.compareTo(a.quantity);
    return byQuantity == 0 ? a.item.id.compareTo(b.item.id) : byQuantity;
  });
  return ranked.take(3).map((row) => row.item).toList(growable: false);
}

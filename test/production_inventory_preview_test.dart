import 'package:feedtrack_fluttermobile/models/inventory_item.dart';
import 'package:feedtrack_fluttermobile/screens/production/inventory_preview.dart';
import 'package:flutter_test/flutter_test.dart';

InventoryItem _stock(int id, double quantity, String unit) => InventoryItem(
  id: id,
  itemType: 'raw_material',
  name: 'Item $id',
  stockQuantity: quantity,
  unit: unit,
  reorderLevel: 0,
);

void main() {
  test('inventory preview ranks compatible stock with stable ties', () {
    final inventory = [
      _stock(10, 5000, 'sacks'),
      _stock(8, 42, 'kg'),
      _stock(4, 42000, 'grams'),
      _stock(6, .5, 'tonnes'),
      _stock(2, 10, 'kg'),
    ];
    expect(productionInventoryPreview(inventory).map((item) => item.id), [
      6,
      4,
      8,
    ]);
    expect(inventory.first.id, 10);
  });

  test(
    'inventory preview uses available rows and keeps incompatible units',
    () {
      final inventory = [_stock(1, 100, 'sacks'), _stock(2, 1, 'kg')];
      expect(productionInventoryPreview(inventory).map((item) => item.id), [
        2,
        1,
      ]);
    },
  );
}

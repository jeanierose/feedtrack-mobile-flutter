import 'package:feedtrack_fluttermobile/models/inventory_item.dart';
import 'package:feedtrack_fluttermobile/models/load_status.dart';
import 'package:feedtrack_fluttermobile/providers/inventory_provider.dart';
import 'package:feedtrack_fluttermobile/services/inventory_service.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeInventoryService extends InventoryService {
  int inventoryCalls = 0;
  int alertCalls = 0;

  @override
  Future<List<InventoryItem>> getInventory() async {
    inventoryCalls++;
    return const [
      InventoryItem(
        id: 1,
        itemType: 'feed',
        name: 'Hog Starter',
        stockQuantity: 30,
        reorderLevel: 10,
        unit: 'sack',
      ),
    ];
  }

  @override
  Future<List<InventoryItem>> getCriticalAlerts() async {
    alertCalls++;
    return const [
      InventoryItem(
        id: 2,
        itemType: 'raw_material',
        name: 'Corn',
        stockQuantity: 5,
        reorderLevel: 20,
        unit: 'kg',
        status: 'low_stock',
      ),
    ];
  }
}

void main() {
  test('loads inventory list and critical alerts separately', () async {
    final service = FakeInventoryService();
    final provider = InventoryProvider(inventoryService: service);

    await provider.loadInventory();
    await provider.loadCriticalAlerts();

    expect(service.inventoryCalls, 1);
    expect(service.alertCalls, 1);
    expect(provider.inventoryStatus, LoadStatus.success);
    expect(provider.alertStatus, LoadStatus.success);
    expect(provider.items.single.name, 'Hog Starter');
    expect(provider.criticalAlerts.single.displayStatus, 'LOW STOCK');
  });
}

import 'account_notifier.dart';

import '../api/api_exception.dart';
import '../models/inventory_item.dart';
import '../models/load_status.dart';
import '../services/inventory_service.dart';

class InventoryProvider extends AccountNotifier {
  final InventoryService inventoryService;

  InventoryProvider({InventoryService? inventoryService})
    : inventoryService = inventoryService ?? InventoryService();

  LoadStatus inventoryStatus = LoadStatus.initial;
  LoadStatus alertStatus = LoadStatus.initial;
  List<InventoryItem> items = const [];
  List<InventoryItem> criticalAlerts = const [];
  String? inventoryError;
  String? alertError;
  Future<void>? _inventoryFlight;
  Future<void>? _alertFlight;

  Future<void> loadInventory() =>
      _inventoryFlight ??= Future<void>.microtask(_loadInventory)
          .whenComplete(() => _inventoryFlight = null);

  Future<void> reloadInventoryAfterAction() async {
    await _inventoryFlight;
    await loadInventory();
  }

  Future<void> _loadInventory() async {
    inventoryStatus = LoadStatus.loading;
    inventoryError = null;
    notifyListeners();

    try {
      items = await inventoryService.getInventory();
      inventoryStatus = items.isEmpty ? LoadStatus.empty : LoadStatus.success;
    } catch (exception) {
      inventoryStatus = LoadStatus.error;
      inventoryError = _messageFor(exception);
    } finally {
      notifyListeners();
    }
  }

  Future<void> loadCriticalAlerts() =>
      _alertFlight ??= Future<void>.microtask(_loadCriticalAlerts)
          .whenComplete(() => _alertFlight = null);

  Future<void> reloadAlertsAfterAction() async {
    await _alertFlight;
    await loadCriticalAlerts();
  }

  Future<void> _loadCriticalAlerts() async {
    alertStatus = LoadStatus.loading;
    alertError = null;
    notifyListeners();

    try {
      criticalAlerts = await inventoryService.getCriticalAlerts();
      alertStatus = criticalAlerts.isEmpty
          ? LoadStatus.empty
          : LoadStatus.success;
    } catch (exception) {
      alertStatus = LoadStatus.error;
      alertError = _messageFor(exception);
    } finally {
      notifyListeners();
    }
  }

  String _messageFor(Object exception) {
    if (exception is ApiException) {
      return exception.message;
    }

    return exception.toString().replaceFirst('Exception: ', '');
  }
}

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../models/cashier_amounts.dart';
import '../models/feed_product.dart';
import '../services/feed_service.dart';
import '../services/inventory_service.dart';
import '../services/order_service.dart';
import '../services/production_batch_service.dart';
import '../services/sale_service.dart';
import '../services/service_request_service.dart';
import 'offline_operation.dart';
import 'offline_reads.dart';
import 'offline_store.dart';

typedef CatalogSnapshot = ({
  int id,
  double? price,
  double? stock,
  String? unit,
});

Json catalogExpectations(Iterable<CatalogSnapshot> rows) => {
  'items': [for (final row in rows) _catalogEntry(row)],
};

Json _catalogEntry(CatalogSnapshot row) {
  final price = row.price;
  final stock = row.stock;
  final unit = row.unit;
  if (price == null ||
      !price.isFinite ||
      stock == null ||
      !stock.isFinite ||
      unit == null ||
      unit.trim().isEmpty) {
    throw const ApiException(
      'A price, selling unit, or stock quantity is unavailable. Refresh the product catalog.',
    );
  }
  return {
    'feed_id': row.id,
    'price': price.toStringAsFixed(2),
    'stock': stock.toStringAsFixed(2),
    'unit': unit,
  };
}

CatalogSnapshot catalogSnapshot(FeedProduct feed) => (
  id: feed.id,
  price: feed.price,
  stock: feed.stockQuantity,
  unit: feed.unit,
);

class OfflineReview {
  const OfflineReview({
    required this.expectations,
    required this.lines,
    required this.oldTotal,
    required this.total,
    required this.problem,
  });

  final Json expectations;
  final List<String> lines;
  final double oldTotal;
  final double total;
  final String? problem;
}

class OfflineGateway {
  OfflineGateway(ApiClient client)
    : _sales = SaleService(apiClient: client),
      _batches = ProductionBatchService(apiClient: client),
      _orders = OrderService(apiClient: client),
      _requests = ServiceRequestService(apiClient: client),
      _feeds = FeedService(apiClient: client),
      _inventory = InventoryService(apiClient: client);

  final SaleService _sales;
  final ProductionBatchService _batches;
  final OrderService _orders;
  final ServiceRequestService _requests;
  final FeedService _feeds;
  final InventoryService _inventory;

  Future<SyncReceipt> send(OfflineOperation operation) async {
    switch (operation.kind) {
      case OfflineKind.batch:
        final batch = await _batches.createBatchReceipt(operation.payload);
        final reference = batch.code ?? 'Batch #${batch.id}';
        final weight = batch.weightKg;
        return SyncReceipt(
          batch.id,
          label: weight == null ? reference : '$reference · $weight kg',
        );
      case OfflineKind.sale:
        final id = await _sales.createWalkInSalePayload(operation.payload);
        return SyncReceipt(id, label: 'Sale #$id');
      case OfflineKind.customerOrder:
        final order = await _orders.submitOrderConfirmation(operation.payload);
        return SyncReceipt(
          order.id,
          label: order.details?.orderNumber,
          total: order.details?.totalAmount,
          status: order.details?.orderStatus,
        );
      case OfflineKind.serviceRequest:
        final request = await _requests.submit(operation.payload);
        return SyncReceipt(
          request.id,
          label: request.requestNumber,
          status: request.status,
        );
    }
  }

  Future<void> refresh(OfflineOperation saved) async {
    switch (saved.kind) {
      case OfflineKind.batch:
        await Future.wait([
          _batches.getBatches(page: 1),
          _inventory.getInventory(),
          _inventory.getCriticalAlerts(),
          _feeds.getFeeds(),
        ]);
      case OfflineKind.sale:
        await Future.wait([
          _sales.getSales(),
          _sales.getReceipt(saved.serverId!),
          _inventory.getInventory(),
          _feeds.getFeeds(),
        ]);
      case OfflineKind.customerOrder:
        await Future.wait([
          _orders.getOrders(),
          _orders.getOrder(saved.serverId!),
          _feeds.getFeeds(),
        ]);
      case OfflineKind.serviceRequest:
        await _requests.history();
    }
  }

  Future<OfflineReview> review(OfflineOperation draft) async {
    final feeds = await OfflineReads.live(_feeds.getFeeds);
    final products = {for (final feed in feeds) feed.id: feed};
    final expected =
        (draft.payload['offline_expectations'] as Map)['items'] as List;
    final previous = {
      for (final item in expected.cast<Map>()) item['feed_id']: item,
    };
    final lines = <String>[];
    final snapshots = <CatalogSnapshot>[];
    var oldCents = 0;
    var totalCents = 0;
    String? problem;

    for (final item in (draft.payload['items'] as List).cast<Map>()) {
      final id = int.parse(item['feed_id'].toString());
      final quantity = double.parse(item['quantity'].toString());
      final old = previous[id]!;
      final oldPrice = double.parse(old['price'].toString());
      oldCents += _lineCents(oldPrice, quantity);
      final feed = products[id];
      if (feed == null ||
          feed.price == null ||
          feed.stockQuantity == null ||
          feed.unit == null) {
        problem = 'A product is no longer available. Adjust the transaction in its original form.';
        lines.add('Product #$id is unavailable.');
        continue;
      }
      final price = feed.price!;
      final stock = feed.stockQuantity!;
      totalCents += _lineCents(price, quantity);
      snapshots.add(catalogSnapshot(feed));
      lines.add(
        '${feed.name}\n'
        '$quantity ${feed.unit} at PHP ${price.toStringAsFixed(2)} per ${feed.unit}\n'
        'Previous price PHP ${oldPrice.toStringAsFixed(2)} per ${old['unit']}. '
        'Stock $stock ${feed.unit} (was ${old['stock']} ${old['unit']}).',
      );
      if (stock < quantity) {
        problem = 'Available stock does not cover the requested quantity.';
      }
      if (feed.unit != old['unit']) {
        problem = 'The selling unit changed. Prepare a new draft with the correct quantity and unit.';
      }
    }
    if (draft.kind == OfflineKind.sale) {
      final amount = CashierAmounts.parse(draft.payload['payment_amount']);
      if (amount == null || amount < totalCents) {
        problem = 'The entered payment does not cover the current total. Prepare a new draft with the correct payment.';
      }
    }

    return OfflineReview(
      expectations: catalogExpectations(snapshots),
      lines: lines,
      oldTotal: oldCents / 100,
      total: totalCents / 100,
      problem: problem,
    );
  }

  // Laravel truncates each two-decimal line total to centavos before adding.
  static int _lineCents(double price, double quantity) =>
      CashierAmounts.lineTotal(
        CashierAmounts.parse(price) ?? (throw ApiException.invalidResponse),
        CashierAmounts.parse(quantity) ?? (throw ApiException.invalidResponse),
      );
}

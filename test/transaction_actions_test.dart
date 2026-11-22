import 'package:feedtrack_fluttermobile/models/load_status.dart';
import 'package:feedtrack_fluttermobile/models/transaction_requests.dart';
import 'package:feedtrack_fluttermobile/providers/order_provider.dart';
import 'package:feedtrack_fluttermobile/providers/production_batch_provider.dart';
import 'package:feedtrack_fluttermobile/providers/sale_provider.dart';
import 'package:feedtrack_fluttermobile/services/order_service.dart';
import 'package:feedtrack_fluttermobile/services/production_batch_service.dart';
import 'package:feedtrack_fluttermobile/services/sale_service.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeProductionBatchService extends ProductionBatchService {
  ProductionBatchRequest? lastRequest;

  @override
  Future<int> createBatch(ProductionBatchRequest request) async {
    lastRequest = request;
    return 12;
  }
}

class FakeOrderService extends OrderService {
  CreateOrderRequest? createdOrder;
  int? statusOrderId;
  String? deliveryStatus;
  int? saleOrderId;
  CompleteOrderSaleRequest? completeSaleRequest;

  @override
  Future<int> createOrder(CreateOrderRequest request) async {
    createdOrder = request;
    return 25;
  }

  @override
  Future<void> updateDeliveryStatus({
    required int orderId,
    required String deliveryStatus,
  }) async {
    statusOrderId = orderId;
    this.deliveryStatus = deliveryStatus;
  }

  @override
  Future<int> completeSale({
    required int orderId,
    required CompleteOrderSaleRequest request,
  }) async {
    saleOrderId = orderId;
    completeSaleRequest = request;
    return 9;
  }
}

class FakeSaleService extends SaleService {
  CreateWalkInSaleRequest? lastRequest;

  @override
  Future<int> createWalkInSale(CreateWalkInSaleRequest request) async {
    lastRequest = request;
    return 31;
  }
}

void main() {
  test('production batch request sends sacks only when unit is sacks', () {
    final request = ProductionBatchRequest(
      feedId: 7,
      batchDate: DateTime(2026, 9, 13),
      quantity: 3,
      unit: ProductionBatchUnit.sacks,
      remarks: 'Mobile batch',
    );

    expect(request.toJson(), {
      'feed_id': 7,
      'batch_date': '2026-09-13',
      'sacks': 3.0,
      'remarks': 'Mobile batch',
    });
  });

  test('walk-in sale request matches Laravel sale payload', () {
    final request = CreateWalkInSaleRequest(
      saleDate: DateTime(2026, 9, 13),
      paymentAmount: 2000,
      paymentMethod: 'cash',
      items: const [
        SaleLineItemRequest(feedId: 7, quantity: 2, unitPrice: 950),
      ],
    );

    expect(request.toJson(), {
      'walk_in': true,
      'sale_date': '2026-09-13',
      'payment_method': 'cash',
      'payment_amount': 2000.0,
      'items': [
        {'feed_id': 7, 'quantity': 2.0, 'unit_price': 950.0},
      ],
    });
  });

  test('production provider exposes success state after create', () async {
    final service = FakeProductionBatchService();
    final provider = ProductionBatchProvider(productionBatchService: service);
    final request = ProductionBatchRequest(
      feedId: 7,
      batchDate: DateTime(2026, 9, 13),
      quantity: 100,
      unit: ProductionBatchUnit.kilograms,
    );

    final id = await provider.createBatch(request);

    expect(id, 12);
    expect(service.lastRequest, request);
    expect(provider.status, LoadStatus.success);
    expect(provider.createdBatchId, 12);
  });

  test('order provider can create orders and update delivery status', () async {
    final service = FakeOrderService();
    final provider = OrderProvider(orderService: service);

    final orderId = await provider.createOrder(
      CreateOrderRequest(
        orderDate: DateTime(2026, 9, 13),
        items: const [
          OrderLineItemRequest(feedId: 7, quantity: 2, unitPrice: 950),
        ],
      ),
    );
    await provider.updateDeliveryStatus(orderId: orderId, completed: true);

    expect(orderId, 25);
    expect(service.createdOrder?.items.single.feedId, 7);
    expect(service.statusOrderId, 25);
    expect(service.deliveryStatus, 'completed');
    expect(provider.actionStatus, LoadStatus.success);
  });

  test('sale provider creates walk-in sale', () async {
    final service = FakeSaleService();
    final provider = SaleProvider(saleService: service);

    final saleId = await provider.createWalkInSale(
      CreateWalkInSaleRequest(
        saleDate: DateTime(2026, 9, 13),
        paymentAmount: 2000,
        paymentMethod: 'cash',
        items: const [
          SaleLineItemRequest(feedId: 7, quantity: 2, unitPrice: 950),
        ],
      ),
    );

    expect(saleId, 31);
    expect(service.lastRequest?.items.single.quantity, 2);
    expect(provider.status, LoadStatus.success);
  });
}

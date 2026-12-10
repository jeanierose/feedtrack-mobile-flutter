import 'dart:async';

import 'package:dio/dio.dart';
import 'package:feedtrack_fluttermobile/api/api_client.dart';
import 'package:feedtrack_fluttermobile/api/api_exception.dart';
import 'package:feedtrack_fluttermobile/models/order_summary.dart';
import 'package:feedtrack_fluttermobile/models/transaction_requests.dart';
import 'package:feedtrack_fluttermobile/providers/feed_provider.dart';
import 'package:feedtrack_fluttermobile/providers/order_provider.dart';
import 'package:feedtrack_fluttermobile/services/feed_service.dart';
import 'package:feedtrack_fluttermobile/services/order_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _OrderService extends OrderService {
  final saved = Completer<OrderSummary>();
  int submissions = 0;

  @override
  Future<OrderSummary> submitOrder(CreateOrderRequest request) {
    submissions++;
    return saved.future;
  }
}

void main() {
  final request = CreateOrderRequest(
    orderDate: DateTime(2026, 11, 25),
    items: const [OrderLineItemRequest(feedId: 7, quantity: 2)],
    submissionToken: '8b3c5c77-dda6-4dae-b9ef-a7afaba81111',
  );

  test('customer request sends product and quantity with its retry token', () {
    expect(request.toJson(), {
      'order_date': '2026-11-25',
      'submission_token': '8b3c5c77-dda6-4dae-b9ef-a7afaba81111',
      'items': [
        {'feed_id': 7, 'quantity': 2.0},
      ],
    });
  });

  test(
    'customer catalog keeps raw material options distinct from feeds',
    () async {
      final client = ApiClient();
      client.dio.interceptors.clear();
      client.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            expect(options.path, '/customer/catalog');
            handler.resolve(
              Response(
                requestOptions: options,
                data: {
                  'feeds': [
                    {'id': 7, 'feed_name': 'Hog Starter', 'price': '20.00'},
                  ],
                  'raw_materials': [
                    {
                      'id': 7,
                      'selling_option_id': 13,
                      'material_name': 'Cracked Corn',
                      'option_name': 'Cracked Corn',
                      'processing_type': 'cracking',
                      'processing_charge_per_kg': '1.50',
                      'sale_labor_charge': '0.00',
                      'selling_price_per_kg': '20.25',
                      'stock_quantity': '3.50',
                      'unit': 'kg',
                    },
                  ],
                },
              ),
            );
          },
        ),
      );
      final catalog = FeedProvider(
        feedService: FeedService(apiClient: client),
        customerCatalog: true,
      );
      addTearDown(catalog.dispose);
      await catalog.loadFeeds();
      expect(catalog.feeds.single.id, 7);
      final option = catalog.rawMaterials.single;
      expect(option.id, 7);
      expect(option.sellingOptionId, 13);
      expect(option.price, 2025);
      expect(option.stock, 350);
      expect(option.processingCharge, 150);
      expect(option.typeLabel, 'Cracked Raw Material');

      expect(
        const OrderLineItemRequest(
          rawMaterialId: 7,
          sellingOptionId: 13,
          quantity: 1.25,
        ).toJson(),
        {'raw_material_id': 7, 'selling_option_id': 13, 'quantity': 1.25},
      );
    },
  );

  test('customer catalog can read feeds from an older server', () async {
    final client = ApiClient();
    client.dio.interceptors.clear();
    final paths = <String>[];
    client.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          paths.add(options.path);
          if (options.path == '/customer/catalog') {
            handler.reject(
              DioException.badResponse(
                statusCode: 404,
                requestOptions: options,
                response: Response(requestOptions: options, statusCode: 404),
              ),
            );
            return;
          }
          handler.resolve(
            Response(
              requestOptions: options,
              data: [
                {'id': 7, 'feed_name': 'Hog Starter'},
              ],
            ),
          );
        },
      ),
    );
    final catalog = await FeedService(apiClient: client).getCustomerCatalog();
    expect(paths, ['/customer/catalog', '/feeds']);
    expect(catalog.feeds.single.id, 7);
    expect(catalog.materials, isEmpty);
  });

  test(
    'concurrent checkout submits once and returns the saved order',
    () async {
      final service = _OrderService();
      final provider = OrderProvider(orderService: service);
      addTearDown(provider.dispose);

      final pending = provider.submitOrder(request);
      await expectLater(provider.submitOrder(request), throwsStateError);
      expect(service.submissions, 1);

      const saved = OrderSummary(
        id: 42,
        orderNumber: 'ORD-0042',
        customerName: 'Customer',
        orderStatus: 'pending',
        paymentStatus: 'pending',
        totalAmount: 150,
        items: [],
      );
      service.saved.complete(saved);
      expect(await pending, same(saved));
    },
  );

  test(
    'failed checkout exposes the API error and leaves history empty',
    () async {
      final service = _OrderService();
      final provider = OrderProvider(orderService: service);
      addTearDown(provider.dispose);
      final pending = provider.submitOrder(request);
      final result = expectLater(pending, throwsA(isA<ApiException>()));
      service.saved.completeError(const ApiException('Insufficient stock.'));
      await result;
      expect(provider.actionError, 'Insufficient stock.');
      expect(provider.orders, isEmpty);
    },
  );
}

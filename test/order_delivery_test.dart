import 'package:dio/dio.dart';
import 'package:feedtrack_fluttermobile/api/api_client.dart';
import 'package:feedtrack_fluttermobile/models/order_summary.dart';
import 'package:feedtrack_fluttermobile/providers/order_provider.dart';
import 'package:feedtrack_fluttermobile/services/order_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sale completion and physical delivery have independent states', () {
    final order = OrderSummary.fromJson({
      'id': 42,
      'total_amount': '250.00',
      'order_status': 'completed',
      'payment_status': 'completed',
      'delivery_status': 'pending',
      'can_confirm_delivery': true,
    });
    expect(order.isPaid, isTrue);
    expect(order.isDelivered, isFalse);
    expect(order.canConfirmDelivery, isTrue);
  });

  test('physical confirmation uses its own endpoint', () async {
    final client = ApiClient();
    client.dio.interceptors.clear();
    client.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          expect(options.method, 'PATCH');
          expect(options.path, '/orders/42/delivery');
          handler.resolve(
            Response(
              requestOptions: options,
              data: {
                'data': {
                  'id': 42,
                  'delivery_status': 'delivered',
                  'delivered_at': '2026-11-25T01:00:00Z',
                },
              },
            ),
          );
        },
      ),
    );
    final provider = OrderProvider(
      orderService: OrderService(apiClient: client),
    );
    addTearDown(provider.dispose);
    await provider.confirmDelivery(42);
  });
}

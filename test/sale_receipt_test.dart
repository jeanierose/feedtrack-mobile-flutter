import 'package:dio/dio.dart';
import 'package:feedtrack_fluttermobile/api/api_client.dart';
import 'package:feedtrack_fluttermobile/api/api_exception.dart';
import 'package:feedtrack_fluttermobile/models/transaction_requests.dart';
import 'package:feedtrack_fluttermobile/screens/cashier/sale_receipt_dialog.dart';
import 'package:feedtrack_fluttermobile/services/sale_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('downloads only the confirmed order receipt PDF', () async {
    final client = ApiClient();
    client.dio.interceptors.clear();
    client.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          expect(options.method, 'GET');
          expect(options.responseType, ResponseType.bytes);
          final authorized = options.path == '/orders/13/receipt.pdf';
          handler.resolve(
            Response<List<int>>(
              requestOptions: options,
              data: (authorized ? '%PDF-1.7' : '{"error":"invalid"}').codeUnits,
              headers: Headers.fromMap({
                'content-type': [
                  authorized ? 'application/pdf' : 'application/json',
                ],
              }),
            ),
          );
        },
      ),
    );
    final service = SaleService(apiClient: client);

    expect(
      String.fromCharCodes(await service.downloadOrderReceipt(13)),
      '%PDF-1.7',
    );
    await expectLater(
      service.downloadOrderReceipt(14),
      throwsA(isA<ApiException>()),
    );
  });

  test('mixed sale rows carry distinct identifiers and quoted charges', () {
    const line = SaleLineItemRequest(
      rawMaterialId: 7,
      sellingOptionId: 13,
      unit: 'kg',
      quantity: 2,
      unitPrice: 15,
      quotedLaborCharge: 4,
    );

    expect(line.toJson(), {
      'raw_material_id': 7,
      'selling_option_id': 13,
      'unit': 'kg',
      'quantity': 2,
      'unit_price': 15,
      'quoted_unit_price': 15,
      'quoted_labor_charge': 4,
    });
  });

  testWidgets('reopens a saved receipt with persisted amounts through GET', (
    tester,
  ) async {
    final calls = <String>[];
    final client = ApiClient();
    client.dio.interceptors.clear();
    client.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          calls.add('${options.method} ${options.path}');
          handler.resolve(
            Response(
              requestOptions: options,
              data: {
                'data': {
                  'id': 5,
                  'receipt_number': 'SALE-5',
                  'order_number': 'ORD-0013',
                  'customer_name': 'Walk-in customer',
                  'sale_date': '2026-11-25',
                  'recorded_at': '2026-11-25T03:00:00Z',
                  'total_amount': '80.00',
                  'payment_method': 'cash',
                  'payment_amount': '90.00',
                  'change_amount': '10.00',
                  'cashier': 'Maria Cruz',
                  'items': [
                    {
                      'feed_name': 'Hog Starter',
                      'quantity': '2.00',
                      'unit': 'kg',
                      'unit_price': '20.00',
                      'line_total': '40.00',
                    },
                    {
                      'item_name': 'Cracked Corn',
                      'raw_material_id': 7,
                      'selling_option_id': 13,
                      'option_name': 'Cracked Corn',
                      'processing_type': 'cracking',
                      'processing_charge_per_kg': '1.50',
                      'quantity': '2.00',
                      'unit': 'kg',
                      'unit_price': '20.00',
                      'line_total': '40.00',
                    },
                  ],
                },
              },
            ),
          );
        },
      ),
    );
    final service = SaleService(apiClient: client);
    final receipt = await tester.runAsync(() => service.getReceipt(5));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SaleReceiptDialog(receipt: receipt!)),
      ),
    );

    expect(calls, ['GET /sales/5']);
    expect(find.text('SALE-5'), findsOneWidget);
    expect(find.text('Order: ORD-0013'), findsOneWidget);
    expect(find.textContaining('PHP 90.00'), findsOneWidget);
    expect(find.textContaining('PHP 10.00'), findsOneWidget);
    expect(find.textContaining('Maria Cruz'), findsOneWidget);
    expect(find.text('Cracked Corn'), findsOneWidget);
    expect(find.text('Cracked Raw Material'), findsOneWidget);
    expect(find.text('Processing Included: PHP 1.50 per kg'), findsOneWidget);
  });
}

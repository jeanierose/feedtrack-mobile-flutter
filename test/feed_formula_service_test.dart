import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:feedtrack_fluttermobile/api/api_client.dart';
import 'package:feedtrack_fluttermobile/services/feed_formula_service.dart';
import 'package:feedtrack_fluttermobile/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeStorageService extends StorageService {
  @override
  Future<String?> getToken() async => null;
}

class _FakeDioAdapter implements HttpClientAdapter {
  _FakeDioAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  RequestOptions? lastOptions;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastOptions = options;
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Map<String, dynamic> data, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(data),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  test('loads feed formula from the Laravel formula endpoint', () async {
    final apiClient = ApiClient(storageService: _FakeStorageService());
    final adapter = _FakeDioAdapter((options) async {
      return _jsonResponse({
        'data': {
          'id': 3,
          'feed_id': 7,
          'feed_name': 'Hog Starter',
          'base_quantity': '100.00',
          'base_unit': 'kg',
          'notes': 'Starter formula',
          'items': [
            {
              'id': 9,
              'raw_material_id': 2,
              'material_name': 'Corn',
              'quantity_kg': '55.00',
              'current_stock': '500.00',
              'unit': 'kg',
              'reorder_level': '100.00',
            },
          ],
        },
      });
    });
    apiClient.dio.httpClientAdapter = adapter;

    final formula = await FeedFormulaService(apiClient: apiClient)
        .getFormula(7);

    expect(adapter.lastOptions?.method, 'GET');
    expect(adapter.lastOptions?.path, '/feed-formulas/7');
    expect(formula.feedName, 'Hog Starter');
    expect(formula.baseQuantity, 100);
    expect(formula.items.single.materialName, 'Corn');
    expect(formula.items.single.requiredQuantityFor(200), 110);
    expect(formula.items.single.currentStock, 500);
  });
}

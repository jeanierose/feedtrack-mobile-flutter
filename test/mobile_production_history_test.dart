import 'package:dio/dio.dart';
import 'package:feedtrack_fluttermobile/api/api_client.dart';
import 'package:feedtrack_fluttermobile/api/api_exception.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_history_record.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_sync_response.dart';
import 'package:feedtrack_fluttermobile/services/mobile_production_api_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'mobile_production_api_service_test.dart' show receiptBody, receiptTime;
import 'mobile_production_lifecycle_test.dart'
    show LifecycleFixture, InterruptibleStorage;
import 'production_formulation_cache_test.dart'
    show FixtureProductionSession, token;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('authorized history validates page identity and preserves read-only evidence', () async {
    final fixture = LifecycleFixture(InterruptibleStorage());
    await fixture.cacheRecipe();
    final local = await fixture.service.createProduction(fixture.request());
    final operation = (await fixture.store.allOperations()).single;
    final central = productionObject(
      receiptBody(operation, operation)['data'],
    )['production'];
    final serverOp = <String, Object?>{
      'operation_uuid': operation.operationUuid,
      'sequence_number': 1,
      'action': 'create',
      'status': 'applied',
      'payload': operation.immutablePayload,
      'device_recorded_at': operation.deviceTimestamp,
      'server_received_at': receiptTime,
      'applied_at': receiptTime,
      'conflict_code': null,
    };
    final record = <String, Object?>{
      'client_batch_uuid': operation.clientBatchUuid,
      'production_id': 17,
      'last_applied_sequence': 1,
      'next_sequence': 2,
      'sync_status': 'applied',
      'creation_payload': operation.immutablePayload,
      'created_at': receiptTime,
      'updated_at': receiptTime,
      'production': central,
      'conflict': null,
      'operations': [serverOp],
    };
    final body = <String, Object?>{
      'success': true,
      'data': [record],
      'current_page': 2,
      'next_page': null,
      'server_time': receiptTime,
    };
    final api = ApiClient(storageService: FixtureProductionSession());
    addTearDown(() => api.dio.close(force: true));
    api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          expect(options.uri.path, '/api/production-lifecycle/batches');
          expect(options.uri.queryParameters['page'], '2');
          expect(options.method, 'GET');
          expect(options.headers['Authorization'], 'Bearer $token');
          handler.resolve(
            Response(requestOptions: options, statusCode: 200, data: body),
          );
        },
      ),
    );
    final service = MobileProductionApiService(api: api);
    final page = await service.history(2, token: token);
    expect(page.nextPage, isNull);
    expect(page.items.single.matchesLocal(local, [operation]), isTrue);
    expect(page.items.single.production?.id, 17);
    expect((await fixture.store.allOperations()).single.delivery.attempts, 0);
    serverOp['operation_uuid'] = '109c035c-69d1-4b25-b223-021affb9752c';
    expect(
      (await service.history(
        2,
        token: token,
      )).items.single.matchesLocal(local, [operation]),
      isFalse,
    );
    body['data'] = [record, record];
    await expectLater(
      service.history(2, token: token),
      throwsA(same(ApiException.invalidResponse)),
    );
    body['data'] = [record];
    body['current_page'] = 1;
    expect(
      () => MobileProductionHistoryPage.parse(body, 2),
      throwsFormatException,
    );
  });
}

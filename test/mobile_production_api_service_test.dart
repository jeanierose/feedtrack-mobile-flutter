import 'package:dio/dio.dart';
import 'package:feedtrack_fluttermobile/api/api_client.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_operation.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_status.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_sync_response.dart';
import 'package:feedtrack_fluttermobile/models/production_quantities.dart';
import 'package:feedtrack_fluttermobile/services/mobile_production_api_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'mobile_production_lifecycle_test.dart'
    show LifecycleFixture, InterruptibleStorage;
import 'production_formulation_cache_test.dart'
    show FixtureProductionSession, token;

const receiptTime = '2026-12-13T02:00:00+00:00';

ProductionJson receiptBody(
  MobileProductionOperation operation,
  MobileProductionOperation creation,
) {
  final p = creation.immutablePayload;
  final local = creation.localEvidence!;
  final status = operation.action.resultStatus;
  final completed = status == MobileProductionStatus.completed;
  final cancelled = status == MobileProductionStatus.cancelled;
  final started = status != MobileProductionStatus.pending && !cancelled;
  final finished =
      status == MobileProductionStatus.awaitingResults || completed;
  final input = local.requirements.values.reduce((a, b) => a + b);
  final output = completed
      ? parseProductionKg(
          operation.immutablePayload['actual_output_kg'] as String,
        )!
      : null;
  return {
    'success': true,
    'data': <String, Object?>{
      'client_batch_uuid': operation.clientBatchUuid,
      'operation_uuid': operation.operationUuid,
      'sequence_number': operation.sequenceNumber,
      'action': operation.action.apiValue,
      'sync_status': 'applied',
      'next_sequence': operation.sequenceNumber + 1,
      'device_recorded_at': operation.deviceTimestamp,
      'server_applied_at': receiptTime,
      'production': <String, Object?>{
        'id': 17,
        'batch_code': 'FT-17',
        'feed_id': p['feed_id'],
        'formula_id': p['formula_id'],
        'batch_date': p['batch_date'],
        'status': status.apiValue,
        'target_quantity': p['target_quantity'],
        'formulated_input_kg': formatProductionKg(input),
        'total_weight': output == null ? null : formatProductionKg(output),
        'production_difference_kg': output == null
            ? null
            : formatProductionKg(input - output),
        'sacks': output == null ? null : formatProductionKg(output ~/ 500 * 10),
        'remarks': p['remarks'],
        'formulation_snapshot': <String, Object?>{
          'reservation_created': true,
          'feed_id': p['feed_id'],
          'formula_id': p['formula_id'],
          'feed_name': 'Starter Feed',
          'formula_name': 'Starter',
          'formula_version': 1,
          'formula_revision': p['formula_version'],
          'base_quantity': '100.00',
          'base_unit': 'kg',
          'planned_quantity': p['target_quantity'],
          'total_input_kg': formatProductionKg(input),
          'ingredients': [
            for (final entry in local.requirements.entries)
              <String, Object?>{
                'raw_material_id': entry.key,
                'unit': 'kg',
                'material_name': 'Corn',
                'formula_quantity': '100.000',
                'required_quantity': formatProductionKg(entry.value),
              },
          ],
        },
        'started_at': started ? receiptTime : null,
        'materials_deducted_at': started ? receiptTime : null,
        'production_ended_at': finished ? receiptTime : null,
        'completed_at': completed ? receiptTime : null,
        'finished_stock_posted_at': completed ? receiptTime : null,
        'cancelled_at': cancelled ? receiptTime : null,
        'cancellation_reason': operation.immutablePayload['reason'],
      },
    },
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late LifecycleFixture fixture;
  late ApiClient client;
  late MobileProductionOperation creation;
  late MobileProductionApiService service;
  setUp(() async {
    fixture = LifecycleFixture(InterruptibleStorage());
    await fixture.cacheRecipe();
    await fixture.service.createProduction(fixture.request());
    creation = (await fixture.store.allOperations()).single;
    client = ApiClient(storageService: FixtureProductionSession());
    service = MobileProductionApiService(api: client);
    addTearDown(() => client.dio.close(force: true));
  });

  test(
    'sends the original authenticated operation and parses its replay',
    () async {
      client.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            expect(options.uri.path, '/api/production-lifecycle/sync');
            expect(options.method, 'POST');
            expect(options.headers['Authorization'], 'Bearer $token');
            expect(options.data, creation.toApiPayload());
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 201,
                headers: Headers.fromMap({
                  'Idempotent-Replay': ['true'],
                }),
                data: receiptBody(creation, creation),
              ),
            );
          },
        ),
      );
      final result = await service.syncOperation(creation, token: token);
      expect(result.replayed, isTrue);
      expect(result.production.id, 17);
      expect(result.production.status, MobileProductionStatus.pending);
    },
  );

  for (final field in [
    'client_batch_uuid',
    'operation_uuid',
    'sequence_number',
    'action',
    'sync_status',
    'next_sequence',
    'device_recorded_at',
    'server_applied_at',
  ]) {
    test('rejects invalid receipt $field', () {
      final body = receiptBody(creation, creation);
      productionObject(body['data'])[field] = null;
      expect(
        () =>
            MobileProductionSyncResponse.parse(body, creation, replayed: false),
        throwsFormatException,
      );
    });
  }

  test('rejects invalid quantity and a changed server production identity', () {
    final body = receiptBody(creation, creation);
    expect(
      () => MobileProductionSyncResponse.parse(
        body,
        creation,
        replayed: false,
        expectedProductionId: 18,
      ),
      throwsFormatException,
    );
    productionObject(
      productionObject(body['data'])['production'],
    )['target_quantity'] = 5.0;
    expect(
      () => MobileProductionSyncResponse.parse(body, creation, replayed: false),
      throwsFormatException,
    );
  });

  test(
    'recognizes ordering conflicts and rejects another operation’s conflict',
    () {
      final body = <String, Object?>{
        'success': false,
        'code': 'missing_predecessor',
        'message': 'Predecessor needed',
        'data': <String, Object?>{'expected_sequence': 1},
      };
      expect(
        MobileProductionSyncFailure.conflict(body, creation).kind,
        MobileProductionFailureKind.ordering,
      );
      productionObject(body['data'])['operation_uuid'] =
          creation.clientBatchUuid;
      expect(
        () => MobileProductionSyncFailure.conflict(body, creation),
        throwsFormatException,
      );
    },
  );
}

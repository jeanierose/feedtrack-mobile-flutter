import 'package:dio/dio.dart';
import 'package:feedtrack_fluttermobile/api/api_client.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_operation.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_sync_response.dart';
import 'package:feedtrack_fluttermobile/offline/mobile_production_sync.dart';
import 'package:feedtrack_fluttermobile/services/mobile_production_api_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'mobile_production_lifecycle_test.dart'
    show LifecycleFixture, InterruptibleStorage;

import 'production_formulation_cache_test.dart'
    show FixtureProductionSession, productionStaff, token;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late InterruptibleStorage storage;
  late LifecycleFixture fixture;
  late List<MobileProductionOperation> operations;
  late MobileProductionOperation creation;

  Map<String, Object?> conflictBody(
    MobileProductionOperation operation, {
    String code = 'insufficient_raw_material_stock',
  }) {
    return {
      'success': false,
      'code': code,
      'message': 'The production operation requires review before synchronization can continue.',
      'errors': {
        'target_quantity': [
          'Insufficient raw material inventory. Corn: 50.000 kg short',
        ],
      },
      'data': <String, Object?>{
        'client_batch_uuid': operation.clientBatchUuid,
        'operation_uuid': operation.operationUuid,
        'sequence_number': operation.sequenceNumber,
        'action': 'create',
        'sync_status': 'conflict',
        'next_sequence': operation.sequenceNumber,
      },
    };
  }

  setUp(() async {
    storage = InterruptibleStorage();
    fixture = LifecycleFixture(storage);

    await fixture.cacheRecipe();

    final batch = await fixture.service.createProduction(fixture.request());

    await fixture.service.startProduction(batch.clientBatchUuid);

    await fixture.service.finishProduction(batch.clientBatchUuid);

    await fixture.service.completeProduction(
      clientBatchUuid: batch.clientBatchUuid,
      actualOutputGrams: 0,
    );

    operations = (await fixture.store.operationsForBatch(batch.clientBatchUuid))
        .toList();

    creation = operations.first;
  });

  test('insufficient stock is classified as a recorded review conflict', () {
    final body = conflictBody(creation);

    final failure = MobileProductionSyncFailure.conflict(body, creation);

    expect(failure.kind, MobileProductionFailureKind.review);

    expect(failure.code, 'insufficient_raw_material_stock');

    expect(failure.envelope, body);
  });

  test('historical generic validation conflicts remain supported', () {
    final body = conflictBody(creation, code: 'lifecycle_validation_failed');

    final failure = MobileProductionSyncFailure.conflict(body, creation);

    expect(failure.kind, MobileProductionFailureKind.review);

    expect(failure.code, 'lifecycle_validation_failed');
  });

  test('stock conflict requires complete recorded operation identity', () {
    final body = conflictBody(creation);

    body['data'] = <String, Object?>{};

    expect(
      () => MobileProductionSyncFailure.conflict(body, creation),
      throwsFormatException,
    );
  });

  test('stock conflict rejects a mismatched operation UUID', () {
    final body = conflictBody(creation);

    final data = body['data'] as Map<String, Object?>;

    data['operation_uuid'] = operations[1].operationUuid;

    expect(
      () => MobileProductionSyncFailure.conflict(body, creation),
      throwsFormatException,
    );
  });

  test('stock conflict rejects an incorrectly advanced sequence', () {
    final body = conflictBody(creation);

    final data = body['data'] as Map<String, Object?>;

    data['next_sequence'] = creation.sequenceNumber + 1;

    expect(
      () => MobileProductionSyncFailure.conflict(body, creation),
      throwsFormatException,
    );
  });

  test('unknown conflict codes remain invalid', () {
    final body = conflictBody(creation, code: 'unsupported_conflict_code');

    expect(
      () => MobileProductionSyncFailure.conflict(body, creation),
      throwsFormatException,
    );
  });

  test(
    'recorded stock conflict blocks dependent lifecycle operations',
    () async {
      final sent = <String>[];

      final client = ApiClient(storageService: FixtureProductionSession());

      client.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) async {
            final data = options.data as Map<String, Object?>;

            final operation = operations.firstWhere(
              (item) => item.operationUuid == data['operation_uuid'],
            );

            sent.add(operation.operationUuid);

            expect(options.headers['Authorization'], 'Bearer $token');

            expect(data, operation.toApiPayload());

            handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.badResponse,
                response: Response(
                  requestOptions: options,
                  statusCode: 409,
                  data: conflictBody(operation),
                ),
              ),
            );
          },
        ),
      );

      final sync = MobileProductionSync(
        journal: fixture.store,
        api: MobileProductionApiService(api: client),
        authorize: (_) async => token,
        online: () => true,
        refresh: () async {},
        now: () => fixture.clock,
      );

      addTearDown(() {
        sync.dispose();
        client.dio.close(force: true);
      });

      sync.select(productionStaff);

      await sync.run(productionStaff);

      expect(sent, [creation.operationUuid]);

      expect(sync.review, 1);
      expect(sync.confirmed, 0);

      final saved = await fixture.store.operation(creation.operationUuid);

      expect(saved, isNotNull);

      expect(saved!.delivery.conflictCode, 'insufficient_raw_material_stock');

      expect(sync.canRetry(saved), isFalse);

      // Another synchronization trigger must not
      // bypass the recorded production conflict.
      await sync.run(productionStaff);

      expect(sent, [creation.operationUuid]);

      expect(sync.confirmed, 0);
    },
  );
}

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:feedtrack_fluttermobile/api/api_client.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_operation.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_status.dart';
import 'package:feedtrack_fluttermobile/offline/mobile_production_sync.dart';
import 'package:feedtrack_fluttermobile/offline/offline_sync.dart';
import 'package:feedtrack_fluttermobile/offline/offline_widgets.dart';
import 'package:feedtrack_fluttermobile/services/mobile_production_api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'mobile_production_api_service_test.dart' show receiptBody;
import 'mobile_production_lifecycle_test.dart'
    show LifecycleFixture, InterruptibleStorage, otherStaff;
import 'production_formulation_cache_test.dart'
    show FixtureProductionSession, productionStaff, token;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late InterruptibleStorage storage;
  late LifecycleFixture fixture;
  late ApiClient client;
  late MobileProductionSync sync;
  late List<MobileProductionOperation> operations;
  late List<String> sent;
  late List<Set<String>> reconciled;
  late Future<void> Function(
    RequestOptions,
    RequestInterceptorHandler,
    MobileProductionOperation,
  )
  respond;
  late bool refreshed;

  void success(
    RequestOptions options,
    RequestInterceptorHandler handler,
    MobileProductionOperation op,
  ) {
    final creation = operations.firstWhere(
      (item) =>
          item.clientBatchUuid == op.clientBatchUuid &&
          item.sequenceNumber == 1,
    );
    handler.resolve(
      Response(
        requestOptions: options,
        statusCode: op.sequenceNumber == 1 ? 201 : 200,
        data: receiptBody(op, creation),
      ),
    );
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
    sent = [];
    reconciled = [];
    refreshed = true;
    respond = (options, handler, op) async => success(options, handler, op);
    client = ApiClient(storageService: FixtureProductionSession());
    client.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final data = options.data as Map<String, Object?>;
          final expected = operations.firstWhere(
            (op) => op.operationUuid == data['operation_uuid'],
          );
          final saved = await fixture.store.operation(expected.operationUuid);
          expect(
            saved?.syncStatus,
            MobileProductionOperationStatus.synchronizing,
          );
          expect(saved?.delivery.outcomeUncertain, isTrue);
          expect(options.uri.path, '/api/production-lifecycle/sync');
          expect(options.headers['Authorization'], 'Bearer $token');
          expect(data, expected.toApiPayload());
          if (expected.action == MobileProductionAction.start ||
              expected.action == MobileProductionAction.finish) {
            expect(data['payload'], isEmpty);
          }
          if (expected.action == MobileProductionAction.complete) {
            expect((data['payload'] as Map)['actual_output_kg'], '0.000');
          }
          sent.add(expected.operationUuid);
          await respond(options, handler, expected);
        },
      ),
    );
    sync = MobileProductionSync(
      journal: fixture.store,
      api: MobileProductionApiService(api: client),
      authorize: (_) async => token,
      online: () => true,
      refresh: () async {},
      reconcile: (_, _, batches) async {
        reconciled.add(batches);
        return refreshed;
      },
      now: () => fixture.clock,
    );
    sync.select(productionStaff);
    addTearDown(() {
      sync.dispose();
      client.dio.close(force: true);
    });
  });

  test(
    'persists the full ordered lifecycle once across duplicate triggers',
    () async {
      final first = sync.run(productionStaff);
      expect(identical(first, sync.run(productionStaff)), isTrue);
      await first;
      expect(sent, operations.map((op) => op.operationUuid));
      expect(sync.confirmed, 4);
      expect(sync.newlyConfirmed, 4);
      expect(sync.remaining, 0);
      expect(reconciled, [
        {operations.first.clientBatchUuid},
      ]);
      expect(
        (await fixture.store.batches()).single.serverStatus,
        MobileProductionStatus.completed,
      );
      await sync.run(productionStaff);
      expect(sent, hasLength(4));
    },
  );

  test(
    'an incomplete stored predecessor receipt cannot authorize the next send',
    () async {
      final creation = operations.first;
      await fixture.store.updateOperationSyncState(
        creation.withSyncState(
          MobileProductionDelivery(
            status: MobileProductionOperationStatus.applied,
            serverResponse: {
              'data': <String, Object?>{
                'production': <String, Object?>{'id': 17, 'status': 'pending'},
              },
            },
          ),
        ),
      );
      await sync.run(productionStaff);
      expect(sent, isEmpty);
      expect(sync.review, 1);
      final next = await fixture.store.operation(operations[1].operationUuid);
      expect(next?.delivery.conflictCode, 'predecessor_receipt_unverified');
    },
  );

  test('a failed pre-send write prevents any HTTP request', () async {
    storage.beforeJournalWrite = () async => throw StateError('failed write');
    await sync.run(productionStaff);
    expect(sent, isEmpty);
    expect(sync.error, isNotNull);
    expect(
      (await fixture.store.operation(operations.first.operationUuid))
          ?.delivery
          .attempts,
      0,
    );
  });

  for (final sequence in [1, 2, 4]) {
    test(
      'a lost acknowledgment at sequence $sequence preserves identity and ordering',
      () async {
        var lost = false;
        respond = (options, handler, op) async {
          if (!lost && op.sequenceNumber == sequence) {
            lost = true;
            handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.receiveTimeout,
              ),
            );
          } else {
            success(options, handler, op);
          }
        };
        await sync.run(productionStaff);
        expect(sent, operations.take(sequence).map((op) => op.operationUuid));
        expect(sync.confirmed, sequence - 1);
        expect(sync.uncertain, 1);
        expect(sync.nextAttempt, fixture.clock.add(const Duration(seconds: 5)));
        await sync.run(productionStaff);
        expect(sent, hasLength(sequence));
        fixture.clock = fixture.clock.add(const Duration(seconds: 6));
        await sync.run(productionStaff);
        expect(sent, [
          ...operations.take(sequence).map((op) => op.operationUuid),
          ...operations.skip(sequence - 1).map((op) => op.operationUuid),
        ]);
        expect(sync.confirmed, 4);
      },
    );
  }

  test(
    'receipt write failure survives restart with the same request identity',
    () async {
      respond = (options, handler, op) async {
        storage.beforeJournalWrite = () async =>
            throw StateError('failed receipt');
        success(options, handler, op);
      };
      await sync.run(productionStaff);
      expect(sent, [operations.first.operationUuid]);
      expect(
        (await fixture.store.operation(operations.first.operationUuid))
            ?.syncStatus,
        MobileProductionOperationStatus.synchronizing,
      );
      storage.beforeJournalWrite = null;
      respond = (options, handler, op) async => success(options, handler, op);
      final restarted = MobileProductionSync(
        journal: fixture.store,
        api: MobileProductionApiService(api: client),
        authorize: (_) async => token,
        online: () => true,
        refresh: () async {},
        now: () => fixture.clock,
      );
      addTearDown(restarted.dispose);
      restarted.select(productionStaff);
      await restarted.run(productionStaff);
      expect(sent, [
        operations.first.operationUuid,
        ...operations.map((op) => op.operationUuid),
      ]);
      expect(restarted.confirmed, 4);
    },
  );

  test(
    'durable conflict blocks its successors while another batch cancels safely',
    () async {
      final first = operations.first;
      final second = await fixture.service.createProduction(fixture.request());
      await fixture.service.cancelProduction(
        clientBatchUuid: second.clientBatchUuid,
        reason: 'Schedule moved',
      );
      final secondOps = await fixture.store.operationsForBatch(
        second.clientBatchUuid,
      );
      operations.addAll(secondOps);
      respond = (options, handler, op) async {
        if (op.operationUuid == first.operationUuid) {
          handler.reject(
            DioException(
              requestOptions: options,
              type: DioExceptionType.badResponse,
              response: Response(
                requestOptions: options,
                statusCode: 409,
                data: {
                  'success': false,
                  'code': 'lifecycle_validation_failed',
                  'message': 'Requires review',
                  'data': <String, Object?>{
                    'client_batch_uuid': op.clientBatchUuid,
                    'operation_uuid': op.operationUuid,
                    'sequence_number': 1,
                    'action': 'create',
                    'sync_status': 'conflict',
                    'next_sequence': 1,
                  },
                },
              ),
            ),
          );
        } else {
          success(options, handler, op);
        }
      };
      await sync.run(productionStaff);
      expect(sent.toSet(), {
        first.operationUuid,
        ...secondOps.map((op) => op.operationUuid),
      });
      expect(sync.review, 1);
      expect(sync.confirmed, 2);
      expect(
        sync.canRetry((await fixture.store.operation(first.operationUuid))!),
        isFalse,
      );
    },
  );

  test(
    'inventory refresh failure does not revert confirmed operations',
    () async {
      refreshed = false;
      await sync.run(productionStaff);
      expect(sync.confirmed, 4);
      expect(sync.lastInventory, isNull);
      expect(sync.nextAttempt, fixture.clock.add(const Duration(minutes: 1)));
    },
  );

  test('Retry-After prevents retry before the stated time', () async {
    var throttle = true;
    respond = (options, handler, op) async {
      if (!throttle) {
        success(options, handler, op);
        return;
      }
      throttle = false;
      handler.reject(
        DioException(
          requestOptions: options,
          type: DioExceptionType.badResponse,
          response: Response(
            requestOptions: options,
            statusCode: 429,
            headers: Headers.fromMap({
              'retry-after': ['45'],
            }),
          ),
        ),
      );
    };
    await sync.run(productionStaff);
    expect(sync.nextAttempt, fixture.clock.add(const Duration(seconds: 45)));
    fixture.clock = fixture.clock.add(const Duration(seconds: 44));
    await sync.run(
      productionStaff,
      retryOperation: operations.first.operationUuid,
    );
    expect(sent, hasLength(1));
    fixture.clock = fixture.clock.add(const Duration(seconds: 1));
    await sync.run(productionStaff);
    expect(sync.confirmed, 4);
  });

  test(
    'authorization failure pauses delivery without marking a business conflict',
    () async {
      respond = (options, handler, op) async {
        handler.reject(
          DioException(
            requestOptions: options,
            type: DioExceptionType.badResponse,
            response: Response(requestOptions: options, statusCode: 403),
          ),
        );
      };
      await sync.run(productionStaff);
      expect(sent, hasLength(1));
      expect(sync.review, 0);
      expect(sync.nextAttempt, isNull);
      final head = (await fixture.store.operation(
        operations.first.operationUuid,
      ))!;
      expect(head.delivery.errorCode, 'authorization');
      expect(head.delivery.outcomeUncertain, isTrue);
    },
  );

  testWidgets('Sync Center shows the actual lifecycle queue at phone width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 650);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await sync.reload();
    final manager = OfflineSync(
      reads: fixture.reads,
      reachable: () async => true,
      authorize: (_) async => token,
      send: (_) async => throw StateError('Unexpected legacy submission.'),
      lifecycle: sync,
    );
    addTearDown(manager.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showSyncCenter(context, manager),
              child: const Text('Open queue'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open queue'));
    await tester.pumpAndSettle();
    expect(find.text('Lifecycle synchronization'), findsOneWidget);
    expect(
      find.text('4 outstanding · 0 confirmed · 0 require review'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  test('account switch during delivery abandons the old response', () async {
    final reached = Completer<void>();
    final resume = Completer<void>();
    respond = (options, handler, op) async {
      reached.complete();
      await resume.future;
      success(options, handler, op);
    };
    final delivery = sync.run(productionStaff);
    await reached.future;
    fixture.select(otherStaff);
    sync.select(otherStaff);
    resume.complete();
    await delivery;
    expect(sent, hasLength(1));
    expect(sync.operations, isEmpty);
    fixture.select(productionStaff);
    expect(
      (await fixture.store.operation(operations.first.operationUuid))
          ?.syncStatus,
      MobileProductionOperationStatus.synchronizing,
    );
  });
}

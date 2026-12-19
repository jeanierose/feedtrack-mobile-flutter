import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:feedtrack_fluttermobile/api/api_client.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_conflict_review.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_operation.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_status.dart';
import 'package:feedtrack_fluttermobile/models/provisional_inventory.dart';
import 'package:feedtrack_fluttermobile/offline/offline_store.dart';
import 'package:feedtrack_fluttermobile/providers/mobile_production_provider.dart';
import 'package:feedtrack_fluttermobile/screens/production/production_lifecycle_details.dart';
import 'package:feedtrack_fluttermobile/screens/production/widgets/production_conflict_review_panel.dart';
import 'package:feedtrack_fluttermobile/services/mobile_production_api_service.dart';
import 'package:feedtrack_fluttermobile/services/mobile_production_conflict_review_service.dart';
import 'package:feedtrack_fluttermobile/services/provisional_inventory_service.dart';

import 'mobile_production_conflict_review_test.dart'
    show originalConflict, reviewBody, effectiveInventorySnapshot;

import 'mobile_production_lifecycle_test.dart'
    show LifecycleFixture, InterruptibleStorage, otherStaff;

import 'production_formulation_cache_test.dart'
    show FixtureProductionSession, productionStaff, token;

class ReviewTestStorage extends InterruptibleStorage {
  bool failBeforeReviewWrite = false;
  bool failAfterReviewWrite = false;
  String? damagedReviewKey;

  bool isReview(OfflineTable table, String key) =>
      table == OfflineTable.metadata &&
      key.startsWith('production_conflict_review_v1:');

  @override
  Future<void> write(
    OfflineTable table,
    String scope,
    String key,
    Json value, {
    bool insertOnly = false,
  }) async {
    final review = isReview(table, key);

    if (review && failBeforeReviewWrite) {
      throw StateError('Interrupted before review write.');
    }

    await super.write(table, scope, key, value, insertOnly: insertOnly);

    if (review && failAfterReviewWrite) {
      throw StateError('Review write acknowledgment lost.');
    }
  }

  @override
  Future<Map<String, Json?>> keyedRows(OfflineTable table, String scope) async {
    final rows = Map<String, Json?>.of(await super.keyedRows(table, scope));

    final key = damagedReviewKey;

    if (table == OfflineTable.metadata &&
        key != null &&
        rows.containsKey(key)) {
      rows[key] = null;
    }

    return rows;
  }
}

Matcher reviewFailure(String code) => throwsA(
  isA<MobileProductionException>().having(
    (failure) => failure.code,
    'code',
    code,
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ReviewTestStorage storage;
  late LifecycleFixture fixture;
  late MobileProductionOperation operation;
  late ApiClient client;
  late MobileProductionConflictReviewService service;

  late bool online;
  late int requests;
  late bool authorized;

  MobileProductionConflictReview resolvedReview() =>
      MobileProductionConflictReview.parse(
        reviewBody(
          operation,
          revision: 2,
          state: 'resolved',
          outcome: 'effectively_applied',
        ),
        operation,
      );

  Future<MobileProductionConflictReview> saveResolved() =>
      fixture.store.saveConflictReview(
        operation,
        resolvedReview(),
        accountGeneration: fixture.reads.generation,
      );

  setUp(() async {
    storage = ReviewTestStorage();
    fixture = LifecycleFixture(storage);

    await fixture.cacheRecipe();
    await fixture.service.createProduction(fixture.request());

    final original = (await fixture.store.allOperations()).single;

    operation = original.withSyncState(
      MobileProductionDelivery(
        status: MobileProductionOperationStatus.requiresReview,
        attempts: 1,
        conflictCode: 'insufficient_raw_material_stock',
        errorMessage: 'Insufficient raw material stock.',
        serverResponse: originalConflict(original),
      ),
    );

    await fixture.store.updateOperationSyncState(
      operation,
      expected: original.delivery,
    );

    online = true;
    authorized = true;
    requests = 0;

    client = ApiClient(storageService: FixtureProductionSession());

    ApiClient.offlineReads = fixture.reads;

    service = MobileProductionConflictReviewService(
      store: fixture.store,
      api: MobileProductionApiService(api: client),
      authorize: (_) async => authorized ? token : null,
      online: () => online,
    );

    addTearDown(() {
      ApiClient.offlineReads = null;
      client.dio.close(force: true);
    });
  });

  void installResponse({
    String state = 'resolved',
    int revision = 2,
    String outcome = 'effectively_applied',
  }) {
    client.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests++;

          expect(options.method, 'GET');

          expect(
            options.path,
            '/production-lifecycle/operations/'
            '${operation.operationUuid}/review',
          );

          expect(options.headers['Authorization'], 'Bearer $token');

          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: reviewBody(
                operation,
                revision: revision,
                state: state,
                outcome: outcome,
              ),
            ),
          );
        },
      ),
    );
  }

  test('authenticated review retrieval persists the receipt', () async {
    installResponse();

    final review = await service.refresh(operation.operationUuid);

    expect(requests, 1);
    expect(review.isResolved, isTrue);

    final saved = await service.saved(operation.operationUuid);

    expect(saved?.resolutionUuid, review.resolutionUuid);

    final recovered = await fixture.store.recover();

    expect(recovered.issues, isEmpty);
    expect(recovered.batches.single.serverProductionId, 17);
    expect(recovered.batches.single.lastServerAppliedSequence, 1);
  });

  test('offline review retrieval preserves saved evidence', () async {
    await saveResolved();

    online = false;

    await expectLater(
      service.refresh(operation.operationUuid),
      reviewFailure('review_requires_connection'),
    );

    expect(requests, 0);

    final saved = await service.saved(operation.operationUuid);

    expect(saved?.isResolved, isTrue);
  });

  test('missing authorization prevents review HTTP request', () async {
    installResponse();

    authorized = false;

    await expectLater(
      service.refresh(operation.operationUuid),
      reviewFailure('authorization_required'),
    );

    expect(requests, 0);
    expect(await service.saved(operation.operationUuid), isNull);
  });

  test('another account cannot retrieve the original review', () async {
    await saveResolved();

    fixture.select(otherStaff);

    expect(await service.saved(operation.operationUuid), isNull);

    await expectLater(
      service.refresh(operation.operationUuid),
      reviewFailure('review_unavailable'),
    );

    fixture.select(productionStaff);

    expect((await service.saved(operation.operationUuid))?.isResolved, isTrue);
  });

  test('account switching during authorization prevents delivery', () async {
    final entered = Completer<void>();
    final release = Completer<void>();

    final delayed = MobileProductionConflictReviewService(
      store: fixture.store,
      api: MobileProductionApiService(api: client),
      online: () => true,
      authorize: (_) async {
        entered.complete();
        await release.future;
        return token;
      },
    );

    installResponse();

    final refresh = delayed.refresh(operation.operationUuid);

    final failure = expectLater(refresh, reviewFailure('account_changed'));

    await entered.future;

    try {
      fixture.select(otherStaff);
    } finally {
      release.complete();
    }

    await failure;

    expect(requests, 0);

    fixture.select(productionStaff);

    expect(await service.saved(operation.operationUuid), isNull);
  });

  test('late review HTTP response cannot cross accounts', () async {
    final entered = Completer<void>();
    final release = Completer<void>();

    client.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          entered.complete();

          await release.future;

          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: resolvedReview().toJson(),
            ),
          );
        },
      ),
    );

    final refresh = service.refresh(operation.operationUuid);

    final failure = expectLater(refresh, throwsException);

    await entered.future;

    try {
      fixture.select(otherStaff);
    } finally {
      release.complete();
    }

    await failure;

    expect(await fixture.store.allOperations(), isEmpty);

    fixture.select(productionStaff);

    expect(await service.saved(operation.operationUuid), isNull);

    expect(
      (await fixture.store.allOperations()).single.hasEffectiveApplication,
      isFalse,
    );
  });

  test(
    'interrupted write before persistence leaves conflict blocked',
    () async {
      storage.failBeforeReviewWrite = true;

      await expectLater(saveResolved(), reviewFailure('recording_unconfirmed'));

      storage.failBeforeReviewWrite = false;

      final recovered = await fixture.store.recover();

      expect(recovered.batches.single.requiresReview, isTrue);
      expect(recovered.batches.single.serverProductionId, isNull);

      expect(await service.saved(operation.operationUuid), isNull);
    },
  );

  test('lost write acknowledgment recovers one effective receipt', () async {
    storage.failAfterReviewWrite = true;

    await expectLater(saveResolved(), reviewFailure('recording_unconfirmed'));

    storage.failAfterReviewWrite = false;

    final reopened = LifecycleFixture(storage);

    final recovered = await reopened.store.recover();

    expect(recovered.issues, isEmpty);
    expect(recovered.batches.single.serverProductionId, 17);

    final operations = await reopened.store.allOperations();

    expect(operations, hasLength(1));
    expect(operations.single.hasEffectiveApplication, isTrue);
    expect(operations.single.toJson(), operation.toJson());

    await saveResolved();

    expect(await fixture.store.allOperations(), hasLength(1));
  });

  test('corrupted persisted review blocks journal recovery', () async {
    await saveResolved();

    storage.damagedReviewKey =
        'production_conflict_review_v1:'
        '${operation.operationUuid}';

    final recovered = await fixture.store.recover();

    expect(recovered.issues, isNotEmpty);
    expect(recovered.batches, isEmpty);

    final projection = ProvisionalInventoryService.project(
      snapshot: effectiveInventorySnapshot(operation, included: true),
      recovered: recovered,
    );

    expect(projection.globallyBlocked, isTrue);
  });

  test(
    'recorded server conflict cannot be replaced by pending delivery',
    () async {
      final replacement = operation.withSyncState(
        MobileProductionDelivery(
          status: MobileProductionOperationStatus.pending,
          attempts: operation.delivery.attempts,
        ),
      );

      await expectLater(
        fixture.store.updateOperationSyncState(
          replacement,
          expected: operation.delivery,
        ),
        reviewFailure('immutable_conflict_receipt'),
      );

      expect(
        (await fixture.store.allOperations()).single.toJson(),
        operation.toJson(),
      );
    },
  );

  test(
    'effective snapshot requires locally verified management decision',
    () async {
      final projection = ProvisionalInventoryService.project(
        snapshot: effectiveInventorySnapshot(operation, included: true),
        recovered: await fixture.store.recover(),
      );

      expect(
        projection.operationEvidence[operation.operationUuid],
        InventoryInclusion.unknown,
      );

      expect(projection.unresolvedBatches, contains(operation.clientBatchUuid));

      for (final material in operation.localEvidence!.requirements.keys) {
        expect(projection.safeAvailable(material), isNull);
      }
    },
  );

  testWidgets('review panel displays saved decision while offline', (
    tester,
  ) async {
    await saveResolved();

    online = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ProductionConflictReviewPanel(
              operation: operation,
              service: service,
              isCurrent: () => true,
              onRefreshed: (_) async {},
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Management Review'), findsOneWidget);
    expect(find.text('Resolved'), findsOneWidget);
    expect(find.text('Original server response: HTTP 409'), findsOneWidget);
    expect(find.text('Effective server response: HTTP 201'), findsOneWidget);

    expect(requests, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('review panel retrieves decision and refreshes journal', (
    tester,
  ) async {
    installResponse();

    var refreshed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ProductionConflictReviewPanel(
              operation: operation,
              service: service,
              isCurrent: () => true,
              onRefreshed: (review) async {
                refreshed = review.isResolved;
              },
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Not yet retrieved'), findsOneWidget);

    final button = find.text('Check Review Status');

    await tester.ensureVisible(button);

    await tester.tap(button);

for (var attempt = 0;
    attempt < 100 && !refreshed;
    attempt++) {
  await tester.pump(
    const Duration(milliseconds: 50),
  );
}

await tester.pumpAndSettle();

    expect(refreshed, isTrue);
    expect(requests, 1);
    expect(find.text('Resolved'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('recorded conflict displays management review in batch details', (
    tester,
  ) async {
    final production = MobileProductionProvider(lifecycle: fixture.service);

    addTearDown(production.dispose);

    await production.select(productionStaff);

    expect(production.hasUnconfirmedBatch(operation.clientBatchUuid), isFalse);

    await tester.pumpWidget(
      Provider<MobileProductionConflictReviewService>.value(
        value: service,
        child: MaterialApp(
          home: ProductionLifecycleDetails(
            production: production,
            clientBatchUuid: operation.clientBatchUuid,
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    final panel = find.byType(ProductionConflictReviewPanel);

    await tester.scrollUntilVisible(
      panel,
      250,
      scrollable: find.byType(Scrollable).first,
    );

    expect(panel, findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
  });
}

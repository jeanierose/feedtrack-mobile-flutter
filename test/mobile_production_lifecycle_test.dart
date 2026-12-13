import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:feedtrack_fluttermobile/config/app_config.dart';
import 'package:feedtrack_fluttermobile/models/feed_formula.dart';
import 'package:feedtrack_fluttermobile/models/feed_product.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_batch.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_operation.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_requests.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_status.dart';
import 'package:feedtrack_fluttermobile/models/user.dart';
import 'package:feedtrack_fluttermobile/offline/mobile_production_store.dart';
import 'package:feedtrack_fluttermobile/offline/offline_operation.dart';
import 'package:feedtrack_fluttermobile/offline/offline_reads.dart';
import 'package:feedtrack_fluttermobile/offline/offline_store.dart';
import 'package:feedtrack_fluttermobile/services/mobile_production_lifecycle_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mobile_production_models_test.dart'
    show lifecycleRevision, lifecycleUuid;
import 'production_formulation_cache_test.dart'
    show MemoryOfflineStorage, productionStaff;

const journalTable = OfflineTable.productionLifecycleOperations;
const otherStaff = User(
  id: 2,
  firstName: 'Other',
  lastName: 'Staff',
  email: 'other@example.test',
  role: User.roleProductionStaff,
  status: User.statusApproved,
);
final batchDate = DateTime(2026, 12, 13);
const feed = FeedProduct(id: 22, name: 'Starter Feed');

class InterruptibleStorage extends MemoryOfflineStorage {
  Future<void> Function()? beforeJournalWrite;
  Future<void> Function()? afterJournalWrite;

  @override
  Future<void> write(
    OfflineTable table,
    String scope,
    String key,
    Json value, {
    bool insertOnly = false,
  }) async {
    if (table == journalTable) await beforeJournalWrite?.call();
    await super.write(table, scope, key, value, insertOnly: insertOnly);
    if (table == journalTable) await afterJournalWrite?.call();
  }
}

class LifecycleFixture {
  LifecycleFixture(OfflineStorage storage)
    : reads = OfflineReads(OfflineStore(storage)) {
    reads.select(user);
    reads.verifyOfflineProduction = (feedId, formulaId, revision) async =>
        ready &&
        feedId == 22 &&
        formulaId == 7 &&
        revision == lifecycleRevision;
    store = MobileProductionStore(reads: reads, currentUser: () => user);
    service = MobileProductionLifecycleService(store: store, now: () => clock);
  }

  final OfflineReads reads;
  late final MobileProductionStore store;
  late final MobileProductionLifecycleService service;
  User? user = productionStaff;
  bool ready = true;
  DateTime clock = DateTime.utc(2026, 12, 13, 1);

  String get scope => OfflineReads.scopeFor(user!);

  void select(User? selected) {
    user = selected;
    reads.select(selected);
  }

  static Map<String, Object?> formulaData({
    String? revision,
    bool hasStock = true,
  }) => {
    'id': 7,
    'feed_id': 22,
    'feed_name': 'Starter Feed',
    'name': 'Starter reference',
    'version': 2,
    'base_quantity': '100',
    'base_unit': 'kg',
    'formula_version': revision ?? lifecycleRevision,
    'items': [
      {
        'id': 1,
        'raw_material_id': 3,
        'material_name': 'Corn',
        'quantity_kg': '80',
        'current_stock': '900',
        'unit': 'kg',
        'reorder_level': '0',
        if (hasStock) 'reserved_stock': '10',
      },
      {
        'id': 2,
        'raw_material_id': 4,
        'material_name': 'Bran',
        'quantity_kg': '25',
        'current_stock': '200',
        'unit': 'kg',
        'reorder_level': '0',
        if (hasStock) 'reserved_stock': '5',
      },
    ],
  };

  String key(String path, {int? formulaId}) => RequestOptions(
    baseUrl: AppConfig.apiBaseUrl,
    path: path,
    queryParameters: formulaId == null ? null : {'formula_id': formulaId},
  ).uri.toString();

  Future<void> cacheRecipe({String? revision, bool hasStock = true}) async {
    await reads.store.cache(scope, key('/feeds'), {
      'data': [
        {'id': 22, 'name': feed.name},
      ],
    });
    await reads.store.cache(scope, key('/inventory'), {'data': []});
    await reads.store.cache(scope, key('/feed-formulas/22/options'), {
      'data': [
        {
          'id': 7,
          'version': 2,
          'base_quantity': '100.000',
          'formula_version': revision ?? lifecycleRevision,
        },
      ],
    });
    await reads.store.cache(scope, key('/feed-formulas/22', formulaId: 7), {
      'data': formulaData(revision: revision, hasStock: hasStock),
    });
  }

  MobileProductionCreateRequest request({
    MobileProductionCreationIntent? intent,
    int grams = 500000,
  }) => MobileProductionCreateRequest(
    intent: intent ?? MobileProductionCreationIntent.allocate(),
    feed: feed,
    formula: FeedFormula.fromJson(formulaData()),
    batchDate: batchDate,
    plannedQuantityGrams: grams,
  );
}

Matcher rejects(String code) => throwsA(
  isA<MobileProductionException>().having((error) => error.code, 'code', code),
);

Future<Object> outcome(Future<MobileProductionBatch> pending) async {
  try {
    return await pending;
  } on MobileProductionException catch (error) {
    return error.code;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late InterruptibleStorage storage;
  late LifecycleFixture fixture;

  setUp(() async {
    storage = InterruptibleStorage();
    fixture = LifecycleFixture(storage);
    await fixture.cacheRecipe();
  });

  test('create, start, finish and complete reconstruct in order after each restart', () async {
    final service = fixture.service;
    final pending = await service.createProduction(fixture.request());
    final id = pending.clientBatchUuid;
    expect(pending.localStatus, MobileProductionStatus.pending);
    expect(pending.lastLocalSequence, 1);
    expect(pending.ingredientRequirementSnapshot, {3: 400000, 4: 125000});
    expect(pending.formulatedInputGrams, 525000);
    expect(
      pending.formulationSnapshot.ingredients.first.availableGrams,
      890000,
    );
    expect(
      (await LifecycleFixture(storage).store.batch(id))!.isPending,
      isTrue,
    );
    final started = await LifecycleFixture(storage).service.startProduction(id);
    expect(started.isInProgress, isTrue);
    expect(
      (await LifecycleFixture(storage).store.batch(id))!.lastLocalSequence,
      2,
    );
    final finished = await LifecycleFixture(storage).service
        .finishProduction(id);
    expect(finished.isAwaitingResults, isTrue);
    expect(
      (await LifecycleFixture(storage).store.batch(id))!.lastLocalSequence,
      3,
    );
    final completed = await LifecycleFixture(storage).service
        .completeProduction(clientBatchUuid: id, actualOutputGrams: 490125);
    expect(completed.isCompleted, isTrue);
    expect(completed.productionDifferenceGrams, 34875);
    expect(completed.fullSacks, 9);
    expect(completed.remainingOutputGrams, 40125);
    final before = await fixture.store.operationsForBatch(id);
    await fixture.reads.store.clearSnapshots(fixture.scope);
    final restored = LifecycleFixture(storage);
    restored.reads.verifyOfflineProduction = null;
    expect((await restored.store.batch(id))!.toJson(), completed.toJson());
    final after = await restored.store.operationsForBatch(id);
    expect(
      after.map((operation) => operation.toJson()),
      before.map((operation) => operation.toJson()),
    );
    expect(after.map((operation) => operation.sequenceNumber), [1, 2, 3, 4]);
    expect(after.map((operation) => operation.action), [
      MobileProductionAction.create,
      MobileProductionAction.start,
      MobileProductionAction.finish,
      MobileProductionAction.complete,
    ]);
    expect(after[1].immutablePayload, isEmpty);
    expect(after[2].immutablePayload, isEmpty);
    expect(after.last.immutablePayload['actual_output_kg'], '490.125');
  });

  test('cancellation persists its reason, closes a pending batch, and rejects later actions', () async {
    final id = (await fixture.service.createProduction(fixture.request()))
        .clientBatchUuid;
    await expectLater(
      fixture.service.cancelProduction(clientBatchUuid: id, reason: '   '),
      rejects('invalid_cancellation_reason'),
    );
    await expectLater(
      fixture.service.cancelProduction(clientBatchUuid: id, reason: 'a' * 2001),
      rejects('invalid_cancellation_reason'),
    );
    await fixture.service.cancelProduction(
      clientBatchUuid: id,
      reason: 'Schedule changed',
    );
    final restored = LifecycleFixture(storage);
    final batch = (await restored.store.batch(id))!;
    expect(batch.isCancelled && batch.isTerminal, isTrue);
    expect(batch.lastLocalSequence, 2);
    expect(batch.cancellationReason, 'Schedule changed');
    expect(batch.actualOutputGrams, isNull);
    await expectLater(
      restored.service.startProduction(id),
      rejects('invalid_transition'),
    );
    await expectLater(
      restored.service.cancelProduction(clientBatchUuid: id, reason: 'Again'),
      rejects('invalid_transition'),
    );
  });

  test(
    'ordinary transitions reject skips, duplicate actions and invalid output',
    () async {
      final service = fixture.service;
      final id = (await service.createProduction(fixture.request()))
          .clientBatchUuid;
      await expectLater(
        service.finishProduction(id),
        rejects('invalid_transition'),
      );
      await expectLater(
        service.completeProduction(clientBatchUuid: id, actualOutputGrams: 10),
        rejects('invalid_transition'),
      );
      await service.startProduction(id);
      await expectLater(
        service.startProduction(id),
        rejects('invalid_transition'),
      );
      await expectLater(
        service.cancelProduction(clientBatchUuid: id, reason: 'Changed'),
        rejects('invalid_transition'),
      );
      await service.finishProduction(id);
      await expectLater(
        service.startProduction(id),
        rejects('invalid_transition'),
      );
      await expectLater(
        service.finishProduction(id),
        rejects('invalid_transition'),
      );
      await expectLater(
        service.cancelProduction(clientBatchUuid: id, reason: 'Changed'),
        rejects('invalid_transition'),
      );
      for (final value in [-1, 525001, 100000000000]) {
        await expectLater(
          service.completeProduction(
            clientBatchUuid: id,
            actualOutputGrams: value,
          ),
          rejects('invalid_output'),
        );
      }
      await expectLater(
        service.completeProduction(
          clientBatchUuid: id,
          actualOutputGrams: 0,
          remarks: 'a' * 2001,
        ),
        rejects('invalid_remarks'),
      );
      final finalBatch = await service.completeProduction(
        clientBatchUuid: id,
        actualOutputGrams: 0,
      );
      expect(finalBatch.actualOutputGrams, 0);
      expect(finalBatch.yieldPercent, 0);
      await expectLater(
        service.completeProduction(clientBatchUuid: id, actualOutputGrams: 0),
        rejects('invalid_transition'),
      );
      await expectLater(
        service.startProduction(id),
        rejects('invalid_transition'),
      );
    },
  );

  test('creation uses verified cached evidence and rejects stale, missing, or unsupported stock data', () async {
    fixture.ready = false;
    await expectLater(
      fixture.service.createProduction(fixture.request()),
      rejects('production_refresh_required'),
    );
    fixture.ready = true;
    await fixture.cacheRecipe(revision: 'b' * 64);
    await expectLater(
      fixture.service.createProduction(fixture.request()),
      rejects('production_refresh_required'),
    );
    await fixture.cacheRecipe(hasStock: false);
    await expectLater(
      fixture.service.createProduction(fixture.request()),
      rejects('production_refresh_required'),
    );
    await fixture.cacheRecipe();
    await expectLater(
      fixture.service.createProduction(fixture.request(grams: 0)),
      rejects('invalid_quantity'),
    );
    expect(await fixture.store.allOperations(), isEmpty);
    final supplied = LifecycleFixture.formulaData();
    supplied['items'] = [(supplied['items'] as List).first];
    final created = await fixture.service.createProduction(
      MobileProductionCreateRequest(
        intent: MobileProductionCreationIntent.allocate(),
        feed: feed,
        formula: FeedFormula.fromJson(supplied),
        batchDate: batchDate,
        plannedQuantityGrams: 500000,
      ),
    );
    expect(created.ingredientRequirementSnapshot, {3: 400000, 4: 125000});
  });

  test('a backwards device clock blocks the next action without fabricating a timestamp', () async {
    final id = (await fixture.service.createProduction(fixture.request()))
        .clientBatchUuid;
    fixture.clock = fixture.clock.subtract(const Duration(seconds: 1));
    await expectLater(
      fixture.service.startProduction(id),
      rejects('clock_moved_backward'),
    );
    expect((await fixture.store.batch(id))!.isPending, isTrue);
    fixture.clock = fixture.clock.add(const Duration(seconds: 1));
    final batch = await fixture.service.startProduction(id);
    expect(batch.localStartedAt, batch.createdAt);
  });

  test(
    'concurrent services share creation intent and serialize each transition',
    () async {
      final other = LifecycleFixture(storage);
      final request = fixture.request();
      final created = await Future.wait([
        fixture.service.createProduction(request),
        other.service.createProduction(request),
      ]);
      final id = created.first.clientBatchUuid;
      expect(created.last.clientBatchUuid, id);
      expect(await fixture.store.operationsForBatch(id), hasLength(1));
      await expectLater(
        fixture.service.createProduction(
          fixture.request(intent: request.intent, grams: 300000),
        ),
        rejects('creation_intent_conflict'),
      );
      for (final actions in [
        () => [
          fixture.service.startProduction(id),
          other.service.startProduction(id),
        ],
        () => [
          fixture.service.finishProduction(id),
          other.service.finishProduction(id),
        ],
        () => [
          fixture.service.completeProduction(
            clientBatchUuid: id,
            actualOutputGrams: 0,
          ),
          other.service.completeProduction(
            clientBatchUuid: id,
            actualOutputGrams: 0,
          ),
        ],
      ]) {
        final results = await Future.wait(actions().map(outcome));
        expect(results.whereType<MobileProductionBatch>(), hasLength(1));
        expect(results.whereType<String>(), ['invalid_transition']);
      }
      expect(
        (await fixture.store.operationsForBatch(id))
            .map((item) => item.sequenceNumber),
        [1, 2, 3, 4],
      );
    },
  );

  test('failed writes and interrupted acknowledgements recover without a duplicate creation', () async {
    final request = fixture.request();
    storage.failWrites = true;
    await expectLater(
      fixture.service.createProduction(request),
      rejects('recording_unconfirmed'),
    );
    expect(await fixture.store.batches(), isEmpty);
    storage.failWrites = false;
    storage.afterJournalWrite = () async =>
        throw StateError('Process interrupted after the append');
    await expectLater(
      fixture.service.createProduction(request),
      rejects('recording_unconfirmed'),
    );
    storage.afterJournalWrite = null;
    final reopened = LifecycleFixture(storage);
    reopened.reads.verifyOfflineProduction = null;
    expect(
      (await reopened.store.batch(request.intent.clientBatchUuid))!.isPending,
      isTrue,
    );
    final retried = await reopened.service.createProduction(request);
    final journal = await reopened.store.operationsForBatch(
      retried.clientBatchUuid,
    );
    expect(journal, hasLength(1));
    expect(journal.single.operationUuid, request.intent.operationUuid);
  });

  test(
    'a dropped append fails read-back verification and can be retried',
    () async {
      final request = fixture.request();
      storage.afterJournalWrite = () async {
        storage.rows.remove((
          journalTable,
          fixture.scope,
          '${request.intent.clientBatchUuid}/1',
        ));
      };
      await expectLater(
        fixture.service.createProduction(request),
        rejects('recording_unconfirmed'),
      );
      expect(await fixture.store.batches(), isEmpty);
      storage.afterJournalWrite = null;
      expect(
        (await fixture.service.createProduction(request)).isPending,
        isTrue,
      );
    },
  );

  test('duplicate operation UUID, occupied sequence, and immutable payload changes are rejected', () async {
    final first = await fixture.service.createProduction(fixture.request());
    final original = (await fixture.store.operationsForBatch(
      first.clientBatchUuid,
    )).single;
    final otherUuid = fixture.request().intent.clientBatchUuid;
    final duplicate = MobileProductionOperation.fromJson({
      ...original.toJson(),
      'client_batch_uuid': otherUuid,
    });
    await expectLater(
      fixture.store.appendOperation(duplicate),
      rejects('operation_uuid_conflict'),
    );
    final occupied = MobileProductionOperation.fromJson({
      ...original.toJson(),
      'operation_uuid': lifecycleUuid(202),
    });
    await expectLater(
      fixture.store.appendOperation(occupied),
      rejects('invalid_sequence'),
    );
    final changed = MobileProductionOperation.fromJson({
      ...original.toJson(),
      'payload': {...original.immutablePayload, 'remarks': 'Changed'},
    });
    await expectLater(
      fixture.store.updateOperationSyncState(changed),
      rejects('immutable_operation'),
    );
    final attempt = original.withSyncState(
      MobileProductionDelivery(attempts: 1, lastAttempt: fixture.clock),
    );
    await fixture.store.updateOperationSyncState(attempt);
    expect(
      (await fixture.store.operation(original.operationUuid))!.toApiPayload(),
      original.toApiPayload(),
    );
    expect(
      (await fixture.store.operation(original.operationUuid))!
          .delivery
          .attempts,
      1,
    );
  });

  test('sequence gaps, corrupt rows, and unsupported versions remain quarantined and distinguishable', () async {
    final gaps = await fixture.service.createProduction(fixture.request());
    await fixture.service.startProduction(gaps.clientBatchUuid);
    await fixture.service.finishProduction(gaps.clientBatchUuid);
    storage.rows.remove((
      journalTable,
      fixture.scope,
      '${gaps.clientBatchUuid}/2',
    ));
    final badKey = '${lifecycleUuid(80)}/1';
    final versionKey = '${lifecycleUuid(81)}/1';
    storage.rows[(journalTable, fixture.scope, badKey)] = {
      'version': 1,
      'payload': [],
    };
    storage.rows[(journalTable, fixture.scope, versionKey)] = {'version': 3};
    final valid = await fixture.service.createProduction(fixture.request());
    final result = await fixture.store.recover();
    expect(result.batches.map((item) => item.clientBatchUuid), [
      valid.clientBatchUuid,
    ]);
    expect(
      result.issues.map((item) => item.reason),
      unorderedEquals(MobileProductionRecoveryReason.values),
    );
    expect(storage.rows[(journalTable, fixture.scope, versionKey)], {
      'version': 3,
    });
    expect(storage.rows[(journalTable, fixture.scope, badKey)], {
      'version': 1,
      'payload': [],
    });
    await expectLater(
      fixture.store.operationsForBatch(gaps.clientBatchUuid),
      rejects('journal_requires_review'),
    );
    expect(await fixture.store.allOperations(), hasLength(1));
  });

  test('account switching isolates journals and does not publish an old in-flight result', () async {
    final request = fixture.request();
    final writing = Completer<void>();
    final release = Completer<void>();
    storage.beforeJournalWrite = () async {
      writing.complete();
      await release.future;
    };
    final active = outcome(fixture.service.createProduction(request));
    await writing.future;
    fixture.select(otherStaff);
    release.complete();
    expect(await active, 'account_changed');
    expect(await fixture.store.batch(request.intent.clientBatchUuid), isNull);
    fixture.select(productionStaff);
    final saved = (await fixture.store.operationsForBatch(
      request.intent.clientBatchUuid,
    )).single;
    fixture.select(otherStaff);
    await expectLater(
      fixture.store.updateOperationSyncState(saved),
      rejects('account_changed'),
    );
    await expectLater(
      fixture.service.startProduction(request.intent.clientBatchUuid),
      rejects('batch_not_found'),
    );
  });

  test('session invalidation during asynchronous verification prevents a journal write', () async {
    final verifyBegan = Completer<void>();
    final verification = Completer<bool>();
    fixture.reads.verifyOfflineProduction = (_, _, _) {
      verifyBegan.complete();
      return verification.future;
    };
    final request = fixture.request();
    final recording = outcome(fixture.service.createProduction(request));
    await verifyBegan.future;
    fixture.select(null);
    verification.complete(true);
    expect(await recording, 'account_changed');
    fixture.select(productionStaff);
    expect(await fixture.store.batch(request.intent.clientBatchUuid), isNull);
  });

  test('cashiers, customers, and unapproved staff cannot access or create lifecycle batches', () async {
    for (final (role, status) in [
      (User.roleCashier, User.statusApproved),
      (User.roleCustomer, User.statusApproved),
      (User.roleProductionStaff, 'pending'),
    ]) {
      fixture.select(
        User(
          id: 3,
          firstName: 'Other',
          lastName: 'Role',
          email: 'role@example.test',
          role: role,
          status: status,
        ),
      );
      await expectLater(
        fixture.service.createProduction(fixture.request()),
        rejects('ineligible_account'),
      );
      await expectLater(fixture.store.recover(), rejects('ineligible_account'));
    }
  });

  test('the preferences-backed journal survives recreation and keeps legacy rows and snapshots', () async {
    SharedPreferences.setMockInitialValues({});
    final local = LifecycleFixture(BrowserOfflineStorage());
    await local.cacheRecipe();
    for (final kind in OfflineKind.values) {
      final operation = OfflineOperation(
        id: 'legacy-${kind.name}',
        kind: kind,
        payload: {'submission_token': 'legacy'},
        createdAt: local.clock,
      );
      await local.reads.store.saveOperation(
        local.scope,
        operation.id,
        operation.toJson(),
      );
    }
    await local.reads.store.saveProductionReadiness(local.scope, {
      'version': 1,
      'status': 'ready',
    });
    final request = local.request();
    final created = await local.service.createProduction(request);
    await local.service.startProduction(created.clientBatchUuid);
    final restarted = LifecycleFixture(BrowserOfflineStorage());
    final loaded = (await restarted.store.batch(created.clientBatchUuid))!;
    expect(loaded.isInProgress, isTrue);
    expect(
      (await restarted.store.operation(request.intent.operationUuid))!
          .immutablePayload['formula_version'],
      lifecycleRevision,
    );
    expect(
      (await restarted.reads.store.operations(local.scope))
          .map(OfflineOperation.fromJson)
          .map((record) => record.kind),
      unorderedEquals(OfflineKind.values),
    );
    expect(await restarted.reads.store.readProductionReadiness(local.scope), {
      'version': 1,
      'status': 'ready',
    });
    expect(
      await restarted.reads.store.snapshot(
        local.scope,
        local.key('/feed-formulas/22/options'),
      ),
      isNotNull,
    );
    expect(
      await restarted.reads.store.snapshot(
        local.scope,
        local.key('/inventory'),
      ),
      isNotNull,
    );
    await restarted.reads.store.clearSnapshots(local.scope);
    expect(
      (await restarted.store.batch(created.clientBatchUuid))!.isInProgress,
      isTrue,
    );
    expect(
      (await restarted.reads.store.operations(local.scope)),
      hasLength(OfflineKind.values.length),
    );
    expect(
      jsonEncode(loaded.formulationSnapshot.toJson()),
      contains('Starter reference'),
    );
  });
}

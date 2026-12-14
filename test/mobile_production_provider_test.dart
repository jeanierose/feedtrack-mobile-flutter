import 'dart:async';

import 'package:feedtrack_fluttermobile/models/mobile_production_status.dart';
import 'package:feedtrack_fluttermobile/models/production_lifecycle_capabilities.dart';
import 'package:feedtrack_fluttermobile/models/user.dart';
import 'package:feedtrack_fluttermobile/offline/mobile_production_store.dart';
import 'package:feedtrack_fluttermobile/offline/offline_store.dart';
import 'package:feedtrack_fluttermobile/providers/mobile_production_provider.dart';
import 'package:flutter_test/flutter_test.dart';

import 'mobile_production_lifecycle_test.dart'
    show LifecycleFixture, InterruptibleStorage, journalTable, otherStaff;

import 'mobile_production_models_test.dart' show lifecycleUuid;

import 'production_formulation_cache_test.dart' show productionStaff;

const fixtureCreation = ProductionLifecycleCapabilities(
  localMutationEnabled: true,
  provisionalInventoryEnabled: true,
  synchronizationEnabled: true,
);

Matcher recordingError(String code) => throwsA(
  isA<MobileProductionException>().having((value) => value.code, 'code', code),
);

class ProviderTestStorage extends InterruptibleStorage {
  bool failJournalReads = false;

  Future<void> Function()? beforeJournalRead;

  @override
  Future<Map<String, Json?>> keyedRows(OfflineTable table, String scope) async {
    if (table != OfflineTable.productionLifecycleOperations) {
      return super.keyedRows(table, scope);
    }

    if (failJournalReads) {
      throw StateError('Simulated production journal read failure');
    }

    // Capture the rows before delaying the response.
    // This allows tests to simulate an older read
    // completing after a newer request.
    final captured = await super.keyedRows(table, scope);

    final hook = beforeJournalRead;

    if (hook != null) {
      await hook();
    }

    return captured;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late InterruptibleStorage storage;

  late LifecycleFixture fixture;

  late MobileProductionProvider provider;

  setUp(() async {
    storage = InterruptibleStorage();

    fixture = LifecycleFixture(storage);

    await fixture.cacheRecipe();

    provider = MobileProductionProvider(lifecycle: fixture.service);
  });

  tearDown(() {
    provider.dispose();
  });

  test(
    'Finish blocks overlapping writes and recovers its original operation',
    () async {
      final created = await fixture.service.createProduction(fixture.request());
      final id = created.clientBatchUuid;
      await fixture.service.startProduction(id);
      final enabled = MobileProductionProvider(
        lifecycle: fixture.service,
        capabilities: fixtureCreation,
      );
      addTearDown(enabled.dispose);
      await enabled.select(productionStaff);
      final began = Completer<void>();
      final release = Completer<void>();
      storage.beforeJournalWrite = () async {
        began.complete();
        await release.future;
      };
      storage.afterJournalWrite = () async =>
          throw StateError('Lost acknowledgment');
      final recording = enabled.finishProduction(id);
      final failure = expectLater(
        recording,
        recordingError('recording_unconfirmed'),
      );
      await began.future;
      try {
        expect(enabled.findBatch(id)?.isInProgress, isTrue);
        await expectLater(
          enabled.finishProduction(id),
          recordingError('recording_in_progress'),
        );
      } finally {
        release.complete();
      }
      await failure;
      final journal = await fixture.store.operationsForBatch(id);
      expect(journal, hasLength(3));
      expect(journal.last.immutablePayload, isEmpty);
      await expectLater(
        enabled.finishProduction(id),
        recordingError('recording_unconfirmed'),
      );
      await enabled.refresh();
      expect(enabled.findBatch(id)?.isAwaitingResults, isTrue);
      expect(
        (await fixture.store.operationsForBatch(id)).last.operationUuid,
        journal.last.operationUuid,
      );
      final inventory = await fixture.reads.store.snapshot(
        fixture.scope,
        fixture.key('/inventory'),
      );
      expect(inventory?.data, {'data': []});
    },
  );

  Future<String> awaitingId() async {
    final created = await fixture.service.createProduction(fixture.request());
    final id = created.clientBatchUuid;
    await fixture.service.startProduction(id);
    await fixture.service.finishProduction(id);
    return id;
  }

  for (final dispose in [false, true]) {
    test(
      'completion cannot publish after ${dispose ? 'disposal' : 'account switching'}',
      () async {
        final id = await awaitingId();
        final enabled = MobileProductionProvider(
          lifecycle: fixture.service,
          capabilities: fixtureCreation,
        );
        var disposed = false;
        addTearDown(() {
          if (!disposed) enabled.dispose();
        });
        await enabled.select(productionStaff);
        var notifications = 0;
        enabled.addListener(() => notifications++);
        final began = Completer<void>();
        final release = Completer<void>();
        storage.beforeJournalWrite = () async {
          began.complete();
          await release.future;
        };
        final pending = enabled.completeProduction(
          clientBatchUuid: id,
          actualOutputGrams: 490125,
        );
        final failed = expectLater(pending, recordingError('account_changed'));
        await began.future;
        final int beforeOldResult;
        try {
          await expectLater(
            enabled.completeProduction(
              clientBatchUuid: id,
              actualOutputGrams: 0,
            ),
            recordingError('recording_in_progress'),
          );
          if (dispose) {
            enabled.dispose();
            disposed = true;
          } else {
            fixture.select(otherStaff);
            await enabled.select(otherStaff);
            expect(enabled.operationsForBatch(id), isEmpty);
          }
          beforeOldResult = notifications;
        } finally {
          release.complete();
        }
        await failed;
        expect(notifications, beforeOldResult);
        expect(enabled.findBatch(id), isNull);
        fixture.select(productionStaff);
        final journal = await fixture.store.operationsForBatch(id);
        expect(journal, hasLength(4));
        expect(journal.last.immutablePayload['actual_output_kg'], '490.125');
      },
    );
  }

  test(
    'damaged unscoped evidence prevents clearing an uncertain completion',
    () async {
      final id = await awaitingId();
      final enabled = MobileProductionProvider(
        lifecycle: fixture.service,
        capabilities: fixtureCreation,
      );
      addTearDown(enabled.dispose);
      await enabled.select(productionStaff);
      storage.failWrites = true;
      await expectLater(
        enabled.completeProduction(clientBatchUuid: id, actualOutputGrams: 0),
        recordingError('recording_unconfirmed'),
      );
      storage.failWrites = false;
      final damaged = (journalTable, fixture.scope, 'damaged-record');
      storage.rows[damaged] = {'version': 99};
      await enabled.refresh();
      expect(enabled.findBatch(id)?.isAwaitingResults, isTrue);
      expect(enabled.hasUnconfirmedBatch(id), isTrue);
      await expectLater(
        enabled.completeProduction(clientBatchUuid: id, actualOutputGrams: 0),
        recordingError('recording_unconfirmed'),
      );
      storage.rows.remove(damaged);
      await enabled.refresh();
      expect(enabled.hasUnconfirmedBatch(id), isFalse);
      final completed = await enabled.completeProduction(
        clientBatchUuid: id,
        actualOutputGrams: 0,
      );
      expect(completed.actualOutputGrams, 0);
      expect(await fixture.store.operationsForBatch(id), hasLength(4));
    },
  );

  group('creation rollout and recovery', () {
    Future<MobileProductionProvider> enabled({bool dispose = true}) async {
      final value = MobileProductionProvider(
        lifecycle: fixture.service,
        capabilities: fixtureCreation,
      );
      if (dispose) addTearDown(value.dispose);
      await value.select(productionStaff);
      return value;
    }

    test(
      'default and incomplete capabilities refuse direct production creation',
      () async {
        await provider.select(productionStaff);
        final partial = MobileProductionProvider(
          lifecycle: fixture.service,
          capabilities: const ProductionLifecycleCapabilities(
            localMutationEnabled: true,
            provisionalInventoryEnabled: true,
          ),
        );
        addTearDown(partial.dispose);
        await partial.select(productionStaff);
        final request = fixture.request();
        for (final selected in [provider, partial]) {
          expect(selected.canCreateProduction, isFalse);
          await expectLater(
            selected.createProduction(request),
            recordingError('lifecycle_creation_disabled'),
          );
        }
        expect(await fixture.store.allOperations(), isEmpty);
      },
    );

    test('fixture creation refreshes the actual journal and retains the active filter', () async {
      final selected = await enabled();
      selected.selectStatus(MobileProductionStatus.completed);
      final request = fixture.request();
      final result = await selected.createProduction(request);
      expect(result.isPending, isTrue);
      expect(result.clientBatchUuid, request.intent.clientBatchUuid);
      expect(
        selected.pendingBatches.single.toJson(),
        (await fixture.store.batch(result.clientBatchUuid))!.toJson(),
      );
      expect(selected.filteredBatches, isEmpty);
      expect(selected.selectedStatus, MobileProductionStatus.completed);
      expect(selected.isRecording, isFalse);
    });

    test(
      'overlapping taps and concurrent refresh keep one recorded operation',
      () async {
        final selected = await enabled();
        final began = Completer<void>();
        final release = Completer<void>();
        storage.beforeJournalWrite = () async {
          began.complete();
          await release.future;
        };
        final request = fixture.request();
        final pending = selected.createProduction(request);
        await began.future;
        await selected.refresh();
        expect(selected.isRecording, isTrue);
        await expectLater(
          selected.createProduction(request),
          recordingError('recording_in_progress'),
        );
        release.complete();
        await pending;
        expect(await fixture.store.allOperations(), hasLength(1));
      },
    );

    test('an interrupted acknowledgment recovers the persisted intent without rewriting', () async {
      final selected = await enabled();
      final request = fixture.request();
      storage.afterJournalWrite = () async =>
          throw StateError('Simulated interrupted acknowledgment');
      await expectLater(
        selected.createProduction(request),
        recordingError('recording_unconfirmed'),
      );
      expect(selected.mutationErrorCode, 'recording_unconfirmed');
      expect(identical(selected.unconfirmedCreation, request), isTrue);
      expect(selected.canCreateProduction, isFalse);
      await expectLater(
        selected.retryUnconfirmedCreation(),
        recordingError('recording_unconfirmed'),
      );
      final recovered = await selected.recoverCreation();
      expect(recovered?.clientBatchUuid, request.intent.clientBatchUuid);
      expect(
        (await fixture.store.allOperations()).single.operationUuid,
        request.intent.operationUuid,
      );
      expect(selected.unconfirmedCreation, isNull);
    });

    test('a write that never landed can retry the exact request after journal recovery', () async {
      final selected = await enabled();
      final request = fixture.request();
      storage.failWrites = true;
      await expectLater(
        selected.createProduction(request),
        recordingError('recording_unconfirmed'),
      );
      expect(await selected.recoverCreation(), isNull);
      expect(selected.canRetryUnconfirmed, isTrue);
      storage.failWrites = false;
      final batch = await selected.retryUnconfirmedCreation();
      expect(batch.clientBatchUuid, request.intent.clientBatchUuid);
      expect(
        (await fixture.store.allOperations()).single.operationUuid,
        request.intent.operationUuid,
      );
    });

    test(
      'insufficient cached stock refuses recording at the application boundary',
      () async {
        final selected = await enabled();
        await expectLater(
          selected.createProduction(fixture.request(grams: 2000000)),
          recordingError('insufficient_stock'),
        );
        expect(selected.mutationErrorCode, 'insufficient_stock');
        expect(await fixture.store.allOperations(), isEmpty);
      },
    );

    for (final dispose in [false, true]) {
      test(
        'a late write cannot publish after ${dispose ? 'provider disposal' : 'account switching'}',
        () async {
          final selected = await enabled(dispose: !dispose);
          final began = Completer<void>();
          final release = Completer<void>();
          storage.beforeJournalWrite = () async {
            began.complete();
            await release.future;
          };
          final request = fixture.request();
          final pending = expectLater(
            selected.createProduction(request),
            recordingError('account_changed'),
          );
          await began.future;
          if (dispose) {
            selected.dispose();
          } else {
            fixture.select(otherStaff);
            await selected.select(otherStaff);
          }
          release.complete();
          await pending;
          expect(selected.batches, isEmpty);
          expect(selected.mutationErrorCode, isNull);
          expect(selected.isRecording, isFalse);
          fixture.select(productionStaff);
          expect(
            (await fixture.store.batch(request.intent.clientBatchUuid))
                ?.isPending,
            isTrue,
          );
        },
      );
    }
  });

  test('approved production staff can load an empty journal', () async {
    await provider.select(productionStaff);

    expect(provider.isAvailable, isTrue);
    expect(provider.hasLoaded, isTrue);
    expect(provider.loading, isFalse);
    expect(provider.isEmpty, isTrue);
    expect(provider.hasError, isFalse);

    expect(provider.batches, isEmpty);
    expect(provider.totalCount, 0);
    expect(provider.pendingOperationCount, 0);
    expect(provider.recoveryIssueCount, 0);
  });

  test('provider restores a persisted pending production batch', () async {
    final created = await fixture.service.createProduction(fixture.request());

    await provider.select(productionStaff);

    expect(provider.hasLoaded, isTrue);
    expect(provider.totalCount, 1);
    expect(provider.pendingCount, 1);
    expect(provider.activeCount, 1);
    expect(provider.unsynchronizedCount, 1);
    expect(provider.pendingOperationCount, 1);

    final batch = provider.findBatch(created.clientBatchUuid);

    expect(batch, isNotNull);
    expect(batch!.isPending, isTrue);

    expect(batch.clientBatchUuid, created.clientBatchUuid);

    expect(batch.plannedQuantityGrams, created.plannedQuantityGrams);
  });

  test('provider refresh reflects the recorded lifecycle', () async {
    final created = await fixture.service.createProduction(fixture.request());

    final id = created.clientBatchUuid;

    await provider.select(productionStaff);

    expect(provider.pendingCount, 1);

    await fixture.service.startProduction(id);

    await provider.refresh();

    expect(provider.pendingCount, 0);
    expect(provider.inProgressCount, 1);
    expect(provider.pendingOperationCount, 2);

    await fixture.service.finishProduction(id);

    await provider.refresh();

    expect(provider.inProgressCount, 0);
    expect(provider.awaitingResultsCount, 1);
    expect(provider.pendingOperationCount, 3);

    await fixture.service.completeProduction(
      clientBatchUuid: id,
      actualOutputGrams: 490125,
    );

    await provider.refresh();

    expect(provider.awaitingResultsCount, 0);
    expect(provider.completedCount, 1);
    expect(provider.activeCount, 0);

    expect(provider.pendingOperationCount, 4);

    final completed = provider.findBatch(id)!;

    expect(completed.actualOutputGrams, 490125);
    expect(completed.serverStatus, isNull);
    expect(completed.hasPendingOperations, isTrue);
  });

  test('provider filters all five production statuses', () async {
    final pending = await fixture.service.createProduction(fixture.request());

    final started = await fixture.service.createProduction(fixture.request());

    await fixture.service.startProduction(started.clientBatchUuid);

    final awaiting = await fixture.service.createProduction(fixture.request());

    await fixture.service.startProduction(awaiting.clientBatchUuid);

    await fixture.service.finishProduction(awaiting.clientBatchUuid);

    final completed = await fixture.service.createProduction(fixture.request());

    await fixture.service.startProduction(completed.clientBatchUuid);

    await fixture.service.finishProduction(completed.clientBatchUuid);

    await fixture.service.completeProduction(
      clientBatchUuid: completed.clientBatchUuid,
      actualOutputGrams: 490000,
    );

    final cancelled = await fixture.service.createProduction(fixture.request());

    await fixture.service.cancelProduction(
      clientBatchUuid: cancelled.clientBatchUuid,
      reason: 'Schedule changed',
    );

    await provider.select(productionStaff);

    expect(provider.totalCount, 5);
    expect(provider.pendingCount, 1);
    expect(provider.inProgressCount, 1);
    expect(provider.awaitingResultsCount, 1);
    expect(provider.completedCount, 1);
    expect(provider.cancelledCount, 1);
    expect(provider.activeCount, 3);

    expect(provider.pendingOperationCount, 12);

    final expected = {
      MobileProductionStatus.pending: pending.clientBatchUuid,
      MobileProductionStatus.inProgress: started.clientBatchUuid,
      MobileProductionStatus.awaitingResults: awaiting.clientBatchUuid,
      MobileProductionStatus.completed: completed.clientBatchUuid,
      MobileProductionStatus.cancelled: cancelled.clientBatchUuid,
    };

    for (final entry in expected.entries) {
      provider.selectStatus(entry.key);

      expect(provider.filteredBatches, hasLength(1));

      expect(provider.filteredBatches.single.clientBatchUuid, entry.value);
    }

    provider.clearFilter();

    expect(provider.selectedStatus, isNull);
    expect(provider.filteredBatches, hasLength(5));
  });

  test('provider distinguishes an empty filtered list '
      'from an empty journal', () async {
    await fixture.service.createProduction(fixture.request());

    await provider.select(productionStaff);

    provider.selectStatus(MobileProductionStatus.completed);

    expect(provider.filteredBatches, isEmpty);
    expect(provider.batches, hasLength(1));
    expect(provider.isEmpty, isFalse);

    provider.clearFilter();

    expect(provider.filteredBatches, hasLength(1));
  });

  test('provider restores batches after recreation', () async {
    final created = await fixture.service.createProduction(fixture.request());

    await fixture.service.startProduction(created.clientBatchUuid);

    final restoredFixture = LifecycleFixture(storage);

    final restoredProvider = MobileProductionProvider(
      lifecycle: restoredFixture.service,
    );

    addTearDown(restoredProvider.dispose);

    await restoredProvider.select(productionStaff);

    expect(restoredProvider.hasLoaded, isTrue);
    expect(restoredProvider.totalCount, 1);
    expect(restoredProvider.inProgressCount, 1);

    expect(restoredProvider.pendingOperationCount, 2);

    expect(
      restoredProvider.findBatch(created.clientBatchUuid)!.isInProgress,
      isTrue,
    );
  });

  test('provider preserves recovery diagnostics '
      'without deleting damaged records', () async {
    final valid = await fixture.service.createProduction(fixture.request());

    final badKey = '${lifecycleUuid(80)}/1';

    final versionKey = '${lifecycleUuid(81)}/1';

    storage.rows[(
      OfflineTable.productionLifecycleOperations,
      fixture.scope,
      badKey,
    )] = {
      'version': 1,
      'payload': [],
    };

    storage.rows[(
      OfflineTable.productionLifecycleOperations,
      fixture.scope,
      versionKey,
    )] = {
      'version': 99,
    };

    await provider.select(productionStaff);

    expect(provider.hasLoaded, isTrue);
    expect(provider.totalCount, 1);
    expect(provider.recoveryIssueCount, 2);
    expect(provider.requiresReview, isTrue);

    expect(provider.findBatch(valid.clientBatchUuid), isNotNull);

    expect(
      provider.recoveryIssues.map((issue) => issue.reason),
      unorderedEquals([
        MobileProductionRecoveryReason.malformedRecord,
        MobileProductionRecoveryReason.unsupportedVersion,
      ]),
    );

    expect(
      storage.rows[(
        OfflineTable.productionLifecycleOperations,
        fixture.scope,
        versionKey,
      )],
      {'version': 99},
    );

    expect(
      storage.rows[(
        OfflineTable.productionLifecycleOperations,
        fixture.scope,
        badKey,
      )],
      {'version': 1, 'payload': []},
    );
  });

  test('account switching clears the previous account records', () async {
    final first = await fixture.service.createProduction(fixture.request());

    await provider.select(productionStaff);

    expect(provider.totalCount, 1);

    provider.selectStatus(MobileProductionStatus.pending);

    fixture.select(otherStaff);

    // Old records must immediately become inaccessible
    // even before provider selection completes.
    expect(provider.batches, isEmpty);

    await provider.select(otherStaff);

    expect(provider.isAvailable, isTrue);
    expect(provider.isEmpty, isTrue);
    expect(provider.selectedStatus, isNull);

    expect(provider.findBatch(first.clientBatchUuid), isNull);

    await fixture.cacheRecipe();

    final second = await fixture.service.createProduction(fixture.request());

    await provider.refresh();

    expect(provider.totalCount, 1);

    expect(provider.findBatch(second.clientBatchUuid), isNotNull);

    expect(provider.findBatch(first.clientBatchUuid), isNull);

    fixture.select(productionStaff);

    await provider.select(productionStaff);

    expect(provider.totalCount, 1);

    expect(provider.findBatch(first.clientBatchUuid), isNotNull);

    expect(provider.findBatch(second.clientBatchUuid), isNull);
  });

  test('logout clears the displayed state but preserves the journal', () async {
    final created = await fixture.service.createProduction(fixture.request());

    await provider.select(productionStaff);

    expect(provider.totalCount, 1);

    fixture.select(null);

    await provider.select(null);

    expect(provider.isAvailable, isFalse);
    expect(provider.hasLoaded, isFalse);
    expect(provider.batches, isEmpty);
    expect(provider.recoveryIssues, isEmpty);
    expect(provider.error, isNull);
    expect(provider.pendingOperationCount, 0);

    fixture.select(productionStaff);

    await provider.select(productionStaff);

    expect(provider.totalCount, 1);

    expect(provider.findBatch(created.clientBatchUuid), isNotNull);
  });

  test('ineligible users cannot load production journal records', () async {
    await fixture.service.createProduction(fixture.request());

    for (final (role, status) in [
      (User.roleCashier, User.statusApproved),
      (User.roleCustomer, User.statusApproved),
      (User.roleProductionStaff, 'pending'),
    ]) {
      final user = User(
        id: 3,
        firstName: 'Other',
        lastName: 'Role',
        email: 'role@example.test',
        role: role,
        status: status,
      );

      fixture.select(user);

      await provider.select(user);

      expect(provider.isAvailable, isFalse);
      expect(provider.hasLoaded, isFalse);
      expect(provider.batches, isEmpty);
      expect(provider.totalCount, 0);

      await provider.refresh();

      expect(provider.batches, isEmpty);
    }
  });

  test('provider exposes immutable batch collections', () async {
    await fixture.service.createProduction(fixture.request());

    await provider.select(productionStaff);

    expect(() => provider.batches.clear(), throwsUnsupportedError);

    expect(() => provider.pendingBatches.clear(), throwsUnsupportedError);

    expect(provider.totalCount, 1);
  });

  test('provider notifies listeners during journal loading', () async {
    final loadingStates = <bool>[];

    provider.addListener(() {
      loadingStates.add(provider.loading);
    });

    await provider.select(productionStaff);

    expect(loadingStates, contains(true));
    expect(loadingStates.last, isFalse);
    expect(provider.hasLoaded, isTrue);
  });

  test('provider handles journal read failure and '
      'recovers after a successful retry', () async {
    final controlledStorage = ProviderTestStorage();

    final localFixture = LifecycleFixture(controlledStorage);

    await localFixture.cacheRecipe();

    final created = await localFixture.service.createProduction(
      localFixture.request(),
    );

    final localProvider = MobileProductionProvider(
      lifecycle: localFixture.service,
    );

    addTearDown(localProvider.dispose);

    // Fail the first journal read.
    controlledStorage.failJournalReads = true;

    await localProvider.select(productionStaff);

    expect(localProvider.loading, isFalse);
    expect(localProvider.hasError, isTrue);
    expect(localProvider.hasLoaded, isFalse);
    expect(localProvider.isEmpty, isFalse);
    expect(localProvider.batches, isEmpty);

    expect(localProvider.error, contains('local production journal'));

    // Restore storage and retry.
    controlledStorage.failJournalReads = false;

    await localProvider.refresh();

    expect(localProvider.loading, isFalse);
    expect(localProvider.hasError, isFalse);
    expect(localProvider.error, isNull);
    expect(localProvider.hasLoaded, isTrue);
    expect(localProvider.totalCount, 1);

    expect(localProvider.findBatch(created.clientBatchUuid), isNotNull);

    // A later refresh failure should preserve
    // the last successfully loaded records.
    controlledStorage.failJournalReads = true;

    await localProvider.refresh();

    expect(localProvider.hasError, isTrue);
    expect(localProvider.hasLoaded, isTrue);
    expect(localProvider.totalCount, 1);

    controlledStorage.failJournalReads = false;

    await localProvider.refresh();

    expect(localProvider.hasError, isFalse);
    expect(localProvider.totalCount, 1);
  });

  test('unfinished journal read cannot expose records '
      'after switching accounts', () async {
    final controlledStorage = ProviderTestStorage();

    final localFixture = LifecycleFixture(controlledStorage);

    await localFixture.cacheRecipe();

    final created = await localFixture.service.createProduction(
      localFixture.request(),
    );

    final localProvider = MobileProductionProvider(
      lifecycle: localFixture.service,
    );

    addTearDown(localProvider.dispose);

    final readStarted = Completer<void>();
    final releaseRead = Completer<void>();

    controlledStorage.beforeJournalRead = () async {
      if (!readStarted.isCompleted) {
        readStarted.complete();
        await releaseRead.future;
      }
    };

    final firstSelection = localProvider.select(productionStaff);

    await readStarted.future;

    expect(localProvider.loading, isTrue);

    // Switch accounts while the first read
    // is still waiting to complete.
    localFixture.select(otherStaff);

    controlledStorage.beforeJournalRead = null;

    await localProvider.select(otherStaff);

    expect(localProvider.isAvailable, isTrue);
    expect(localProvider.hasLoaded, isTrue);
    expect(localProvider.batches, isEmpty);

    // Complete the old account's read.
    releaseRead.complete();

    await firstSelection;

    expect(localProvider.loading, isFalse);
    expect(localProvider.hasError, isFalse);
    expect(localProvider.batches, isEmpty);

    expect(localProvider.findBatch(created.clientBatchUuid), isNull);

    // Return to the original account.
    localFixture.select(productionStaff);

    await localProvider.select(productionStaff);

    expect(localProvider.totalCount, 1);

    expect(localProvider.findBatch(created.clientBatchUuid), isNotNull);
  });

  test('an older refresh cannot overwrite a newer '
      'production journal result', () async {
    final controlledStorage = ProviderTestStorage();

    final localFixture = LifecycleFixture(controlledStorage);

    await localFixture.cacheRecipe();

    final created = await localFixture.service.createProduction(
      localFixture.request(),
    );

    final localProvider = MobileProductionProvider(
      lifecycle: localFixture.service,
    );

    addTearDown(localProvider.dispose);

    await localProvider.select(productionStaff);

    expect(localProvider.pendingCount, 1);

    final readStarted = Completer<void>();
    final releaseRead = Completer<void>();

    controlledStorage.beforeJournalRead = () async {
      if (!readStarted.isCompleted) {
        readStarted.complete();

        await releaseRead.future;
      }
    };

    // Start a refresh that captures the old
    // Pending production state.
    final olderRefresh = localProvider.refresh();

    await readStarted.future;

    controlledStorage.beforeJournalRead = null;

    // Record a new lifecycle operation.
    await localFixture.service.startProduction(created.clientBatchUuid);

    // Load the latest In Progress state.
    await localProvider.refresh();

    expect(localProvider.pendingCount, 0);
    expect(localProvider.inProgressCount, 1);
    expect(localProvider.pendingOperationCount, 2);

    // Allow the older Pending result to return.
    releaseRead.complete();

    await olderRefresh;

    // The newer result must remain active.
    expect(localProvider.pendingCount, 0);
    expect(localProvider.inProgressCount, 1);
    expect(localProvider.pendingOperationCount, 2);
    expect(localProvider.loading, isFalse);
    expect(localProvider.hasError, isFalse);
  });

  test('disposing the provider during an unfinished '
      'read prevents further notifications', () async {
    final controlledStorage = ProviderTestStorage();

    final localFixture = LifecycleFixture(controlledStorage);

    await localFixture.cacheRecipe();

    await localFixture.service.createProduction(localFixture.request());

    final localProvider = MobileProductionProvider(
      lifecycle: localFixture.service,
    );

    final readStarted = Completer<void>();
    final releaseRead = Completer<void>();

    controlledStorage.beforeJournalRead = () async {
      if (!readStarted.isCompleted) {
        readStarted.complete();

        await releaseRead.future;
      }
    };

    var notifications = 0;

    localProvider.addListener(() {
      notifications++;
    });

    final selection = localProvider.select(productionStaff);

    await readStarted.future;

    expect(localProvider.loading, isTrue);

    final beforeDisposal = notifications;

    localProvider.dispose();

    releaseRead.complete();

    await selection;

    expect(notifications, beforeDisposal);
    expect(localProvider.isAvailable, isFalse);
    expect(localProvider.batches, isEmpty);
  });
}

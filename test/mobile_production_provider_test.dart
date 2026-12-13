import 'dart:async';

import 'package:feedtrack_fluttermobile/models/mobile_production_status.dart';
import 'package:feedtrack_fluttermobile/models/user.dart';
import 'package:feedtrack_fluttermobile/offline/mobile_production_store.dart';
import 'package:feedtrack_fluttermobile/offline/offline_store.dart';
import 'package:feedtrack_fluttermobile/providers/mobile_production_provider.dart';
import 'package:flutter_test/flutter_test.dart';

import 'mobile_production_lifecycle_test.dart'
    show LifecycleFixture, InterruptibleStorage, otherStaff;

import 'mobile_production_models_test.dart' show lifecycleUuid;

import 'production_formulation_cache_test.dart' show productionStaff;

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

import 'package:feedtrack_fluttermobile/models/mobile_production_operation.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_status.dart';
import 'package:feedtrack_fluttermobile/models/production_inventory_snapshot.dart';
import 'package:feedtrack_fluttermobile/models/production_quantities.dart';
import 'package:feedtrack_fluttermobile/models/provisional_inventory.dart';
import 'package:feedtrack_fluttermobile/offline/offline_operation.dart';
import 'package:feedtrack_fluttermobile/offline/offline_store.dart';
import 'package:feedtrack_fluttermobile/offline/production_inventory_snapshot_store.dart';
import 'package:feedtrack_fluttermobile/services/provisional_inventory_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'mobile_production_lifecycle_test.dart'
    show LifecycleFixture, InterruptibleStorage, otherStaff;
import 'production_formulation_cache_test.dart' show productionStaff;

Json stockRow(int id, int physical, int reserved, {String unit = 'kg'}) => {
  'inventory_id': id,
  'item_type': 'raw_material',
  'raw_material_id': id,
  'feed_id': null,
  'unit': unit,
  'physical_stock': formatProductionKg(physical),
  'reserved_stock': formatProductionKg(reserved),
  'available_stock': formatProductionKg(physical - reserved),
};

Json snapshotBody(
  LifecycleFixture fixture, {
  int physical = 1000000,
  int reserved = 100000,
  int branPhysical = 1000000,
  int branReserved = 0,
  List<MobileProductionOperation> applied = const [],
  List<String> covered = const [],
  String unit = 'kg',
}) => {
  'success': true,
  'data': <String, Object?>{
    'version': 1,
    'snapshot_id': '90000000-0000-4000-8000-000000000001',
    'server_time': '2026-12-14T00:00:00+00:00',
    'user_id': fixture.user!.id,
    'inventory': [
      stockRow(3, physical, reserved, unit: unit),
      stockRow(4, branPhysical, branReserved),
    ],
    'reconciliation': <String, Object?>{
      'complete': true,
      'covered_batches': {
        ...covered,
        if (applied.isNotEmpty) applied.first.clientBatchUuid,
      }.toList(),
      'batches': [
        if (applied.isNotEmpty)
          {
            'client_batch_uuid': applied.first.clientBatchUuid,
            'production_id': 90,
            'last_applied_sequence': applied.last.sequenceNumber,
            'operations': [
              for (final operation in applied)
                {
                  'sequence_number': operation.sequenceNumber,
                  'operation_uuid': operation.operationUuid,
                  'action': operation.action.apiValue,
                  'status': 'applied',
                },
            ],
          },
      ],
    },
  },
};

ProductionInventorySnapshot decode(
  LifecycleFixture fixture,
  Json body, {
  Iterable<String> legacy = const [],
}) => ProductionInventorySnapshot.fromServer(
  body,
  scope: fixture.scope,
  userId: fixture.user!.id,
  downloadedAt: DateTime.utc(2026, 12, 14),
  legacyReceipts: legacy,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late InterruptibleStorage storage;
  late LifecycleFixture fixture;

  setUp(() async {
    storage = InterruptibleStorage();
    fixture = LifecycleFixture(storage);
    await fixture.cacheRecipe();
  });

  test('snapshot decimals and scope survive restart, with an explicit blocked read after write failure', () async {
    final store = ProductionInventorySnapshotStore(fixture.reads);
    final account = store.accountFor(fixture.user)!;
    final valid = decode(
      fixture,
      snapshotBody(fixture, physical: 10001, reserved: 12003),
    );
    await store.replace(account, valid);
    final restarted = ProductionInventorySnapshotStore(fixture.reads);
    expect((await restarted.read(account))?.rows.first.available, -2002);
    fixture.select(otherStaff);
    await expectLater(
      restarted.read(account),
      throwsA(isA<MobileProductionException>()),
    );
    expect(await restarted.read(restarted.accountFor(otherStaff)!), isNull);
    fixture.select(productionStaff);
    final active = store.accountFor(fixture.user)!;
    storage.failWrites = true;
    await expectLater(
      store.replace(active, valid),
      throwsA(isA<MobileProductionException>()),
    );
    expect(await store.read(active), isNull);
  });

  test('rejects malformed quantities, duplicate identities, and responses for a different owner', () {
    for (final invalid in ['1000.1', 'NaN', '1000.1234', 1000, null]) {
      final body = snapshotBody(fixture);
      final rows = (body['data']! as Json)['inventory']! as List<Json>;
      rows.first['physical_stock'] = invalid;
      expect(() => decode(fixture, body), throwsFormatException);
    }
    final duplicate = snapshotBody(fixture);
    final rows = (duplicate['data']! as Json)['inventory']! as List<Json>;
    rows[1]['raw_material_id'] = 3;
    expect(() => decode(fixture, duplicate), throwsFormatException);
    final wrong = snapshotBody(fixture);
    (wrong['data']! as Json)['user_id'] = otherStaff.id;
    expect(() => decode(fixture, wrong), throwsFormatException);
  });

  test(
    'Create and Start converge to the same stock from each inclusion prefix',
    () async {
      final batch = await fixture.service.createProduction(
        fixture.request(grams: 375000),
      );
      final id = batch.clientBatchUuid;
      var journal = await fixture.store.recover();
      var projection = ProvisionalInventoryService.project(
        snapshot: decode(fixture, snapshotBody(fixture)),
        recovered: journal,
      );
      expect(projection.materials[3]?.projectedPhysical, 1000000);
      expect(projection.materials[3]?.projectedReserved, 400000);
      expect(projection.safeAvailable(3), 600000);

      await fixture.service.startProduction(id);
      journal = await fixture.store.recover();
      final operations = journal.operationsByBatch[id]!;
      for (final (count, physical, reserved) in [
        (0, 1000000, 100000),
        (1, 1000000, 400000),
        (2, 700000, 100000),
      ]) {
        projection = ProvisionalInventoryService.project(
          snapshot: decode(
            fixture,
            snapshotBody(
              fixture,
              physical: physical,
              reserved: reserved,
              applied: operations.take(count).toList(),
              covered: [id],
            ),
          ),
          recovered: journal,
        );
        expect(projection.materials[3]?.projectedPhysical, 700000);
        expect(projection.materials[3]?.projectedReserved, 100000);
        expect(projection.safeAvailable(3), 600000);
      }
      await fixture.service.finishProduction(id);
      await fixture.service.completeProduction(
        clientBatchUuid: id,
        actualOutputGrams: 341125,
      );
      journal = await fixture.store.recover();
      final partial = ProvisionalInventoryService.project(
        snapshot: decode(fixture, snapshotBody(fixture)),
        recovered: journal,
      );
      expect(partial.safeAvailable(3), 600000);
      expect(partial.provisionalFinishedByFeed, {22: 341125});
      final fullyIncluded = ProvisionalInventoryService.project(
        snapshot: decode(
          fixture,
          snapshotBody(
            fixture,
            physical: 700000,
            applied: journal.operationsByBatch[id]!,
          ),
        ),
        recovered: journal,
      );
      expect(fullyIncluded.provisionalFinishedByFeed, isEmpty);
      expect(fullyIncluded.safeAvailable(3), 600000);
    },
  );

  test('a local cancel releases only its own reservation and holds an unconfirmed central release', () async {
    final first = await fixture.service.createProduction(
      fixture.request(grams: 375000),
    );
    await fixture.service.createProduction(fixture.request(grams: 125000));
    await fixture.service.cancelProduction(
      clientBatchUuid: first.clientBatchUuid,
      reason: 'Cancelled in fixture',
    );
    final journal = await fixture.store.recover();
    final operations = journal.operationsByBatch[first.clientBatchUuid]!;
    final pureLocal = ProvisionalInventoryService.project(
      snapshot: decode(fixture, snapshotBody(fixture)),
      recovered: journal,
    );
    expect(pureLocal.safeAvailable(3), 800000);
    final serverCreate = ProvisionalInventoryService.project(
      snapshot: decode(
        fixture,
        snapshotBody(
          fixture,
          reserved: 400000,
          branReserved: 93750,
          applied: [operations.first],
        ),
      ),
      recovered: journal,
    );
    expect(serverCreate.materials[3]?.projectedAvailable, 800000);
    expect(serverCreate.materials[3]?.heldRelease, 300000);
    expect(serverCreate.safeAvailable(3), 500000);
  });

  test(
    'an ambiguous attempt or a mismatched receipt blocks affected allocations',
    () async {
      final created = await fixture.service.createProduction(
        fixture.request(grams: 375000),
      );
      final id = created.clientBatchUuid;
      await fixture.service.startProduction(id);
      final original = await fixture.store.operationsForBatch(id);
      final start = original.last;
      await fixture.store.updateOperationSyncState(
        start.withSyncState(
          MobileProductionDelivery(
            status: MobileProductionOperationStatus.synchronizing,
            attempts: 1,
            lastAttempt: DateTime.utc(2026, 12, 14),
          ),
        ),
      );
      final journal = await fixture.store.recover();
      final unresolved = ProvisionalInventoryService.project(
        snapshot: decode(
          fixture,
          snapshotBody(
            fixture,
            reserved: 400000,
            applied: [original.first],
            covered: [id],
          ),
        ),
        recovered: journal,
      );
      expect(
        unresolved.operationEvidence[start.operationUuid],
        InventoryInclusion.unknown,
      );
      expect(unresolved.safeAvailable(3), isNull);
      final resolved = ProvisionalInventoryService.project(
        snapshot: decode(
          fixture,
          snapshotBody(fixture, physical: 700000, applied: original),
        ),
        recovered: journal,
      );
      expect(
        resolved.operationEvidence[start.operationUuid],
        InventoryInclusion.included,
      );
      expect(resolved.safeAvailable(3), 600000);
      final body = snapshotBody(fixture, physical: 700000, applied: original);
      final data = (body['data'] as Json)['reconciliation'] as Json;
      final batch = (data['batches'] as List).single as Json;
      ((batch['operations'] as List).last as Json)['operation_uuid'] =
          '90000000-0000-4000-8000-000000000055';
      expect(
        ProvisionalInventoryService.project(
          snapshot: decode(fixture, body),
          recovered: journal,
        ).safeAvailable(3),
        isNull,
      );
    },
  );

  test('legacy stock movements use measured ingredients and persisted receipt witnesses', () async {
    final legacy = OfflineOperation(
      id: 'legacy-entry',
      kind: OfflineKind.batch,
      createdAt: DateTime.utc(2026, 12, 14),
      payload: {
        'feed_id': 22,
        'actual_output_kg': '101.250',
        'ingredients': [
          {'raw_material_id': 3, 'actual_quantity_kg': '123.125'},
        ],
      },
    );
    final journal = await fixture.store.recover();
    final body = snapshotBody(fixture);
    ProvisionalInventoryProjection project(
      OfflineOperation entry, {
      Iterable<String> receipts = const [],
    }) => ProvisionalInventoryService.project(
      snapshot: decode(fixture, body, legacy: receipts),
      recovered: journal,
      legacy: {entry.id: entry.toJson()},
    );
    expect(project(legacy).safeAvailable(3), 776875);
    expect(project(legacy).provisionalFinishedByFeed, {22: 101250});
    final attempted = legacy.change(OfflineStatus.synchronizing, attempts: 1);
    expect(project(attempted).safeAvailable(3), isNull);
    expect(project(attempted).safeAvailable(4), 1000000);
    final synced = legacy.change(
      OfflineStatus.synced,
      result: const SyncReceipt(42),
    );
    final witness = ProvisionalInventoryService.observedLegacyReceipts({
      synced.id: synced.toJson(),
    });
    expect(project(synced).safeAvailable(3), isNull);
    expect(project(synced, receipts: witness).safeAvailable(3), 900000);
    final old = OfflineOperation(
      id: 'old',
      kind: OfflineKind.batch,
      createdAt: legacy.createdAt,
      payload: {'feed_id': 22},
    );
    expect(project(old).globallyBlocked, isTrue);
  });

  test(
    'non-kilogram materials and invalid central reservation totals fail closed',
    () async {
      final empty = await fixture.store.recover();
      final unsupported = ProvisionalInventoryService.project(
        snapshot: decode(fixture, snapshotBody(fixture, unit: 'sack')),
        recovered: empty,
      );
      expect(unsupported.safeAvailable(3), isNull);
      expect(unsupported.safeAvailable(4), 1000000);
      final first = await fixture.service.createProduction(
        fixture.request(grams: 375000),
      );
      final journal = await fixture.store.recover();
      final mismatch = ProvisionalInventoryService.project(
        snapshot: decode(
          fixture,
          snapshotBody(
            fixture,
            applied: journal.operationsByBatch[first.clientBatchUuid]!,
          ),
        ),
        recovered: journal,
      );
      expect(mismatch.safeAvailable(3), isNull);
    },
  );
}

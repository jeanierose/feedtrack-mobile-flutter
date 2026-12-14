import 'dart:async';

import 'package:feedtrack_fluttermobile/app/theme.dart';
import 'package:feedtrack_fluttermobile/models/feed_formula.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_status.dart';
import 'package:feedtrack_fluttermobile/offline/offline_lock.dart';
import 'package:feedtrack_fluttermobile/offline/offline_operation.dart';
import 'package:feedtrack_fluttermobile/offline/production_inventory_snapshot_store.dart';
import 'package:feedtrack_fluttermobile/screens/production/widgets/lifecycle_ingredient_requirements.dart';
import 'package:feedtrack_fluttermobile/services/mobile_production_lifecycle_service.dart';
import 'package:feedtrack_fluttermobile/services/provisional_inventory_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'mobile_production_lifecycle_test.dart'
    show LifecycleFixture, InterruptibleStorage, otherStaff;
import 'provisional_inventory_test.dart' show decode, snapshotBody;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late InterruptibleStorage storage;
  late LifecycleFixture fixture;
  late ProductionInventorySnapshotStore snapshots;
  late ProvisionalInventoryService inventory;
  late MobileProductionLifecycleService service;
  late ProductionInventoryAccount account;

  setUp(() async {
    storage = InterruptibleStorage();
    fixture = LifecycleFixture(storage);
    await fixture.cacheRecipe();
    snapshots = ProductionInventorySnapshotStore(fixture.reads);
    inventory = ProvisionalInventoryService(
      journal: fixture.store,
      snapshots: snapshots,
    );
    service = MobileProductionLifecycleService(
      store: fixture.store,
      now: () => fixture.clock,
      provisionalInventory: inventory,
    );
    account = snapshots.accountFor(fixture.user)!;
  });

  Matcher error(String code) => throwsA(
    isA<MobileProductionException>().having(
      (value) => value.code,
      'code',
      code,
    ),
  );
  Future<void> saveStock({int physical = 500000}) => snapshots.replace(
    account,
    decode(fixture, snapshotBody(fixture, physical: physical, reserved: 0)),
  );

  test('two services cannot reserve the same saved stock and stable retry does not allocate again', () async {
    await saveStock();
    final first = fixture.request(grams: 375000);
    final second = fixture.request(grams: 375000);
    final another = MobileProductionLifecycleService(
      store: fixture.store,
      now: () => fixture.clock,
      provisionalInventory: inventory,
    );
    final began = Completer<void>();
    final release = Completer<void>();
    storage.beforeJournalWrite = () async {
      if (!began.isCompleted) {
        began.complete();
        await release.future;
      }
    };
    final creating = service.createProduction(first);
    await began.future;
    final rejected = expectLater(
      another.createProduction(second),
      error('provisional_inventory_insufficient'),
    );
    release.complete();
    final batch = await creating;
    await rejected;
    expect((await inventory.recover(account)).safeAvailable(3), 200000);
    expect(
      (await another.createProduction(first)).clientBatchUuid,
      batch.clientBatchUuid,
    );
    expect(await fixture.store.allOperations(), hasLength(1));
    await service.startProduction(batch.clientBatchUuid);
    final recovered = await ProvisionalInventoryService(
      journal: fixture.store,
      snapshots: ProductionInventorySnapshotStore(fixture.reads),
    ).recover(account);
    expect(recovered.materials[3]?.projectedPhysical, 200000);
    expect(recovered.materials[3]?.projectedReserved, 0);
    expect(recovered.safeAvailable(3), 200000);
    expect(recovered.snapshot?.rows.first.physical, 500000);
  });

  test('Create and Start fail closed when the saved inventory is unavailable or superseded', () async {
    final request = fixture.request(grams: 375000);
    await expectLater(
      service.createProduction(request),
      error('provisional_inventory_unverified'),
    );
    await saveStock();
    final batch = await service.createProduction(request);
    await saveStock(physical: 250000);
    await expectLater(
      service.startProduction(batch.clientBatchUuid),
      error('provisional_inventory_unverified'),
    );
    expect(
      (await fixture.store.allOperations()).single.action,
      MobileProductionAction.create,
    );
    fixture.select(otherStaff);
    await expectLater(inventory.recover(account), error('account_changed'));
  });

  test('allocation sees measured queue writes under the existing legacy account lock', () async {
    await saveStock();
    final ready = Completer<void>();
    final release = Completer<void>();
    final legacy = withOfflineLock(fixture.scope, () async {
      ready.complete();
      await release.future;
      final entry = OfflineOperation(
        id: 'fixture-legacy',
        kind: OfflineKind.batch,
        createdAt: fixture.clock,
        payload: {
          'ingredients': [
            {'raw_material_id': 3, 'actual_quantity_kg': '225.000'},
          ],
        },
      );
      await fixture.reads.store.saveOperation(
        fixture.scope,
        entry.id,
        entry.toJson(),
      );
    });
    await ready.future;
    final rejected = expectLater(
      service.createProduction(fixture.request(grams: 375000)),
      error('provisional_inventory_insufficient'),
    );
    release.complete();
    await legacy;
    await rejected;
    expect((await inventory.recover(account)).safeAvailable(3), 275000);
    expect(await fixture.store.allOperations(), isEmpty);
    expect(await fixture.reads.store.operations(fixture.scope), hasLength(1));
  });

  test('physical progress can be recorded after losing reference data without authorizing new allocation', () async {
    await saveStock();
    final batch = await service.createProduction(
      fixture.request(grams: 375000),
    );
    final id = batch.clientBatchUuid;
    await service.startProduction(id);
    await fixture.reads.store.clearSnapshots(fixture.scope);
    await service.finishProduction(id);
    await service.completeProduction(
      clientBatchUuid: id,
      actualOutputGrams: 340000,
    );
    final projection = await inventory.recover(account);
    expect(projection.snapshot, isNull);
    expect(projection.safeAvailable(3), isNull);
    expect(projection.provisionalFinishedByFeed, {22: 340000});
    expect(await fixture.store.allOperations(), hasLength(4));
  });

  for (final width in [320.0, 360.0, 390.0, 414.0, 430.0]) {
    testWidgets(
      'authoritative availability and the shortage fit at ${width.toInt()} px',
      (tester) async {
        await saveStock(physical: 200000);
        final projection = await inventory.recover(account);
        await tester.binding.setSurfaceSize(Size(width, 820));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: LifecycleIngredientRequirements(
                    formula: FeedFormula.fromJson(
                      LifecycleFixture.formulaData(),
                    ),
                    plannedGrams: 375000,
                    requirements: const {3: 300000, 4: 93750},
                    projection: projection,
                    useAuthoritativeInventory: true,
                  ),
                ),
              ),
            ),
          ),
        );
        expect(find.text('Safe allocatable stock'), findsNWidgets(2));
        expect(find.text('Shortage 100.000 kg'), findsOneWidget);
        final details = find.text('Stock details').first;
        await tester.ensureVisible(details);
        await tester.tap(details);
        await tester.pumpAndSettle();
        expect(find.text('Server available stock'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

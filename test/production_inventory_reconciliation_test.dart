import 'dart:async';

import 'package:dio/dio.dart';
import 'package:feedtrack_fluttermobile/api/api_client.dart';
import 'package:feedtrack_fluttermobile/api/api_exception.dart';
import 'package:feedtrack_fluttermobile/offline/production_inventory_snapshot_store.dart';
import 'package:feedtrack_fluttermobile/providers/provisional_inventory_provider.dart';
import 'package:feedtrack_fluttermobile/services/production_inventory_snapshot_service.dart';
import 'package:feedtrack_fluttermobile/services/provisional_inventory_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'mobile_production_lifecycle_test.dart'
    show LifecycleFixture, InterruptibleStorage, otherStaff;
import 'production_formulation_cache_test.dart'
    show FixtureProductionSession, productionStaff, token;
import 'provisional_inventory_test.dart' show snapshotBody;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late LifecycleFixture fixture;
  late ApiClient api;
  late ProductionInventorySnapshotStore store;
  late ProductionInventorySnapshotService service;
  late ProvisionalInventoryProvider provider;

  setUp(() async {
    fixture = LifecycleFixture(InterruptibleStorage());
    await fixture.cacheRecipe();
    api = ApiClient(storageService: FixtureProductionSession());
    store = ProductionInventorySnapshotStore(fixture.reads);
    service = ProductionInventorySnapshotService(api: api, store: store);
    provider = ProvisionalInventoryProvider(
      inventory: ProvisionalInventoryService(
        journal: fixture.store,
        snapshots: store,
      ),
      snapshots: service,
    );
    addTearDown(() {
      api.dio.close(force: true);
      provider.dispose();
    });
    await provider.select(productionStaff);
  });

  test('scope-pinned snapshot retrieval requests the exact coverage and persists the response', () async {
    final batch = await fixture.service.createProduction(
      fixture.request(grams: 375000),
    );
    final id = batch.clientBatchUuid;
    api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          expect(options.path, '/production-lifecycle/inventory-snapshot');
          expect(options.uri.queryParametersAll['batch_ids[]'], [id]);
          expect(options.headers['Authorization'], 'Bearer $token');
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: snapshotBody(fixture, covered: [id]),
            ),
          );
        },
      ),
    );
    await provider.download(productionStaff, token);
    expect(provider.error, isNull);
    expect(provider.projection?.safeAvailable(3), 600000);
    expect(
      (await store.read(store.accountFor(productionStaff)!))?.coveredBatches,
      {id},
    );
  });

  test('an incomplete coverage response cannot replace the known stock or authorize allocation', () async {
    var wrong = false;
    const batchId = '90000000-0000-4000-8000-000000000008';
    api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: snapshotBody(fixture, covered: wrong ? [] : [batchId]),
            ),
          );
        },
      ),
    );
    final account = store.accountFor(productionStaff)!;
    await service.download(account, token: token, batchIds: [batchId]);
    expect(await store.read(account), isNotNull);
    wrong = true;
    await expectLater(
      service.download(account, token: token, batchIds: [batchId]),
      throwsA(isA<ApiException>()),
    );
    expect(
      await ProductionInventorySnapshotStore(fixture.reads).read(account),
      isNull,
    );
  });

  test(
    'an old-account response cannot publish or save after account switching',
    () async {
      final response = snapshotBody(fixture);
      final began = Completer<void>();
      final release = Completer<void>();
      api.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) async {
            began.complete();
            await release.future;
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: response,
              ),
            );
          },
        ),
      );
      final download = provider.download(productionStaff, token);
      await began.future;
      fixture.select(otherStaff);
      await provider.select(otherStaff);
      release.complete();
      await download;
      expect(provider.projection?.snapshot, isNull);
      fixture.select(productionStaff);
      expect(await store.read(store.accountFor(productionStaff)!), isNull);
    },
  );
}

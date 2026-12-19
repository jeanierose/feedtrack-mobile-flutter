import 'package:flutter_test/flutter_test.dart';

import 'package:feedtrack_fluttermobile/api/api_exception.dart';
import 'package:feedtrack_fluttermobile/models/production_lifecycle_capabilities.dart';
import 'package:feedtrack_fluttermobile/services/production_batch_service.dart';
import 'package:feedtrack_fluttermobile/offline/offline_sync.dart';

import 'mobile_production_lifecycle_test.dart'
    show LifecycleFixture, InterruptibleStorage;

import 'production_formulation_cache_test.dart' show productionStaff;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('rollout capabilities match the build configuration', () {
    const enabled = bool.fromEnvironment(
      'FEEDTRACK_PRODUCTION_LIFECYCLE',
      defaultValue: false,
    );

    const capabilities = ProductionLifecycleCapabilities.rollout;

    expect(capabilities.localMutationEnabled, enabled);
    expect(capabilities.provisionalInventoryEnabled, enabled);
    expect(capabilities.synchronizationEnabled, enabled);
    expect(capabilities.operationalCreationEnabled, enabled);
    expect(capabilities.canBrowse, isTrue);
    expect(capabilities.canPrepareBatch, isTrue);
  });

  test('default capabilities remain protected', () {
    const capabilities = ProductionLifecycleCapabilities();

    expect(capabilities.localMutationEnabled, isFalse);
    expect(capabilities.operationalCreationEnabled, isFalse);
  });

  test('disabled legacy creation does not write or send a batch', () async {
    final fixture = LifecycleFixture(InterruptibleStorage());

    var sent = 0;
    var probes = 0;

    final sync = OfflineSync(
      reads: fixture.reads,
      reachable: () async {
        probes++;
        return true;
      },
      authorize: (_) async => 'test-token',
      send: (_) async {
        sent++;
        return const SyncReceipt(1);
      },
      allowNewLegacyProduction: false,
    );

    addTearDown(sync.dispose);

    fixture.reads.select(null);
    await sync.select(productionStaff);

    final payload = <String, Object?>{
      'feed_id': 1,
      'formula_id': 1,
      'submission_token': 'rollout-protection-test',
    };

    await expectLater(
      sync.submitProduction(payload),
      throwsA(
        isA<ApiException>().having(
          (error) => error.code,
          'code',
          'legacy_production_disabled',
        ),
      ),
    );

    await expectLater(
      sync.submit(OfflineKind.batch, payload),
      throwsA(
        isA<ApiException>().having(
          (error) => error.code,
          'code',
          'legacy_production_disabled',
        ),
      ),
    );

    expect(sent, 0);
    expect(probes, 0);
    expect(await fixture.reads.store.operations(fixture.reads.scope!), isEmpty);
  });

  test('enabled rollout blocks direct legacy service submission', () async {
    if (!ProductionLifecycleCapabilities.controlledRollout) {
      return;
    }

    final service = ProductionBatchService();

    await expectLater(
      service.createBatchPayload({'feed_id': 1, 'formula_id': 1}),
      throwsA(
        isA<ApiException>().having(
          (error) => error.code,
          'code',
          'legacy_production_disabled',
        ),
      ),
    );
  });

  test('existing legacy queue can synchronize during rollout', () async {
    final fixture = LifecycleFixture(InterruptibleStorage());

    var sent = 0;

    final sync = OfflineSync(
      reads: fixture.reads,
      reachable: () async => true,
      authorize: (_) async => 'test-token',
      send: (_) async {
        sent++;
        return const SyncReceipt(25);
      },
      allowNewLegacyProduction: false,
    );

    addTearDown(sync.dispose);

    fixture.reads.select(null);
    await sync.select(productionStaff);

    final scope = fixture.reads.scope!;

    final existing = OfflineOperation(
      id: 'existing-legacy-batch',
      kind: OfflineKind.batch,
      payload: const {
        'feed_id': 1,
        'formula_id': 1,
        'submission_token': 'existing-legacy-submission',
      },
      createdAt: DateTime.now(),
    );

    await fixture.reads.store.saveOperation(
      scope,
      existing.id,
      existing.toJson(),
    );

    await sync.check();

    final saved = await fixture.reads.store.operation(scope, existing.id);

    expect(saved, isNotNull);
    expect(saved!['status'], OfflineStatus.synced.name);
    expect(saved['server_id'], 25);
    expect(sent, 1);

    await sync.check();

    expect(sent, 1);
  });
}

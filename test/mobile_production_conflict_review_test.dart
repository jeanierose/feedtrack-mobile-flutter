import 'package:feedtrack_fluttermobile/models/mobile_production_conflict_review.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_operation.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_status.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_sync_response.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_timestamp.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:feedtrack_fluttermobile/models/production_inventory_snapshot.dart';
import 'package:feedtrack_fluttermobile/models/provisional_inventory.dart';
import 'package:feedtrack_fluttermobile/models/production_quantities.dart';
import 'package:feedtrack_fluttermobile/services/provisional_inventory_service.dart';

import 'mobile_production_api_service_test.dart' show receiptBody, receiptTime;

import 'mobile_production_lifecycle_test.dart'
    show LifecycleFixture, InterruptibleStorage;

const resolutionUuid = 'c23ce374-e7fb-4ca7-94ec-a27a97e95f52';

ProductionJson originalConflict(MobileProductionOperation operation) => {
  'success': false,
  'code': 'insufficient_raw_material_stock',
  'message': 'Insufficient raw material stock.',
  'data': <String, Object?>{
    'client_batch_uuid': operation.clientBatchUuid,
    'operation_uuid': operation.operationUuid,
    'sequence_number': operation.sequenceNumber,
    'action': operation.action.apiValue,
    'sync_status': 'conflict',
    'next_sequence': operation.sequenceNumber,
  },
};

ProductionJson reviewBody(
  MobileProductionOperation operation, {
  int revision = 0,
  String state = 'open',
  String outcome = 'no_business_effect_applied',
}) {
  final resolved = state == 'resolved';

  return {
    'success': true,
    'data': <String, Object?>{
      'version': 1,
      'client_batch_uuid': operation.clientBatchUuid,
      'operation_uuid': operation.operationUuid,
      'sequence_number': operation.sequenceNumber,
      'action': operation.action.apiValue,
      'original_outcome': 'conflict',
      'conflict_code': 'insufficient_raw_material_stock',
      'revision': revision,
      'review_state': state,
      'effective_outcome': outcome,
      'resolution_uuid': revision == 0 ? null : resolutionUuid,
      'reviewed_at': revision == 0 ? null : receiptTime,
      'original_response_status': 409,
      'original_response': originalConflict(operation),
      'effective_status': resolved ? 'applied' : 'conflict',
      'effective_receipt': resolved
          ? <String, Object?>{
              'revision': revision,
              'resolution_uuid': resolutionUuid,
              'response_status': 201,
              'response': receiptBody(operation, operation),
              'applied_at': receiptTime,
            }
          : null,
    },
  };
}

ProductionInventorySnapshot effectiveInventorySnapshot(
  MobileProductionOperation operation, {
  required bool included,
  int centralId = 17,
  bool stale = false,
  String? snapshotResolutionUuid,
}) {
  final requirements = operation.localEvidence!.requirements;

  final scope = operation.accountScope;

  final userId = int.parse(scope.split('/').last);

  final time = stale
      ? DateTime.parse(receiptTime).toUtc().subtract(const Duration(seconds: 1))
      : DateTime.parse(receiptTime).toUtc().add(const Duration(seconds: 1));

  final timeText = formatProductionDeviceTimestamp(time);

  final rows = <Map<String, Object?>>[];

  var inventoryId = 1;

  for (final entry in requirements.entries) {
    final physical = entry.value * 5;
    final reserved = included ? entry.value : 0;

    rows.add({
      'inventory_id': inventoryId++,
      'item_type': 'raw_material',
      'raw_material_id': entry.key,
      'feed_id': null,
      'unit': 'kg',
      'physical_stock': formatProductionKg(physical),
      'reserved_stock': formatProductionKg(reserved),
      'available_stock': formatProductionKg(physical - reserved),
    });
  }

  return ProductionInventorySnapshot.fromServer(
    {
      'success': true,
      'data': {
        'version': 1,
        'snapshot_id': 'd735a293-0fb0-4c97-86df-a50c3d12f035',
        'server_time': timeText,
        'user_id': userId,
        'inventory': rows,
        'reconciliation': {
          'complete': true,
          'covered_batches': [operation.clientBatchUuid],
          'batches': [
            {
              'client_batch_uuid': operation.clientBatchUuid,
              'production_id': included ? centralId : null,
              'last_applied_sequence': included ? 1 : 0,
              'operations': [
                {
                  'operation_uuid': operation.operationUuid,
                  'sequence_number': 1,
                  'action': 'create',
                  'status': included ? 'applied' : 'conflict',
                  'original_status': 'conflict',
                  'resolution_uuid': included
                      ? (snapshotResolutionUuid ?? resolutionUuid)
                      : null,
                },
              ],
            },
          ],
        },
      },
    },
    scope: scope,
    userId: userId,
    downloadedAt: time,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LifecycleFixture fixture;
  late MobileProductionOperation operation;

  setUp(() async {
    fixture = LifecycleFixture(InterruptibleStorage());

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
  });

  test('parses an open management review', () {
    final review = MobileProductionConflictReview.parse(
      reviewBody(operation),
      operation,
    );

    expect(review.revision, 0);
    expect(review.state, MobileProductionReviewState.open);
    expect(review.effectiveReceipt, isNull);
    expect(review.requiresManagementReview, isTrue);
  });

  test('parses a rejected management decision', () {
    final review = MobileProductionConflictReview.parse(
      reviewBody(
        operation,
        revision: 2,
        state: 'rejected',
        outcome: 'rejected_without_application',
      ),
      operation,
    );

    expect(review.isRejected, isTrue);
    expect(review.effectiveReceipt, isNull);

    expect(
      operation.syncStatus,
      MobileProductionOperationStatus.requiresReview,
    );
  });

  test('validates effective receipt without changing original delivery', () {
    final review = MobileProductionConflictReview.parse(
      reviewBody(
        operation,
        revision: 2,
        state: 'resolved',
        outcome: 'effectively_applied',
      ),
      operation,
    );

    expect(review.isResolved, isTrue);
    expect(review.hasEffectiveReceipt, isTrue);
    expect(review.effectiveReceipt?.productionId, 17);

    expect(
      operation.syncStatus,
      MobileProductionOperationStatus.requiresReview,
    );

    expect(operation.delivery.serverResponse?['success'], isFalse);
  });

  test('rejects a mismatched operation UUID', () {
    final body = reviewBody(operation);

    productionObject(body['data'])['operation_uuid'] =
        operation.clientBatchUuid;

    expect(
      () => MobileProductionConflictReview.parse(body, operation),
      throwsFormatException,
    );
  });

  test('rejects changed original conflict evidence', () {
    final body = reviewBody(operation);

    final original = productionObject(
      productionObject(body['data'])['original_response'],
    );

    original['message'] = 'Changed original message';

    expect(
      () => MobileProductionConflictReview.parse(body, operation),
      throwsFormatException,
    );
  });

  test('rejects resolved state without effective receipt', () {
    final body = reviewBody(
      operation,
      revision: 2,
      state: 'resolved',
      outcome: 'effectively_applied',
    );

    productionObject(body['data'])['effective_receipt'] = null;

    expect(
      () => MobileProductionConflictReview.parse(body, operation),
      throwsFormatException,
    );
  });

  test('rejects mismatched effective receipt revision', () {
    final body = reviewBody(
      operation,
      revision: 2,
      state: 'resolved',
      outcome: 'effectively_applied',
    );

    productionObject(
      productionObject(body['data'])['effective_receipt'],
    )['revision'] = 1;

    expect(
      () => MobileProductionConflictReview.parse(body, operation),
      throwsFormatException,
    );
  });

  test('persists review separately and preserves original journal', () async {
    final review = MobileProductionConflictReview.parse(
      reviewBody(
        operation,
        revision: 1,
        state: 'under_review',
        outcome: 'further_reconciliation_required',
      ),
      operation,
    );

    await fixture.store.saveConflictReview(
      operation,
      review,
      accountGeneration: fixture.store.reads.generation,
    );

    final stored = await fixture.store.conflictReview(operation.operationUuid);

    expect(stored?.revision, 1);

    final unchanged = await fixture.store.operation(operation.operationUuid);

    expect(unchanged?.toJson(), operation.toJson());
  });

  test('stale review cannot overwrite newer evidence', () async {
    final newer = MobileProductionConflictReview.parse(
      reviewBody(
        operation,
        revision: 2,
        state: 'awaiting_information',
        outcome: 'further_reconciliation_required',
      ),
      operation,
    );

    final older = MobileProductionConflictReview.parse(
      reviewBody(operation),
      operation,
    );

    final generation = fixture.store.reads.generation;

    await fixture.store.saveConflictReview(
      operation,
      newer,
      accountGeneration: generation,
    );

    final result = await fixture.store.saveConflictReview(
      operation,
      older,
      accountGeneration: generation,
    );

    expect(result.revision, 2);

    expect(result.state, MobileProductionReviewState.awaitingInformation);
  });

  test('conflicting evidence for the same revision is rejected', () async {
    final first = MobileProductionConflictReview.parse(
      reviewBody(
        operation,
        revision: 1,
        state: 'under_review',
        outcome: 'further_reconciliation_required',
      ),
      operation,
    );

    final changed = MobileProductionConflictReview.parse(
      reviewBody(
        operation,
        revision: 1,
        state: 'awaiting_information',
        outcome: 'further_reconciliation_required',
      ),
      operation,
    );

    final generation = fixture.store.reads.generation;

    await fixture.store.saveConflictReview(
      operation,
      first,
      accountGeneration: generation,
    );

    await expectLater(
      fixture.store.saveConflictReview(
        operation,
        changed,
        accountGeneration: generation,
      ),
      throwsA(isA<MobileProductionException>()),
    );

    final stored = await fixture.store.conflictReview(operation.operationUuid);

    expect(stored?.state, MobileProductionReviewState.underReview);
  });

  test('effective receipt reconstructs the applied journal without replacing original evidence', () async {
    final review = MobileProductionConflictReview.parse(
      reviewBody(
        operation,
        revision: 2,
        state: 'resolved',
        outcome: 'effectively_applied',
      ),
      operation,
    );

    final originalJson = operation.toJson();

    await fixture.store.saveConflictReview(
      operation,
      review,
      accountGeneration: fixture.store.reads.generation,
    );

    final recovered = await fixture.store.recover();

    expect(recovered.issues, isEmpty);

    final batch = recovered.batches.single;

    expect(batch.serverProductionId, 17);
    expect(batch.lastServerAppliedSequence, 1);

    expect(batch.serverStatus, MobileProductionStatus.pending);

    expect(batch.syncStatus, MobileProductionSyncStatus.applied);

    final saved =
        recovered.operationsByBatch[operation.clientBatchUuid]!.single;

    expect(saved.hasEffectiveApplication, isTrue);

    expect(
      saved.deliveryStatus,
      MobileProductionOperationStatus.requiresReview,
    );

    expect(saved.syncStatus, MobileProductionOperationStatus.applied);

    expect(saved.delivery.serverResponse?['success'], isFalse);

    expect(saved.effectiveServerResponse?['success'], isTrue);

    expect(saved.toJson(), originalJson);
  });

  test(
    'effective application remains recognized after journal reconstruction',
    () async {
      final review = MobileProductionConflictReview.parse(
        reviewBody(
          operation,
          revision: 2,
          state: 'resolved',
          outcome: 'effectively_applied',
        ),
        operation,
      );

      await fixture.store.saveConflictReview(
        operation,
        review,
        accountGeneration: fixture.store.reads.generation,
      );

      final first = await fixture.store.recover();
      final second = await fixture.store.recover();

      expect(first.batches.single.toJson(), second.batches.single.toJson());

      final saved = await fixture.store.operation(operation.operationUuid);

      expect(saved?.hasEffectiveApplication, isTrue);

      final persisted = await fixture.store.conflictReview(
        operation.operationUuid,
      );

      expect(persisted?.revision, 2);
      expect(persisted?.effectiveReceipt?.productionId, 17);
    },
  );

  test(
    'repeated resolved receipt does not duplicate journal operations',
    () async {
      final review = MobileProductionConflictReview.parse(
        reviewBody(
          operation,
          revision: 2,
          state: 'resolved',
          outcome: 'effectively_applied',
        ),
        operation,
      );

      final generation = fixture.store.reads.generation;

      await fixture.store.saveConflictReview(
        operation,
        review,
        accountGeneration: generation,
      );

      await fixture.store.saveConflictReview(
        operation,
        review,
        accountGeneration: generation,
      );

      final operations = await fixture.store.allOperations();

      expect(operations.length, 1);
      expect(operations.single.hasEffectiveApplication, isTrue);

      final batch = await fixture.store.batch(operation.clientBatchUuid);

      expect(batch?.lastServerAppliedSequence, 1);
      expect(batch?.serverProductionId, 17);
    },
  );

  test(
    'rejected creation remains blocked without effective application',
    () async {
      final review = MobileProductionConflictReview.parse(
        reviewBody(
          operation,
          revision: 2,
          state: 'rejected',
          outcome: 'rejected_without_application',
        ),
        operation,
      );

      await fixture.store.saveConflictReview(
        operation,
        review,
        accountGeneration: fixture.store.reads.generation,
      );

      final batch = await fixture.store.batch(operation.clientBatchUuid);

      expect(batch?.lastServerAppliedSequence, 0);
      expect(batch?.serverProductionId, isNull);
      expect(batch?.requiresReview, isTrue);

      await expectLater(
        fixture.service.startProduction(operation.clientBatchUuid),
        throwsA(isA<MobileProductionException>()),
      );
    },
  );

  test(
    'resolved creation cannot record dependent actions before rollout',
    () async {
      final review = MobileProductionConflictReview.parse(
        reviewBody(
          operation,
          revision: 2,
          state: 'resolved',
          outcome: 'effectively_applied',
        ),
        operation,
      );

      await fixture.store.saveConflictReview(
        operation,
        review,
        accountGeneration: fixture.store.reads.generation,
      );

      await expectLater(
        fixture.service.startProduction(operation.clientBatchUuid),
        throwsA(isA<MobileProductionException>()),
      );

      final operations = await fixture.store.allOperations();

      expect(operations.length, 1);

      expect(operations.single.hasEffectiveApplication, isTrue);
    },
  );

  test('effective receipt cannot be replaced by a later rejection', () async {
    final resolved = MobileProductionConflictReview.parse(
      reviewBody(
        operation,
        revision: 2,
        state: 'resolved',
        outcome: 'effectively_applied',
      ),
      operation,
    );

    final rejected = MobileProductionConflictReview.parse(
      reviewBody(
        operation,
        revision: 3,
        state: 'rejected',
        outcome: 'rejected_without_application',
      ),
      operation,
    );

    final generation = fixture.store.reads.generation;

    await fixture.store.saveConflictReview(
      operation,
      resolved,
      accountGeneration: generation,
    );

    await expectLater(
      fixture.store.saveConflictReview(
        operation,
        rejected,
        accountGeneration: generation,
      ),
      throwsA(isA<MobileProductionException>()),
    );

    final saved = await fixture.store.conflictReview(operation.operationUuid);

    expect(saved?.isResolved, isTrue);
    expect(saved?.revision, 2);
  });

  test(
    'verified effective inventory receipt does not duplicate reservations',
    () async {
      final review = MobileProductionConflictReview.parse(
        reviewBody(
          operation,
          revision: 2,
          state: 'resolved',
          outcome: 'effectively_applied',
        ),
        operation,
      );

      await fixture.store.saveConflictReview(
        operation,
        review,
        accountGeneration: fixture.store.reads.generation,
      );

      final recovered = await fixture.store.recover();

      final snapshot = effectiveInventorySnapshot(operation, included: true);

      final projection = ProvisionalInventoryService.project(
        snapshot: snapshot,
        recovered: recovered,
      );

      expect(
        projection.operationEvidence[operation.operationUuid],
        InventoryInclusion.included,
      );

      expect(
        projection.unresolvedBatches,
        isNot(contains(operation.clientBatchUuid)),
      );

      for (final entry in operation.localEvidence!.requirements.entries) {
        final material = projection.materials[entry.key]!;

        expect(material.reservationDelta, 0);
        expect(material.physicalDelta, 0);

        expect(material.projectedReserved, entry.value);

        expect(material.projectedPhysical, entry.value * 5);
      }
    },
  );

  test(
    'snapshot without effective application cannot authorize inventory',
    () async {
      final review = MobileProductionConflictReview.parse(
        reviewBody(
          operation,
          revision: 2,
          state: 'resolved',
          outcome: 'effectively_applied',
        ),
        operation,
      );

      await fixture.store.saveConflictReview(
        operation,
        review,
        accountGeneration: fixture.store.reads.generation,
      );

      final projection = ProvisionalInventoryService.project(
        snapshot: effectiveInventorySnapshot(operation, included: false),
        recovered: await fixture.store.recover(),
      );

      expect(
        projection.operationEvidence[operation.operationUuid],
        InventoryInclusion.unknown,
      );

      expect(projection.unresolvedBatches, contains(operation.clientBatchUuid));

      for (final id in operation.localEvidence!.requirements.keys) {
        expect(projection.safeAvailable(id), isNull);
      }
    },
  );

  test('effective application with mismatched production identity remains unresolved', () async {
    final review = MobileProductionConflictReview.parse(
      reviewBody(
        operation,
        revision: 2,
        state: 'resolved',
        outcome: 'effectively_applied',
      ),
      operation,
    );

    await fixture.store.saveConflictReview(
      operation,
      review,
      accountGeneration: fixture.store.reads.generation,
    );

    final projection = ProvisionalInventoryService.project(
      snapshot: effectiveInventorySnapshot(
        operation,
        included: true,
        centralId: 999,
      ),
      recovered: await fixture.store.recover(),
    );

    expect(
      projection.operationEvidence[operation.operationUuid],
      InventoryInclusion.unknown,
    );

    for (final id in operation.localEvidence!.requirements.keys) {
      expect(projection.safeAvailable(id), isNull);
    }
  });

  test('snapshot predating effective application remains unresolved', () async {
    final review = MobileProductionConflictReview.parse(
      reviewBody(
        operation,
        revision: 2,
        state: 'resolved',
        outcome: 'effectively_applied',
      ),
      operation,
    );

    await fixture.store.saveConflictReview(
      operation,
      review,
      accountGeneration: fixture.store.reads.generation,
    );

    final projection = ProvisionalInventoryService.project(
      snapshot: effectiveInventorySnapshot(
        operation,
        included: true,
        stale: true,
      ),
      recovered: await fixture.store.recover(),
    );

    expect(
      projection.operationEvidence[operation.operationUuid],
      InventoryInclusion.unknown,
    );

    for (final id in operation.localEvidence!.requirements.keys) {
      expect(projection.safeAvailable(id), isNull);
    }
  });

  test(
    'inventory remains unresolved when management resolution UUID differs',
    () async {
      final review = MobileProductionConflictReview.parse(
        reviewBody(
          operation,
          revision: 2,
          state: 'resolved',
          outcome: 'effectively_applied',
        ),
        operation,
      );

      await fixture.store.saveConflictReview(
        operation,
        review,
        accountGeneration: fixture.store.reads.generation,
      );

      final snapshot = effectiveInventorySnapshot(
        operation,
        included: true,
        snapshotResolutionUuid: 'aa000000-0000-4000-8000-000000000001',
      );

      final projection = ProvisionalInventoryService.project(
        snapshot: snapshot,
        recovered: await fixture.store.recover(),
      );

      expect(
        projection.operationEvidence[operation.operationUuid],
        InventoryInclusion.unknown,
      );

      expect(projection.unresolvedBatches, contains(operation.clientBatchUuid));

      for (final id in operation.localEvidence!.requirements.keys) {
        expect(projection.safeAvailable(id), isNull);
      }
    },
  );
}

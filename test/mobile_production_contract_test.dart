import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:feedtrack_fluttermobile/models/mobile_production_conflict_review.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_history_record.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_operation.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_requests.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_status.dart';
import 'package:feedtrack_fluttermobile/models/production_inventory_snapshot.dart';
import 'package:feedtrack_fluttermobile/models/production_quantities.dart';

Map<String, Object?> object(Object? value) => value as Map<String, Object?>;

int grams(Object? value) => parseProductionKg(value as String)!;

Map<String, Object?> copyJson(Map<String, Object?> value) =>
    object(jsonDecode(jsonEncode(value)));

void main() {
  late Map<String, Object?> contract;
  late MobileProductionOperation operation;
  late Map<String, Object?> beforeReview;
  late Map<String, Object?> afterReview;
  late Map<String, Object?> effectiveReceipt;

  const scope = 'fixture/production_staff/1';

  setUpAll(() {
    contract = object(
      jsonDecode(
        File('test/fixtures/mobile_production_contract.json')
            .readAsStringSync(),
      ),
    );

    expect(contract['contract_version'], 1);

    final creation = object(contract['creation_request']);

    final originalConflict = object(contract['original_conflict']);

    beforeReview = object(contract['review_before']);

    afterReview = object(contract['review_after']);

    effectiveReceipt = object(object(afterReview['data'])['effective_receipt']);

    final production = object(
      object(object(effectiveReceipt['response'])['data'])['production'],
    );

    final formulation = object(production['formulation_snapshot']);

    final ingredients = formulation['ingredients'] as List;

    final localEvidence = MobileProductionFormulationSnapshot(
      feedId: formulation['feed_id'] as int,
      feedName: formulation['feed_name'] as String,
      formulaId: formulation['formula_id'] as int,
      formulaName: formulation['formula_name'] as String,
      formulaRevision: formulation['formula_revision'] as String,
      formulaVersionNumber: formulation['formula_version'] as int,
      referenceGrams: grams(formulation['base_quantity']),
      baseUnit: formulation['base_unit'] as String,
      ingredients: [
        for (var index = 0; index < ingredients.length; index++)
          MobileProductionIngredientSnapshot(
            formulaItemId: index + 1,
            materialId: object(ingredients[index])['raw_material_id'] as int,
            materialName: object(ingredients[index])['material_name'] as String,
            referenceGrams: grams(
              object(ingredients[index])['formula_quantity'],
            ),
            requiredGrams: grams(
              object(ingredients[index])['required_quantity'],
            ),

            // Synthetic local evidence for the
            // original offline production request.
            stockGrams: 1000000,
            reservedGrams: 0,
            availableGrams: 1000000,
          ),
      ],
    );

    operation = MobileProductionOperation(
      operationUuid: creation['operation_uuid'] as String,
      clientBatchUuid: creation['client_batch_uuid'] as String,
      accountScope: scope,
      sequenceNumber: creation['sequence_number'] as int,
      action: MobileProductionAction.parse(creation['action']),
      deviceTimestamp: creation['device_recorded_at'] as String,
      immutablePayload: object(creation['payload']),
      localEvidence: localEvidence,
      delivery: MobileProductionDelivery(
        status: MobileProductionOperationStatus.requiresReview,
        attempts: 1,
        serverResponse: originalConflict,
        conflictCode: originalConflict['code'] as String,
        errorMessage: originalConflict['message'] as String,
      ),
    );
  });

  test('Laravel creation request matches Flutter operation payload', () {
    expect(operation.toApiPayload(), contract['creation_request']);

    expect(operation.localEvidence!.formulatedInputGrams, 500000);

    expect(operation.localEvidence!.requirements, {1: 300000, 2: 200000});
  });

  test('Flutter accepts actual Laravel review before resolution', () {
    final review = MobileProductionConflictReview.parse(
      beforeReview,
      operation,
    );

    expect(review.revision, 1);

    expect(review.state, MobileProductionReviewState.underReview);

    expect(review.hasEffectiveReceipt, isFalse);
    expect(review.effectiveReceipt, isNull);
  });

  test('Flutter accepts actual Laravel effective receipt', () {
    final review = MobileProductionConflictReview.parse(afterReview, operation);

    expect(review.revision, 2);
    expect(review.isResolved, isTrue);
    expect(review.hasEffectiveReceipt, isTrue);

    final receipt = review.effectiveReceipt!;

    expect(receipt.productionId, 1);
    expect(receipt.resolutionUuid, effectiveReceipt['resolution_uuid']);

    expect(receipt.response.production.status, MobileProductionStatus.pending);

    expect(receipt.response.production.planned, 500000);
  });

  test('Laravel effective receipt preserves original Flutter journal', () {
    final original = operation.toJson();

    final review = MobileProductionConflictReview.parse(afterReview, operation);

    final reconciled = operation.withEffectiveReview(review);

    expect(reconciled.hasEffectiveApplication, isTrue);

    expect(
      reconciled.deliveryStatus,
      MobileProductionOperationStatus.requiresReview,
    );

    expect(reconciled.syncStatus, MobileProductionOperationStatus.applied);

    expect(reconciled.delivery.serverResponse, contract['original_conflict']);

    expect(reconciled.effectiveServerResponse, effectiveReceipt['response']);

    expect(reconciled.toJson(), original);
    expect(reconciled.sameRequest(operation), isTrue);
  });

  test('Laravel production history is accepted by Flutter parser', () {
    final history = MobileProductionHistoryPage.parse(
      contract['history_after'],
      1,
    );

    expect(history.nextPage, isNull);
  });

  test('Laravel history preserves separate effective receipt evidence', () {
    final history = object(contract['history_after']);

    final record = object((history['data'] as List).single);

    final historyOperation = object((record['operations'] as List).single);

    expect(record['last_applied_sequence'], 1);

    expect(record['requires_effective_reconciliation'], isTrue);

    expect(historyOperation['status'], 'applied');

    expect(historyOperation['original_status'], 'conflict');

    expect(historyOperation['original_applied_at'], isNull);

    expect(historyOperation['effective_receipt'], effectiveReceipt);
  });

  test('Flutter accepts Laravel inventory snapshot before resolution', () {
    final snapshot = ProductionInventorySnapshot.fromServer(
      contract['snapshot_before'],
      scope: scope,
      userId: 1,
      downloadedAt: DateTime.now().toUtc(),
    );

    final batch = snapshot.batches[operation.clientBatchUuid]!;

    expect(snapshot.complete, isTrue);
    expect(batch.lastAppliedSequence, 0);
    expect(batch.productionId, isNull);

    expect(batch.receipts[1]!.status, 'conflict');

    expect(batch.receipts[1]!.uuid, operation.operationUuid);
  });

  test('Flutter accepts Laravel inventory snapshot after resolution', () {
    final snapshot = ProductionInventorySnapshot.fromServer(
      contract['snapshot_after'],
      scope: scope,
      userId: 1,
      downloadedAt: DateTime.now().toUtc(),
    );

    final batch = snapshot.batches[operation.clientBatchUuid]!;

    expect(snapshot.complete, isTrue);
    expect(batch.lastAppliedSequence, 1);
    expect(batch.productionId, 1);
    expect(batch.receipts[1]!.status, 'applied');

    expect(batch.receipts[1]!.uuid, operation.operationUuid);

    final materials = {
      for (final row in snapshot.rows)
        if (row.rawMaterialId != null) row.rawMaterialId!: row,
    };

    expect(materials[1]!.physical, 1000000);
    expect(materials[1]!.reserved, 300000);

    expect(materials[2]!.physical, 1000000);
    expect(materials[2]!.reserved, 200000);

    final review = MobileProductionConflictReview.parse(afterReview, operation);

    expect(
      snapshot.serverTime.isBefore(review.effectiveReceipt!.appliedAt),
      isFalse,
    );
  });

  test('Flutter rejects Laravel snapshot for a different account', () {
    expect(
      () => ProductionInventorySnapshot.fromServer(
        contract['snapshot_after'],
        scope: 'fixture/production_staff/2',
        userId: 2,
        downloadedAt: DateTime.now().toUtc(),
      ),
      throwsFormatException,
    );
  });

  test('Flutter rejects changed original conflict evidence', () {
    final modified = copyJson(afterReview);

    final original = object(object(modified['data'])['original_response']);

    original['message'] = 'Modified original conflict receipt.';

    expect(
      () => MobileProductionConflictReview.parse(modified, operation),
      throwsFormatException,
    );
  });

  test('Flutter rejects mismatched effective resolution identity', () {
    final modified = copyJson(afterReview);

    final receipt = object(object(modified['data'])['effective_receipt']);

    receipt['resolution_uuid'] = 'aa000000-0000-4000-8000-000000000001';

    expect(
      () => MobileProductionConflictReview.parse(modified, operation),
      throwsFormatException,
    );
  });

  test('Flutter rejects effective application without a receipt', () {
    final modified = copyJson(afterReview);

    object(modified['data'])['effective_receipt'] = null;

    expect(
      () => MobileProductionConflictReview.parse(modified, operation),
      throwsFormatException,
    );
  });

  test(
    'Flutter rejects effective receipt with modified production quantity',
    () {
      final modified = copyJson(afterReview);

      final receipt = object(object(modified['data'])['effective_receipt']);

      final response = object(receipt['response']);

      final production = object(object(response['data'])['production']);

      production['target_quantity'] = '600.00';

      expect(
        () => MobileProductionConflictReview.parse(modified, operation),
        throwsFormatException,
      );
    },
  );

  test('inventory snapshot preserves effective resolution identity', () {
    final snapshot = ProductionInventorySnapshot.fromServer(
      contract['snapshot_after'],
      scope: scope,
      userId: 1,
      downloadedAt: DateTime.now().toUtc(),
    );

    final receipt = snapshot.batches[operation.clientBatchUuid]!.receipts[1]!;

    expect(receipt.originalStatus, 'conflict');
    expect(receipt.status, 'applied');
    expect(receipt.hasEffectiveApplication, isTrue);

    expect(receipt.resolutionUuid, effectiveReceipt['resolution_uuid']);
  });

  test('effective inventory evidence survives storage round trip', () {
    final snapshot = ProductionInventorySnapshot.fromServer(
      contract['snapshot_after'],
      scope: scope,
      userId: 1,
      downloadedAt: DateTime.now().toUtc(),
    );

    final restored = ProductionInventorySnapshot.fromStorage(
      snapshot.toStorage(),
      scope: scope,
      userId: 1,
    );

    final receipt = restored.batches[operation.clientBatchUuid]!.receipts[1]!;

    expect(receipt.originalStatus, 'conflict');
    expect(receipt.hasEffectiveApplication, isTrue);

    expect(receipt.resolutionUuid, effectiveReceipt['resolution_uuid']);

    expect(restored.toStorage(), snapshot.toStorage());
  });

  test('inventory rejects effective status without resolution UUID', () {
    final modified = copyJson(object(contract['snapshot_after']));

    final reconciliation = object(object(modified['data'])['reconciliation']);

    final batch = object((reconciliation['batches'] as List).single);

    final receipt = object((batch['operations'] as List).single);

    receipt['resolution_uuid'] = null;

    expect(
      () => ProductionInventorySnapshot.fromServer(
        modified,
        scope: scope,
        userId: 1,
        downloadedAt: DateTime.now().toUtc(),
      ),
      throwsFormatException,
    );
  });

  test('history parser preserves original conflict and effective receipt', () {
    final page = MobileProductionHistoryPage.parse(
      contract['history_after'],
      1,
    );

    final record = page.items.single;
    final remote = record.operations.single;

    expect(record.requiresEffectiveReconciliation, isTrue);

    expect(remote.originalStatus, 'conflict');
    expect(remote.status, 'applied');

    expect(remote.originalConflictCode, 'insufficient_raw_material_stock');

    expect(remote.hasEffectiveApplication, isTrue);

    expect(remote.resolutionUuid, effectiveReceipt['resolution_uuid']);

    expect(remote.effectiveReceipt, effectiveReceipt);
  });

  test('history rejects effective operation without separate receipt', () {
    final modified = copyJson(object(contract['history_after']));

    final record = object((modified['data'] as List).single);

    final remote = object((record['operations'] as List).single);

    remote['effective_receipt'] = null;

    expect(
      () => MobileProductionHistoryPage.parse(modified, 1),
      throwsFormatException,
    );
  });

  test('history rejects effective receipt for another operation', () {
    final modified = copyJson(object(contract['history_after']));

    final record = object((modified['data'] as List).single);

    final remote = object((record['operations'] as List).single);

    final receipt = object(remote['effective_receipt']);

    final response = object(receipt['response']);

    object(response['data'])['operation_uuid'] =
        'aa000000-0000-4000-8000-000000000001';

    expect(
      () => MobileProductionHistoryPage.parse(modified, 1),
      throwsFormatException,
    );
  });
}

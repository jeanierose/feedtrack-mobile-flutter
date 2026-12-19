import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../api/api_response.dart';
import '../config/app_config.dart';
import '../models/feed_formula.dart';
import '../models/mobile_production_batch.dart';
import '../models/mobile_production_operation.dart';
import '../models/mobile_production_requests.dart';
import '../models/mobile_production_status.dart';
import '../models/mobile_production_timestamp.dart';
import '../models/production_quantities.dart';
import '../models/provisional_inventory.dart';
import '../models/submission_token.dart';
import '../offline/mobile_production_store.dart';
import 'provisional_inventory_service.dart';

/// Records local production only. The lifecycle API is called by a later phase.
class MobileProductionLifecycleService {
  MobileProductionLifecycleService({
    required this.store,
    this.provisionalInventory,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final MobileProductionStore store;
  final ProvisionalInventoryService? provisionalInventory;
  final DateTime Function() _now;

  static const _refresh = MobileProductionException(
    'production_refresh_required',
    'Refresh production data to verify this formulation and its stock snapshot.',
  );
  static const _invalidQuantity = MobileProductionException(
    'invalid_quantity',
    'The production quantity is outside the supported range.',
  );
  static const _accountChanged = MobileProductionException(
    'account_changed',
    'The active account changed.',
  );

  Future<MobileProductionBatch> createProduction(
    MobileProductionCreateRequest request, {
    bool checkAvailableStock = false,
  }) async {
    final intent = request.intent;
    return store.record(intent.clientBatchUuid, (_, original) async {
      final formula = request.formula;
      final revision = formula.version;
      final planned = request.plannedQuantityGrams;
      if (!isMobileProductionUuid(intent.operationUuid) ||
          intent.operationUuid == intent.clientBatchUuid) {
        throw const MobileProductionException(
          'invalid_intent',
          'The creation intent is invalid. Open a new production form.',
        );
      }
      if (planned <= 0 || planned > maxProductionMilliKg) {
        throw _invalidQuantity;
      }
      if (request.feed.id <= 0 ||
          formula.id <= 0 ||
          formula.feedId != request.feed.id ||
          revision == null ||
          !isMobileProductionRevision(revision)) {
        throw _refresh;
      }
      final String date;
      try {
        date = formatProductionDate(request.batchDate);
      } on FormatException {
        throw const MobileProductionException(
          'invalid_date',
          'Enter a supported production date.',
        );
      }
      final payload = <String, Object?>{
        'feed_id': request.feed.id,
        'formula_id': formula.id,
        'formula_version': revision,
        'batch_date': date,
        'target_quantity': formatProductionKg(planned),
        'remarks': _remarks(request.remarks),
      };
      if (original != null) {
        if (original.operationUuid == intent.operationUuid &&
            mapEquals(original.immutablePayload, payload)) {
          return original;
        }
        throw const MobileProductionException(
          'creation_intent_conflict',
          'This creation intent already belongs to a recorded batch. Use a new intent for a different batch.',
        );
      }

      final reads = store.reads;
      final scope = reads.scope!;
      final generation = reads.generation;
      final verify =
          reads.verifySelectedProduction ?? reads.verifyOfflineProduction;
      final ready =
          verify != null && await verify(request.feed.id, formula.id, revision);
      if (reads.scope != scope || reads.generation != generation) {
        throw _accountChanged;
      }
      if (!ready) throw _refresh;

      final cached = await _verifiedFormula(
        scope,
        request.feed.id,
        formula.id,
        revision,
      );
      if (reads.scope != scope || reads.generation != generation) {
        throw _accountChanged;
      }
      if (cached == null) throw _refresh;
      final snapshot = _snapshot(cached, planned);
      final allocation = provisionalInventory;
      if (allocation != null) {
        final projection = await _projection(allocation);
        for (final ingredient in snapshot.ingredients) {
          final available = projection.safeAvailable(ingredient.materialId);
          if (available == null) throw _unverifiedInventory;
          if (ingredient.requiredGrams > available) {
            throw MobileProductionException(
              'provisional_inventory_insufficient',
              '${ingredient.materialName} is short by ${formatProductionKg(ingredient.requiredGrams - available)} kg.',
            );
          }
        }
      } else if (checkAvailableStock &&
          snapshot.ingredients.any(
            (item) => item.requiredGrams > item.availableGrams,
          )) {
        throw const MobileProductionException(
          'insufficient_stock',
          'Downloaded stock is insufficient for this batch.',
        );
      }
      return MobileProductionOperation(
        operationUuid: intent.operationUuid,
        clientBatchUuid: intent.clientBatchUuid,
        accountScope: scope,
        sequenceNumber: 1,
        action: MobileProductionAction.create,
        deviceTimestamp: _deviceTimestamp(),
        immutablePayload: payload,
        localEvidence: snapshot,
      );
    });
  }

  Future<MobileProductionBatch> startProduction(String clientBatchUuid) =>
      _transition(
        clientBatchUuid,
        MobileProductionAction.start,
        (_) => const {},
      );

  Future<MobileProductionBatch> finishProduction(String clientBatchUuid) =>
      _transition(
        clientBatchUuid,
        MobileProductionAction.finish,
        (_) => const {},
      );

  Future<MobileProductionBatch> completeProduction({
    required String clientBatchUuid,
    required int actualOutputGrams,
    String? remarks,
  }) => _transition(clientBatchUuid, MobileProductionAction.complete, (batch) {
    if (actualOutputGrams < 0 ||
        actualOutputGrams > maxProductionMilliKg ||
        actualOutputGrams > batch.formulatedInputGrams) {
      throw const MobileProductionException(
        'invalid_output',
        'Enter an output from zero up to the formulated input.',
      );
    }
    return {
      'actual_output_kg': formatProductionKg(actualOutputGrams),
      'remarks': _remarks(remarks),
    };
  });

  Future<MobileProductionBatch> cancelProduction({
    required String clientBatchUuid,
    required String reason,
  }) => _transition(clientBatchUuid, MobileProductionAction.cancel, (_) {
    if (reason.trim().isEmpty ||
        reason.runes.length > maxMobileProductionTextLength) {
      throw const MobileProductionException(
        'invalid_cancellation_reason',
        'Enter a cancellation reason of at most 2,000 characters.',
      );
    }
    return {'reason': reason};
  });

  Future<MobileProductionBatch> _transition(
    String clientBatchUuid,
    MobileProductionAction action,
    Map<String, Object?> Function(MobileProductionBatch) payload,
  ) => store.record(clientBatchUuid, (batch, _) async {
    if (batch == null) {
      throw const MobileProductionException(
        'batch_not_found',
        'The local production batch is unavailable in this account.',
      );
    }
    if (batch.localStatus != action.previousStatus || batch.requiresReview) {
      throw const MobileProductionException(
        'invalid_transition',
        'This production action is unavailable in the current batch state.',
      );
    }
    final allocation = provisionalInventory;
    if (allocation != null && action == MobileProductionAction.start) {
      final projection = await _projection(allocation);
      if (projection.unresolvedBatches.contains(clientBatchUuid)) {
        throw _unverifiedInventory;
      }
      for (final ingredient in batch.formulationSnapshot.ingredients) {
        final available = projection.safeAvailable(ingredient.materialId);
        final material = projection.materials[ingredient.materialId];
        if (available == null ||
            available < 0 ||
            (material?.projectedPhysical ?? 0) < ingredient.requiredGrams ||
            (material?.projectedReserved ?? 0) < ingredient.requiredGrams) {
          throw _unverifiedInventory;
        }
      }
    }
    if (allocation != null &&
        (action == MobileProductionAction.finish ||
            action == MobileProductionAction.complete)) {
      final operations = await store.operationsForBatch(clientBatchUuid);
      final attempted = operations.where(
        (op) =>
            op.delivery.attempts > 0 &&
            op.syncStatus != MobileProductionOperationStatus.applied,
      );
      if (attempted.isNotEmpty) {
        final projection = await _projection(allocation);
        if (attempted.any(
          (op) =>
              projection.operationEvidence[op.operationUuid] ==
              InventoryInclusion.unknown,
        )) {
          throw _unverifiedInventory;
        }
      }
    }
    return MobileProductionOperation(
      operationUuid: newSubmissionToken(),
      clientBatchUuid: batch.clientBatchUuid,
      accountScope: batch.accountScope,
      sequenceNumber: batch.nextLocalSequence,
      action: action,
      deviceTimestamp: _deviceTimestamp(),
      immutablePayload: payload(batch),
    );
  });

  static const _unverifiedInventory = MobileProductionException(
    'provisional_inventory_unverified',
    'Material availability cannot be verified. Refresh production inventory and review unresolved stock effects.',
  );

  Future<ProvisionalInventoryProjection> _projection(
    ProvisionalInventoryService inventory,
  ) async {
    final account = inventory.snapshots.accountFor(store.currentUser());
    if (account == null) throw _accountChanged;
    try {
      return await inventory.recover(account);
    } on FormatException {
      throw _unverifiedInventory;
    } on MobileProductionException {
      rethrow;
    } catch (_) {
      throw _unverifiedInventory;
    }
  }

  Future<FeedFormula?> _verifiedFormula(
    String scope,
    int feedId,
    int formulaId,
    String revision,
  ) async {
    final request = RequestOptions(
      baseUrl: AppConfig.requestBaseUrl,
      path: '/feed-formulas/$feedId',
      queryParameters: {'formula_id': formulaId},
    );
    final cached = await store.reads.cached(
      request,
      request.uri.toString(),
      scope,
      announce: false,
    );
    if (cached == null) return null;
    final formula = FeedFormula.fromJson(
      ApiResponse.readDataObject(cached.data),
    );
    return formula.version == revision ? formula : null;
  }

  MobileProductionFormulationSnapshot _snapshot(
    FeedFormula formula,
    int planned,
  ) {
    final requirements = scaleProductionIngredients(
      {for (final item in formula.items) item.rawMaterialId: item.referenceKg},
      formula.baseQuantityKg,
      planned,
    );
    if (requirements == null) {
      throw const MobileProductionException(
        'invalid_requirements',
        'The formulation cannot be scaled to the selected quantity.',
      );
    }
    try {
      return MobileProductionFormulationSnapshot(
        feedId: formula.feedId,
        feedName: formula.feedName,
        formulaId: formula.id,
        formulaRevision: formula.version!,
        formulaName: formula.name,
        formulaVersionNumber: formula.versionNumber,
        referenceGrams: formula.baseQuantityKg,
        baseUnit: formula.baseUnit,
        ingredients: formula.items.map((item) {
          final reserved = item.reservedStockKg;
          final available = item.verifiedProductionAvailableKg;
          if (reserved == null || available == null) throw _refresh;
          return MobileProductionIngredientSnapshot(
            formulaItemId: item.id,
            materialId: item.rawMaterialId,
            materialName: item.materialName,
            referenceGrams: item.referenceKg,
            requiredGrams: requirements[item.rawMaterialId]!,
            stockGrams: item.stockKg,
            reservedGrams: reserved,
            availableGrams: available,
          );
        }),
      );
    } on FormatException {
      throw _refresh;
    }
  }

  String _deviceTimestamp() {
    try {
      return formatProductionDeviceTimestamp(_now());
    } on FormatException {
      throw const MobileProductionException(
        'invalid_device_clock',
        'Set a valid device date and time before recording production.',
      );
    }
  }

  String? _remarks(String? value) {
    if (value != null && value.runes.length > maxMobileProductionTextLength) {
      throw const MobileProductionException(
        'invalid_remarks',
        'Remarks must contain at most 2,000 characters.',
      );
    }
    return value;
  }
}

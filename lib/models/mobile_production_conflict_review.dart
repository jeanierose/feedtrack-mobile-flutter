import 'dart:convert';

import 'mobile_production_operation.dart';
import 'mobile_production_status.dart';
import 'mobile_production_sync_response.dart';

enum MobileProductionReviewState {
  open('open'),
  underReview('under_review'),
  awaitingInformation('awaiting_information'),
  resolved('resolved'),
  rejected('rejected');

  const MobileProductionReviewState(this.apiValue);

  final String apiValue;

  static MobileProductionReviewState parse(Object? value) => values.firstWhere(
    (state) => state.apiValue == value,
    orElse: () => throw invalidProductionResponse,
  );
}

enum MobileProductionReviewOutcome {
  noBusinessEffect('no_business_effect_applied'),
  reconciliationRequired('further_reconciliation_required'),
  rejectedWithoutApplication('rejected_without_application'),
  reevaluationFailed('reevaluation_failed'),
  effectivelyApplied('effectively_applied');

  const MobileProductionReviewOutcome(this.apiValue);

  final String apiValue;

  static MobileProductionReviewOutcome parse(Object? value) =>
      values.firstWhere(
        (outcome) => outcome.apiValue == value,
        orElse: () => throw invalidProductionResponse,
      );
}

class MobileProductionEffectiveReceipt {
  MobileProductionEffectiveReceipt.parse(
    Object? value,
    MobileProductionOperation operation, {
    required int expectedRevision,
    required String expectedResolutionUuid,
  }) {
    final data = productionObject(value);

    if (operation.action != MobileProductionAction.create ||
        operation.sequenceNumber != 1 ||
        data['revision'] is! int ||
        data['revision'] != expectedRevision ||
        data['resolution_uuid'] != expectedResolutionUuid ||
        data['response_status'] != 201) {
      throw invalidProductionResponse;
    }

    revision = expectedRevision;
    resolutionUuid = expectedResolutionUuid;

    appliedAt = productionTime(data['applied_at']);

    response = MobileProductionSyncResponse.parse(
      data['response'],
      operation,
      replayed: false,
      creation: operation,
    );

    if (!appliedAt.isAtSameMomentAs(response.appliedAt)) {
      throw invalidProductionResponse;
    }
  }

  late final int revision;
  late final String resolutionUuid;
  late final DateTime appliedAt;
  late final MobileProductionSyncResponse response;

  int get productionId => response.production.id;

  String get batchCode => response.production.batchCode;
}

class MobileProductionConflictReview {
  MobileProductionConflictReview.parse(
    Object? body,
    MobileProductionOperation operation,
  ) {
    final root = productionObject(body);
    final data = productionObject(root['data']);

    if (root['success'] != true ||
        data['version'] is! int ||
        data['version'] != 1 ||
        data['client_batch_uuid'] != operation.clientBatchUuid ||
        data['operation_uuid'] != operation.operationUuid ||
        data['sequence_number'] is! int ||
        data['sequence_number'] != operation.sequenceNumber ||
        data['action'] != operation.action.apiValue ||
        data['original_outcome'] != 'conflict' ||
        data['original_response_status'] != 409) {
      throw invalidProductionResponse;
    }

    clientBatchUuid = operation.clientBatchUuid;
    operationUuid = operation.operationUuid;
    accountScope = operation.accountScope;
    sequenceNumber = operation.sequenceNumber;

    final rawRevision = data['revision'];

    if (rawRevision is! int || rawRevision < 0) {
      throw invalidProductionResponse;
    }

    revision = rawRevision;

    state = MobileProductionReviewState.parse(data['review_state']);

    outcome = MobileProductionReviewOutcome.parse(data['effective_outcome']);

    resolutionUuid = data['resolution_uuid'] == null
        ? null
        : productionUuid(data['resolution_uuid']);

    reviewedAt = data['reviewed_at'] == null
        ? null
        : productionTime(data['reviewed_at']);

    if (revision == 0) {
      if (state != MobileProductionReviewState.open ||
          resolutionUuid != null ||
          reviewedAt != null ||
          outcome != MobileProductionReviewOutcome.noBusinessEffect) {
        throw invalidProductionResponse;
      }
    } else if (state == MobileProductionReviewState.open ||
        resolutionUuid == null ||
        reviewedAt == null) {
      throw invalidProductionResponse;
    }

    conflictCode = productionText(data['conflict_code']);

    if (!const {
      'insufficient_raw_material_stock',
      'lifecycle_validation_failed',
      'required_record_unavailable',
    }.contains(conflictCode)) {
      throw invalidProductionResponse;
    }

    final original = MobileProductionSyncFailure.conflict(
      data['original_response'],
      operation,
    );

    if (original.code != conflictCode ||
        original.kind != MobileProductionFailureKind.review ||
        (operation.delivery.conflictCode != null &&
            operation.delivery.conflictCode != conflictCode)) {
      throw invalidProductionResponse;
    }

    final storedOriginal = operation.delivery.serverResponse;

    if (storedOriginal != null &&
        !sameReviewJson(storedOriginal, original.envelope)) {
      throw invalidProductionResponse;
    }

    final validOutcome = switch (state) {
      MobileProductionReviewState.open =>
        outcome == MobileProductionReviewOutcome.noBusinessEffect,

      MobileProductionReviewState.underReview ||
      MobileProductionReviewState.awaitingInformation =>
        outcome == MobileProductionReviewOutcome.noBusinessEffect ||
            outcome == MobileProductionReviewOutcome.reconciliationRequired ||
            outcome == MobileProductionReviewOutcome.reevaluationFailed,

      MobileProductionReviewState.rejected =>
        outcome == MobileProductionReviewOutcome.rejectedWithoutApplication,

      MobileProductionReviewState.resolved =>
        outcome == MobileProductionReviewOutcome.effectivelyApplied,
    };

    if (!validOutcome) {
      throw invalidProductionResponse;
    }

    if (state == MobileProductionReviewState.resolved) {
      if (data['effective_status'] != 'applied' ||
          resolutionUuid == null ||
          conflictCode != 'insufficient_raw_material_stock') {
        throw invalidProductionResponse;
      }

      effectiveReceipt = MobileProductionEffectiveReceipt.parse(
        data['effective_receipt'],
        operation,
        expectedRevision: revision,
        expectedResolutionUuid: resolutionUuid!,
      );
    } else {
      if (data['effective_status'] != 'conflict' ||
          data['effective_receipt'] != null) {
        throw invalidProductionResponse;
      }

      effectiveReceipt = null;
    }

    _encoded = jsonEncode(root);
  }

  late final String clientBatchUuid;
  late final String operationUuid;
  late final String accountScope;
  late final int sequenceNumber;
  late final int revision;

  late final MobileProductionReviewState state;
  late final MobileProductionReviewOutcome outcome;

  late final String conflictCode;
  late final String? resolutionUuid;
  late final DateTime? reviewedAt;

  late final MobileProductionEffectiveReceipt? effectiveReceipt;

  late final String _encoded;

  bool get isResolved => state == MobileProductionReviewState.resolved;

  bool get isRejected => state == MobileProductionReviewState.rejected;

  bool get hasEffectiveReceipt => effectiveReceipt != null;

  bool get requiresManagementReview => !isResolved && !isRejected;

  ProductionJson toJson() => productionObject(jsonDecode(_encoded));
}

/// JSON object key ordering is not part of a receipt's identity.
/// Array order and individual values remain significant.
bool sameReviewJson(Object? left, Object? right) {
  if (left is Map && right is Map) {
    if (left.length != right.length) {
      return false;
    }

    return left.keys.every(
      (key) => right.containsKey(key) && sameReviewJson(left[key], right[key]),
    );
  }

  if (left is List && right is List) {
    if (left.length != right.length) {
      return false;
    }

    for (var i = 0; i < left.length; i++) {
      if (!sameReviewJson(left[i], right[i])) {
        return false;
      }
    }

    return true;
  }

  return left.runtimeType == right.runtimeType && left == right;
}

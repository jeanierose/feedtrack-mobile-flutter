import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'mobile_production_requests.dart';
import 'mobile_production_status.dart';
import 'mobile_production_timestamp.dart';
import 'production_quantities.dart';
import 'mobile_production_conflict_review.dart';

class MobileProductionDelivery {
  MobileProductionDelivery({
    this.status = MobileProductionOperationStatus.pending,
    this.attempts = 0,
    this.lastAttempt,
    this.nextAttempt,
    this.serverReceivedAt,
    this.serverAppliedAt,
    Map<String, Object?>? serverResponse,
    this.conflictCode,
    this.errorMessage,
    this.errorCode,
    this.outcomeUncertain = false,
  }) : serverResponse = serverResponse == null
           ? null
           : _frozenObject(serverResponse) {
    if (attempts < 0 ||
        (nextAttempt != null && lastAttempt == null) ||
        (nextAttempt != null && nextAttempt!.isBefore(lastAttempt!)) ||
        (serverAppliedAt != null &&
            status != MobileProductionOperationStatus.applied) ||
        (serverAppliedAt != null &&
            serverReceivedAt != null &&
            serverAppliedAt!.isBefore(serverReceivedAt!))) {
      throw const FormatException('Invalid operation delivery metadata.');
    }
  }

  final MobileProductionOperationStatus status;
  final int attempts;
  final DateTime? lastAttempt;
  final DateTime? nextAttempt;
  final DateTime? serverReceivedAt;
  final DateTime? serverAppliedAt;
  final Map<String, Object?>? serverResponse;
  final String? conflictCode;
  final String? errorMessage;
  final String? errorCode;
  final bool outcomeUncertain;

  factory MobileProductionDelivery.fromJson(Map<String, Object?> json) =>
      MobileProductionDelivery(
        status: MobileProductionOperationStatus.parse(json['status']),
        attempts: json['attempts'] as int,
        lastAttempt: _date(json['last_attempt']),
        nextAttempt: _date(json['next_attempt']),
        serverReceivedAt: _date(json['server_received_at']),
        serverAppliedAt: _date(json['server_applied_at']),
        serverResponse: json['server_response'] as Map<String, Object?>?,
        conflictCode: json['conflict_code'] as String?,
        errorMessage: json['error_message'] as String?,
        errorCode: json['error_code'] as String?,
        outcomeUncertain: json['outcome_uncertain'] as bool? ?? false,
      );

  Map<String, Object?> toJson() => {
    'status': status.storedValue,
    'attempts': attempts,
    'last_attempt': lastAttempt?.toUtc().toIso8601String(),
    'next_attempt': nextAttempt?.toUtc().toIso8601String(),
    'server_received_at': serverReceivedAt?.toUtc().toIso8601String(),
    'server_applied_at': serverAppliedAt?.toUtc().toIso8601String(),
    'server_response': serverResponse,
    'conflict_code': conflictCode,
    'error_message': errorMessage,
    if (errorCode != null) 'error_code': errorCode,
    if (outcomeUncertain) 'outcome_uncertain': true,
  };

  static DateTime? _date(Object? value) =>
      value == null ? null : DateTime.parse(value as String).toUtc();
}

class MobileProductionOperation {
  MobileProductionOperation({
    required this.operationUuid,
    required this.clientBatchUuid,
    required this.accountScope,
    required this.sequenceNumber,
    required this.action,
    required this.deviceTimestamp,
    required Map<String, Object?> immutablePayload,
    this.localEvidence,
    MobileProductionDelivery? delivery,
    Map<String, Object?>? effectiveReviewEvidence,
  }) : deviceRecordedAt = parseProductionDeviceTimestamp(deviceTimestamp),
       immutablePayload = _frozenObject(immutablePayload),
       delivery = delivery ?? MobileProductionDelivery() {
    if (!isMobileProductionUuid(operationUuid) ||
        !isMobileProductionUuid(clientBatchUuid) ||
        operationUuid == clientBatchUuid ||
        accountScope.trim().isEmpty ||
        sequenceNumber < 1 ||
        sequenceNumber > maxMobileProductionSequence ||
        (sequenceNumber == 1) != (action == MobileProductionAction.create)) {
      throw const FormatException(
        'Invalid production operation identity or sequence.',
      );
    }

    _validatePayload();

    effectiveReview = effectiveReviewEvidence == null
        ? null
        : MobileProductionConflictReview.parse(effectiveReviewEvidence, this);

    if (effectiveReview != null &&
        (deliveryStatus != MobileProductionOperationStatus.requiresReview ||
            effectiveReview!.effectiveReceipt == null ||
            this.delivery.serverResponse == null)) {
      throw const FormatException('Invalid effective application evidence.');
    }
  }

  static const serializationVersion = 1;

  final String operationUuid;
  final String clientBatchUuid;
  final String accountScope;
  final int sequenceNumber;
  final MobileProductionAction action;
  final String deviceTimestamp;
  final DateTime deviceRecordedAt;
  final Map<String, Object?> immutablePayload;
  final MobileProductionFormulationSnapshot? localEvidence;
  final MobileProductionDelivery delivery;

  late final MobileProductionConflictReview? effectiveReview;

  bool get hasEffectiveApplication => effectiveReview?.effectiveReceipt != null;

  MobileProductionOperationStatus get deliveryStatus => delivery.status;

  MobileProductionOperationStatus get syncStatus => hasEffectiveApplication
      ? MobileProductionOperationStatus.applied
      : delivery.status;

  Map<String, Object?>? get effectiveServerResponse =>
      effectiveReview?.effectiveReceipt?.response.envelope ??
      delivery.serverResponse;

  DateTime? get effectiveServerAppliedAt =>
      effectiveReview?.effectiveReceipt?.appliedAt ?? delivery.serverAppliedAt;

  MobileProductionOperation withEffectiveReview(
    MobileProductionConflictReview review,
  ) => MobileProductionOperation(
    operationUuid: operationUuid,
    clientBatchUuid: clientBatchUuid,
    accountScope: accountScope,
    sequenceNumber: sequenceNumber,
    action: action,
    deviceTimestamp: deviceTimestamp,
    immutablePayload: immutablePayload,
    localEvidence: localEvidence,
    delivery: delivery,
    effectiveReviewEvidence: review.toJson(),
  );

  MobileProductionOperation withSyncState(MobileProductionDelivery state) =>
      MobileProductionOperation(
        operationUuid: operationUuid,
        clientBatchUuid: clientBatchUuid,
        accountScope: accountScope,
        sequenceNumber: sequenceNumber,
        action: action,
        deviceTimestamp: deviceTimestamp,
        immutablePayload: immutablePayload,
        localEvidence: localEvidence,
        delivery: state,
      );

  bool sameRequest(MobileProductionOperation other) =>
      accountScope == other.accountScope &&
      operationUuid == other.operationUuid &&
      clientBatchUuid == other.clientBatchUuid &&
      sequenceNumber == other.sequenceNumber &&
      action == other.action &&
      deviceTimestamp == other.deviceTimestamp &&
      mapEquals(immutablePayload, other.immutablePayload) &&
      jsonEncode(localEvidence?.toJson()) ==
          jsonEncode(other.localEvidence?.toJson());

  Map<String, Object?> toApiPayload() => {
    'client_batch_uuid': clientBatchUuid,
    'operation_uuid': operationUuid,
    'sequence_number': sequenceNumber,
    'action': action.apiValue,
    'device_recorded_at': deviceTimestamp,
    'payload': immutablePayload,
  };

  Map<String, Object?> toJson() => {
    'version': serializationVersion,
    'account_scope': accountScope,
    ...toApiPayload(),
    'local_evidence': localEvidence?.toJson(),
    'delivery': delivery.toJson(),
  };

  factory MobileProductionOperation.fromJson(Map<String, Object?> json) {
    if (json['version'] is! int || json['version'] != serializationVersion) {
      throw const FormatException(
        'Unsupported operation serialization version.',
      );
    }
    final evidence = json['local_evidence'] as Map<String, Object?>?;
    return MobileProductionOperation(
      operationUuid: json['operation_uuid'] as String,
      clientBatchUuid: json['client_batch_uuid'] as String,
      accountScope: json['account_scope'] as String,
      sequenceNumber: json['sequence_number'] as int,
      action: MobileProductionAction.parse(json['action']),
      deviceTimestamp: json['device_recorded_at'] as String,
      immutablePayload: json['payload'] as Map<String, Object?>,
      localEvidence: evidence == null
          ? null
          : MobileProductionFormulationSnapshot.fromJson(evidence),
      delivery: MobileProductionDelivery.fromJson(
        json['delivery'] as Map<String, Object?>,
      ),
    );
  }

  void _validatePayload() {
    final payload = immutablePayload;
    const invalid = FormatException('Invalid production operation payload.');
    final allowed = switch (action) {
      MobileProductionAction.create => const {
        'feed_id',
        'formula_id',
        'formula_version',
        'batch_date',
        'target_quantity',
        'remarks',
      },
      MobileProductionAction.complete => const {'actual_output_kg', 'remarks'},
      MobileProductionAction.cancel => const {'reason'},
      _ => const <String>{},
    };
    if (payload.keys.any((key) => !allowed.contains(key)) ||
        (action != MobileProductionAction.create && localEvidence != null)) {
      throw invalid;
    }
    final remarks = payload['remarks'];
    if (remarks != null &&
        (remarks is! String ||
            remarks.runes.length > maxMobileProductionTextLength)) {
      throw invalid;
    }

    switch (action) {
      case MobileProductionAction.create:
        final evidence = localEvidence;
        final date = payload['batch_date'];
        final weight = payload['target_quantity'];
        final planned = weight is String ? parseProductionKg(weight) : null;
        if (evidence == null ||
            payload['feed_id'] is! int ||
            payload['formula_id'] is! int ||
            payload['feed_id'] != evidence.feedId ||
            payload['formula_id'] != evidence.formulaId ||
            payload['formula_version'] != evidence.formulaRevision ||
            date is! String ||
            planned == null ||
            !evidence.matchesPlan(planned)) {
          throw invalid;
        }
        parseProductionDate(date);
      case MobileProductionAction.complete:
        final weight = payload['actual_output_kg'];
        if (weight is! String || parseProductionKg(weight) == null) {
          throw invalid;
        }
      case MobileProductionAction.cancel:
        final reason = payload['reason'];
        if (reason is! String ||
            reason.trim().isEmpty ||
            reason.runes.length > maxMobileProductionTextLength) {
          throw invalid;
        }
      case MobileProductionAction.start || MobileProductionAction.finish:
        break;
    }
  }
}

Map<String, Object?> _frozenObject(Map<String, Object?> source) =>
    Map.unmodifiable({
      for (final entry in source.entries) entry.key: _frozenValue(entry.value),
    });

Object? _frozenValue(Object? value) => switch (value) {
  null || bool() || String() => value,
  num() when value.isFinite => value,
  Map<String, Object?>() => _frozenObject(value),
  List() => List<Object?>.unmodifiable(value.map(_frozenValue)),
  _ => throw const FormatException('Unsupported production operation data.'),
};

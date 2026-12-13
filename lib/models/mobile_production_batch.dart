import 'mobile_production_operation.dart';
import 'mobile_production_requests.dart';
import 'mobile_production_status.dart';
import 'mobile_production_timestamp.dart';
import 'production_quantities.dart';

class MobileProductionBatch {
  MobileProductionBatch({
    required this.clientBatchUuid,
    required this.accountScope,
    required this.formulationSnapshot,
    required this.plannedQuantityGrams,
    required this.batchDate,
    required this.localStatus,
    required this.syncStatus,
    required this.lastLocalSequence,
    required this.lastServerAppliedSequence,
    required this.createdAt,
    required this.updatedAt,
    this.serverProductionId,
    this.serverBatchCode,
    this.serverStatus,
    this.actualOutputGrams,
    this.initialRemarks,
    this.completionRemarks,
    this.cancellationReason,
    this.localStartedAt,
    this.localFinishedAt,
    this.localCompletedAt,
    this.localCancelledAt,
    this.serverStartedAt,
    this.serverFinishedAt,
    this.serverCompletedAt,
    this.serverCancelledAt,
    this.conflictCode,
    this.conflictMessage,
    this.conflictingSequence,
    this.conflictingOperationUuid,
  }) {
    formatProductionDate(batchDate);
    if (!isMobileProductionUuid(clientBatchUuid) ||
        accountScope.trim().isEmpty ||
        !formulationSnapshot.matchesPlan(plannedQuantityGrams) ||
        (actualOutputGrams != null &&
            (actualOutputGrams! < 0 ||
                actualOutputGrams! > formulatedInputGrams)) ||
        (actualOutputGrams != null) != isCompleted ||
        (serverProductionId != null && serverProductionId! <= 0) ||
        lastLocalSequence != _sequenceFor(localStatus) ||
        lastServerAppliedSequence < 0 ||
        lastServerAppliedSequence > lastLocalSequence ||
        (serverStatus == null) != (lastServerAppliedSequence == 0) ||
        (serverProductionId == null) != (serverStatus == null) ||
        (serverStatus == null &&
            [
              serverBatchCode,
              serverStartedAt,
              serverFinishedAt,
              serverCompletedAt,
              serverCancelledAt,
            ].any((value) => value != null)) ||
        (serverStatus != null &&
            (_sequenceFor(serverStatus!) != lastServerAppliedSequence ||
                (serverStatus == MobileProductionStatus.cancelled &&
                    !isCancelled) ||
                (isCancelled &&
                    lastServerAppliedSequence == 2 &&
                    serverStatus != localStatus))) ||
        (syncStatus == MobileProductionSyncStatus.applied) !=
            (lastServerAppliedSequence == lastLocalSequence) ||
        (syncStatus == MobileProductionSyncStatus.pending &&
            lastServerAppliedSequence != 0) ||
        (syncStatus == MobileProductionSyncStatus.partiallyApplied &&
            lastServerAppliedSequence == 0) ||
        (conflictingSequence != null &&
            (conflictingSequence! <= lastServerAppliedSequence ||
                conflictingSequence! > lastLocalSequence)) ||
        (conflictingOperationUuid != null &&
            !isMobileProductionUuid(conflictingOperationUuid!))) {
      throw const FormatException('Invalid production batch state.');
    }

    final timestamps = [
      createdAt,
      localStartedAt,
      localFinishedAt,
      localCompletedAt,
      localCancelledAt,
    ].nonNulls.toList();
    if ((localStartedAt != null) != (!isPending && !isCancelled) ||
        (localFinishedAt != null) != (isAwaitingResults || isCompleted) ||
        (localCompletedAt != null) != isCompleted ||
        (localCancelledAt != null) != isCancelled ||
        (isCancelled &&
            (cancellationReason == null ||
                cancellationReason!.trim().isEmpty)) ||
        !timestamps.last.isAtSameMomentAs(updatedAt)) {
      throw const FormatException('Invalid production batch timestamps.');
    }
    for (var i = 1; i < timestamps.length; i++) {
      if (timestamps[i].isBefore(timestamps[i - 1])) {
        throw const FormatException('Production timestamps are out of order.');
      }
    }
  }

  static const serializationVersion = 1;
  static const sackWeightGrams = 50000;

  final String clientBatchUuid;
  final String accountScope;
  final int? serverProductionId;
  final String? serverBatchCode;
  final MobileProductionFormulationSnapshot formulationSnapshot;
  final int plannedQuantityGrams;
  final int? actualOutputGrams;
  final DateTime batchDate;
  final String? initialRemarks;
  final String? completionRemarks;
  final String? cancellationReason;
  final MobileProductionStatus localStatus;
  final MobileProductionStatus? serverStatus;
  final MobileProductionSyncStatus syncStatus;
  final int lastLocalSequence;
  final int lastServerAppliedSequence;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? localStartedAt;
  final DateTime? localFinishedAt;
  final DateTime? localCompletedAt;
  final DateTime? localCancelledAt;
  final DateTime? serverStartedAt;
  final DateTime? serverFinishedAt;
  final DateTime? serverCompletedAt;
  final DateTime? serverCancelledAt;
  final String? conflictCode;
  final String? conflictMessage;
  final int? conflictingSequence;
  final String? conflictingOperationUuid;

  int get feedId => formulationSnapshot.feedId;
  String get feedName => formulationSnapshot.feedName;
  int get formulaId => formulationSnapshot.formulaId;
  String get formulaRevision => formulationSnapshot.formulaRevision;
  String? get formulaName => formulationSnapshot.formulaName;
  int? get formulaVersionNumber => formulationSnapshot.formulaVersionNumber;
  Map<int, int> get ingredientRequirementSnapshot =>
      formulationSnapshot.requirements;
  int get formulatedInputGrams => formulationSnapshot.formulatedInputGrams;
  bool get isPending => localStatus == MobileProductionStatus.pending;
  bool get isInProgress => localStatus == MobileProductionStatus.inProgress;
  bool get isAwaitingResults =>
      localStatus == MobileProductionStatus.awaitingResults;
  bool get isCompleted => localStatus == MobileProductionStatus.completed;
  bool get isCancelled => localStatus == MobileProductionStatus.cancelled;
  bool get isTerminal => isCompleted || isCancelled;
  bool get hasPendingOperations =>
      lastServerAppliedSequence < lastLocalSequence;
  bool get requiresReview =>
      syncStatus == MobileProductionSyncStatus.requiresReview;
  int get nextLocalSequence => lastLocalSequence + 1;
  int get nextServerSequence => lastServerAppliedSequence + 1;
  int? get fullSacks =>
      actualOutputGrams == null ? null : actualOutputGrams! ~/ sackWeightGrams;
  int? get remainingOutputGrams =>
      actualOutputGrams == null ? null : actualOutputGrams! % sackWeightGrams;
  double? get yieldPercent => actualOutputGrams == null
      ? null
      : actualOutputGrams! * 100 / formulatedInputGrams;
  int? get productionDifferenceGrams => actualOutputGrams == null
      ? null
      : formulatedInputGrams - actualOutputGrams!;
  int? get productionDifference => productionDifferenceGrams;

  static int _sequenceFor(MobileProductionStatus status) => switch (status) {
    MobileProductionStatus.pending => 1,
    MobileProductionStatus.inProgress || MobileProductionStatus.cancelled => 2,
    MobileProductionStatus.awaitingResults => 3,
    MobileProductionStatus.completed => 4,
  };

  factory MobileProductionBatch.fromJournal(
    List<MobileProductionOperation> journal,
  ) {
    const invalid = FormatException(
      'The production journal has inconsistent records.',
    );
    if (journal.isEmpty) throw invalid;
    final first = journal.first;
    final evidence = first.localEvidence;
    if (evidence == null) throw invalid;

    MobileProductionStatus? status;
    MobileProductionStatus? serverStatus;
    MobileProductionOperation? unresolved;
    var previousTime = first.deviceRecordedAt;
    var lastApplied = 0;
    var expected = 1;
    int? actualOutput;
    Map<String, Object?>? lastConfirmed;
    final operations = <MobileProductionAction, MobileProductionOperation>{};
    final identifiers = <String>{};
    for (final operation in journal) {
      if (operation.accountScope != first.accountScope ||
          operation.clientBatchUuid != first.clientBatchUuid ||
          operation.sequenceNumber != expected ||
          operation.action.previousStatus != status ||
          !identifiers.add(operation.operationUuid) ||
          operation.deviceRecordedAt.isBefore(previousTime)) {
        throw invalid;
      }
      operations[operation.action] = operation;
      status = operation.action.resultStatus;
      previousTime = operation.deviceRecordedAt;
      expected++;
      if (operation.action == MobileProductionAction.complete) {
        actualOutput = parseProductionKg(
          operation.immutablePayload['actual_output_kg'] as String,
        );
      }
      if (operation.syncStatus == MobileProductionOperationStatus.applied) {
        final data = operation.delivery.serverResponse?['data'];
        final production = data is Map ? data['production'] : null;
        if (unresolved != null ||
            production is! Map<String, Object?> ||
            MobileProductionStatus.parse(production['status']) != status ||
            (lastConfirmed != null &&
                lastConfirmed['id'] != production['id'])) {
          throw invalid;
        }
        lastConfirmed = production;
        serverStatus = status;
        lastApplied = operation.sequenceNumber;
      } else {
        unresolved ??= operation;
      }
    }

    final sync = switch (unresolved?.syncStatus) {
      null => MobileProductionSyncStatus.applied,
      MobileProductionOperationStatus.requiresReview =>
        MobileProductionSyncStatus.requiresReview,
      MobileProductionOperationStatus.failed =>
        MobileProductionSyncStatus.failed,
      MobileProductionOperationStatus.synchronizing =>
        MobileProductionSyncStatus.synchronizing,
      _ =>
        lastApplied > 0
            ? MobileProductionSyncStatus.partiallyApplied
            : MobileProductionSyncStatus.pending,
    };
    final conflict = sync == MobileProductionSyncStatus.requiresReview
        ? unresolved
        : null;
    return MobileProductionBatch(
      clientBatchUuid: first.clientBatchUuid,
      accountScope: first.accountScope,
      serverProductionId: lastConfirmed?['id'] as int?,
      serverBatchCode: lastConfirmed?['batch_code'] as String?,
      formulationSnapshot: evidence,
      plannedQuantityGrams: parseProductionKg(
        first.immutablePayload['target_quantity'] as String,
      )!,
      actualOutputGrams: actualOutput,
      batchDate: parseProductionDate(
        first.immutablePayload['batch_date'] as String,
      ),
      initialRemarks: first.immutablePayload['remarks'] as String?,
      completionRemarks:
          operations[MobileProductionAction.complete]
                  ?.immutablePayload['remarks']
              as String?,
      cancellationReason:
          operations[MobileProductionAction.cancel]?.immutablePayload['reason']
              as String?,
      localStatus: status!,
      serverStatus: serverStatus,
      syncStatus: sync,
      lastLocalSequence: journal.last.sequenceNumber,
      lastServerAppliedSequence: lastApplied,
      createdAt: first.deviceRecordedAt,
      updatedAt: previousTime,
      localStartedAt:
          operations[MobileProductionAction.start]?.deviceRecordedAt,
      localFinishedAt:
          operations[MobileProductionAction.finish]?.deviceRecordedAt,
      localCompletedAt:
          operations[MobileProductionAction.complete]?.deviceRecordedAt,
      localCancelledAt:
          operations[MobileProductionAction.cancel]?.deviceRecordedAt,
      serverStartedAt: _timestamp(lastConfirmed?['started_at']),
      serverFinishedAt: _timestamp(lastConfirmed?['production_ended_at']),
      serverCompletedAt: _timestamp(lastConfirmed?['completed_at']),
      serverCancelledAt: _timestamp(lastConfirmed?['cancelled_at']),
      conflictCode: conflict?.delivery.conflictCode,
      conflictMessage: conflict?.delivery.errorMessage,
      conflictingSequence: conflict?.sequenceNumber,
      conflictingOperationUuid: conflict?.operationUuid,
    );
  }

  Map<String, Object?> toJson() => {
    'version': serializationVersion,
    'client_batch_uuid': clientBatchUuid,
    'account_scope': accountScope,
    'server_production_id': serverProductionId,
    'server_batch_code': serverBatchCode,
    'formulation_snapshot': formulationSnapshot.toJson(),
    'planned_quantity_grams': plannedQuantityGrams,
    'actual_output_grams': actualOutputGrams,
    'production_difference_grams': productionDifferenceGrams,
    'batch_date': formatProductionDate(batchDate),
    'initial_remarks': initialRemarks,
    'completion_remarks': completionRemarks,
    'cancellation_reason': cancellationReason,
    'local_status': localStatus.apiValue,
    'server_status': serverStatus?.apiValue,
    'sync_status': syncStatus.storedValue,
    'last_local_sequence': lastLocalSequence,
    'last_server_applied_sequence': lastServerAppliedSequence,
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
    'local_started_at': localStartedAt?.toUtc().toIso8601String(),
    'local_finished_at': localFinishedAt?.toUtc().toIso8601String(),
    'local_completed_at': localCompletedAt?.toUtc().toIso8601String(),
    'local_cancelled_at': localCancelledAt?.toUtc().toIso8601String(),
    'server_started_at': serverStartedAt?.toUtc().toIso8601String(),
    'server_finished_at': serverFinishedAt?.toUtc().toIso8601String(),
    'server_completed_at': serverCompletedAt?.toUtc().toIso8601String(),
    'server_cancelled_at': serverCancelledAt?.toUtc().toIso8601String(),
    'conflict_code': conflictCode,
    'conflict_message': conflictMessage,
    'conflicting_sequence': conflictingSequence,
    'conflicting_operation_uuid': conflictingOperationUuid,
  };

  factory MobileProductionBatch.fromJson(Map<String, Object?> json) {
    if (json['version'] is! int || json['version'] != serializationVersion) {
      throw const FormatException('Unsupported batch serialization version.');
    }
    final batch = MobileProductionBatch(
      clientBatchUuid: json['client_batch_uuid'] as String,
      accountScope: json['account_scope'] as String,
      serverProductionId: json['server_production_id'] as int?,
      serverBatchCode: json['server_batch_code'] as String?,
      formulationSnapshot: MobileProductionFormulationSnapshot.fromJson(
        json['formulation_snapshot'] as Map<String, Object?>,
      ),
      plannedQuantityGrams: json['planned_quantity_grams'] as int,
      actualOutputGrams: json['actual_output_grams'] as int?,
      batchDate: parseProductionDate(json['batch_date'] as String),
      initialRemarks: json['initial_remarks'] as String?,
      completionRemarks: json['completion_remarks'] as String?,
      cancellationReason: json['cancellation_reason'] as String?,
      localStatus: MobileProductionStatus.parse(json['local_status']),
      serverStatus: json['server_status'] == null
          ? null
          : MobileProductionStatus.parse(json['server_status']),
      syncStatus: MobileProductionSyncStatus.parse(json['sync_status']),
      lastLocalSequence: json['last_local_sequence'] as int,
      lastServerAppliedSequence: json['last_server_applied_sequence'] as int,
      createdAt: _timestamp(json['created_at'] as String)!,
      updatedAt: _timestamp(json['updated_at'] as String)!,
      localStartedAt: _timestamp(json['local_started_at']),
      localFinishedAt: _timestamp(json['local_finished_at']),
      localCompletedAt: _timestamp(json['local_completed_at']),
      localCancelledAt: _timestamp(json['local_cancelled_at']),
      serverStartedAt: _timestamp(json['server_started_at']),
      serverFinishedAt: _timestamp(json['server_finished_at']),
      serverCompletedAt: _timestamp(json['server_completed_at']),
      serverCancelledAt: _timestamp(json['server_cancelled_at']),
      conflictCode: json['conflict_code'] as String?,
      conflictMessage: json['conflict_message'] as String?,
      conflictingSequence: json['conflicting_sequence'] as int?,
      conflictingOperationUuid: json['conflicting_operation_uuid'] as String?,
    );
    if (batch.productionDifferenceGrams !=
        json['production_difference_grams']) {
      throw const FormatException('Invalid production difference.');
    }
    return batch;
  }

  static DateTime? _timestamp(Object? value) =>
      value == null ? null : DateTime.parse(value as String).toUtc();
}

import 'package:flutter/foundation.dart';

import 'mobile_production_batch.dart';
import 'mobile_production_operation.dart';
import 'mobile_production_status.dart';
import 'mobile_production_sync_response.dart';
import 'mobile_production_timestamp.dart';
import 'production_quantities.dart';
import 'mobile_production_conflict_review.dart';

class MobileProductionHistoryPage {
  MobileProductionHistoryPage.parse(Object? body, int requested) {
    final root = productionObject(body);
    final rows = root['data'];
    final next = root['next_page'];
    if (root['success'] != true ||
        root['current_page'] is! int ||
        root['current_page'] != requested ||
        !root.containsKey('next_page') ||
        (next != null &&
            (next is! int || next != requested + 1 || next > 1000000)) ||
        rows is! List ||
        rows.length > 30 ||
        (next != null && rows.length != 30)) {
      throw invalidProductionResponse;
    }
    nextPage = next as int?;
    serverTime = productionTime(root['server_time']);
    final records = <MobileProductionHistoryRecord>[];
    final batches = <String>{};
    final productions = <int>{};
    final operations = <String>{};
    for (final row in rows) {
      final record = MobileProductionHistoryRecord.parse(productionObject(row));
      final productionId = record.production?.id;
      if (!batches.add(record.clientBatchUuid) ||
          (productionId != null && !productions.add(productionId)) ||
          record.operations.any(
            (operation) => !operations.add(operation.uuid),
          )) {
        throw invalidProductionResponse;
      }
      records.add(record);
    }
    items = List.unmodifiable(records);
  }

  late final List<MobileProductionHistoryRecord> items;
  late final int? nextPage;
  late final DateTime serverTime;
}

class MobileProductionHistoryRecord {
  MobileProductionHistoryRecord.parse(ProductionJson json) {
    clientBatchUuid = productionUuid(json['client_batch_uuid']);
    createdAt = productionTime(json['created_at']);
    updatedAt = productionTime(json['updated_at']);
    final status = json['sync_status'];
    final applied = json['last_applied_sequence'];
    final rows = json['operations'];
    if (applied is! int ||
        applied < 0 ||
        applied > 4 ||
        json['next_sequence'] is! int ||
        json['next_sequence'] != applied + 1 ||
        rows is! List ||
        rows.length < applied ||
        rows.length > applied + 1 ||
        rows.length > 4 ||
        updatedAt.isBefore(createdAt)) {
      throw invalidProductionResponse;
    }
    lastApplied = applied;
    final central = json['production'];
    production = central == null
        ? null
        : MobileProductionServerRecord.fromJson(productionObject(central));
    if ((applied == 0) != (production == null) ||
        (production != null && json['production_id'] is! int) ||
        json['production_id'] != production?.id) {
      throw invalidProductionResponse;
    }
    final mapped = <MobileProductionHistoryOperation>[];
    final ids = <String>{};
    MobileProductionStatus? predecessor;
    for (final value in rows) {
      final operation = MobileProductionHistoryOperation.parse(
        productionObject(value),
      );
      if (operation.uuid == clientBatchUuid ||
          !ids.add(operation.uuid) ||
          operation.sequence != mapped.length + 1 ||
          operation.action.previousStatus != predecessor ||
          (operation.sequence <= applied) != (operation.status == 'applied')) {
        throw invalidProductionResponse;
      }
      if (operation.status == 'applied') {
        if (mapped.isNotEmpty &&
            operation.deviceTime.isBefore(mapped.last.deviceTime)) {
          throw invalidProductionResponse;
        }
        predecessor = operation.action.resultStatus;
      }
      mapped.add(operation);
    }
    operations = List.unmodifiable(mapped);

    requiresEffectiveReconciliation = operations.any(
      (operation) => operation.hasEffectiveApplication,
    );

    if (json.containsKey('requires_effective_reconciliation') &&
        json['requires_effective_reconciliation'] !=
            requiresEffectiveReconciliation) {
      throw invalidProductionResponse;
    }

    for (final operation in operations) {
      if (!operation.hasEffectiveApplication) continue;

      final receipt = operation.effectiveReceipt!;

      final data = productionObject(
        productionObject(receipt['response'])['data'],
      );

      final central = productionObject(data['production']);

      if (data['client_batch_uuid'] != clientBatchUuid ||
          central['id'] != production?.id ||
          central['batch_code'] != production?.batchCode) {
        throw invalidProductionResponse;
      }
    }

    final creation = operations.firstOrNull?.payload;
    final summary = json['creation_payload'];
    if (creation == null
        ? summary != null
        : !mapEquals(creation, productionObject(summary))) {
      throw invalidProductionResponse;
    }
    if (production case final central?) {
      if (creation == null ||
          central.feedId != creation['feed_id'] ||
          central.formulaId != creation['formula_id'] ||
          central.revision != creation['formula_version'] ||
          central.batchDate != creation['batch_date'] ||
          central.planned != _input(creation['target_quantity'])) {
        throw invalidProductionResponse;
      }
    }
    final last = operations.lastOrNull;
    final conflict = json['conflict'];
    if (last?.status == 'conflict') {
      final detail = productionObject(conflict);
      if (status != 'conflict' ||
          detail['operation_uuid'] != last!.uuid ||
          detail['sequence_number'] != last.sequence ||
          detail['action'] != last.action.apiValue ||
          detail['code'] != last.conflictCode) {
        throw invalidProductionResponse;
      }
      conflictMessage = productionText(detail['message']);
    } else {
      if (conflict != null ||
          status != (production == null ? 'pending' : 'applied')) {
        throw invalidProductionResponse;
      }
      conflictMessage = null;
    }
  }

  late final String clientBatchUuid;
  late final DateTime createdAt;
  late final DateTime updatedAt;
  late final int lastApplied;
  late final MobileProductionServerRecord? production;
  late final List<MobileProductionHistoryOperation> operations;
  late final String? conflictMessage;
  late final bool requiresEffectiveReconciliation;

  bool matchesLocal(
    MobileProductionBatch batch,
    List<MobileProductionOperation> local,
  ) {
    if (clientBatchUuid != batch.clientBatchUuid ||
        (batch.serverProductionId != null &&
            production?.id != batch.serverProductionId)) {
      return false;
    }
    for (final remote in operations) {
      final operation = local
          .where((item) => item.sequenceNumber == remote.sequence)
          .firstOrNull;

      if (operation != null) {
        final localReceipt = operation.effectiveReview?.effectiveReceipt;

        if (remote.hasEffectiveApplication || localReceipt != null) {
          if (!remote.hasEffectiveApplication ||
              localReceipt == null ||
              remote.resolutionUuid != localReceipt.resolutionUuid ||
              !sameReviewJson(
                remote.effectiveReceipt,
                operation.effectiveReview!.toJson()['data']
                        is Map<String, Object?>
                    ? (operation.effectiveReview!.toJson()['data']
                          as Map<String, Object?>)['effective_receipt']
                    : null,
              )) {
            return false;
          }
        }
      }

      if (operation != null &&
          (operation.operationUuid != remote.uuid ||
              operation.action != remote.action ||
              operation.deviceTimestamp != remote.originalTime ||
              !mapEquals(operation.immutablePayload, remote.payload))) {
        return false;
      }
    }
    return true;
  }
}

class MobileProductionHistoryOperation {
  MobileProductionHistoryOperation.parse(ProductionJson json) {
    uuid = productionUuid(json['operation_uuid']);
    sequence = productionId(json['sequence_number']);
    action = MobileProductionAction.parse(json['action']);
    originalTime = productionText(json['device_recorded_at']);
    deviceTime = productionTime(originalTime);
    serverReceived = productionTime(json['server_received_at']);
    status = productionText(json['status']);
    final code = json['conflict_code'];
    conflictCode = code == null ? null : productionText(code);

    originalStatus = json.containsKey('original_status')
        ? productionText(json['original_status'])
        : status;

    originalConflictCode = json.containsKey('original_conflict_code')
        ? json['original_conflict_code'] == null
              ? null
              : productionText(json['original_conflict_code'])
        : conflictCode;

    effectiveReceipt = json['effective_receipt'] == null
        ? null
        : Map<String, Object?>.unmodifiable(
            productionObject(json['effective_receipt']),
          );

    if (!const {'pending', 'applied', 'conflict'}.contains(originalStatus)) {
      throw invalidProductionResponse;
    }

    if (effectiveReceipt != null) {
      final receipt = effectiveReceipt!;

      if (status != 'applied' ||
          originalStatus != 'conflict' ||
          originalConflictCode != 'insufficient_raw_material_stock' ||
          json['original_applied_at'] != null ||
          sequence != 1 ||
          action != MobileProductionAction.create ||
          receipt['response_status'] != 201 ||
          productionId(receipt['revision']) < 2) {
        throw invalidProductionResponse;
      }

      resolutionUuid = productionUuid(receipt['resolution_uuid']);
    } else {
      if (status != originalStatus || originalConflictCode != conflictCode) {
        throw invalidProductionResponse;
      }

      resolutionUuid = null;
    }

    final raw = json['payload'];
    payload = Map.unmodifiable(
      raw is List && raw.isEmpty
          ? const <String, Object?>{}
          : productionObject(raw),
    );
    appliedAt = json['applied_at'] == null
        ? null
        : productionTime(json['applied_at']);
    if (!['pending', 'applied', 'conflict'].contains(status) ||
        (status == 'applied') != (appliedAt != null) ||
        (status == 'conflict') != (conflictCode != null) ||
        (appliedAt != null && appliedAt!.isBefore(serverReceived))) {
      throw invalidProductionResponse;
    }

    if (effectiveReceipt != null) {
      final receipt = effectiveReceipt!;

      final response = productionObject(receipt['response']);

      final data = productionObject(response['data']);

      final effectiveTime = productionTime(receipt['applied_at']);

      if (response['success'] != true ||
          data['operation_uuid'] != uuid ||
          data['sequence_number'] != sequence ||
          data['action'] != action.apiValue ||
          data['sync_status'] != 'applied' ||
          data['next_sequence'] != sequence + 1 ||
          data['device_recorded_at'] != originalTime ||
          productionTime(data['server_applied_at']) != effectiveTime ||
          appliedAt != effectiveTime) {
        throw invalidProductionResponse;
      }

      productionUuid(data['client_batch_uuid']);

      final central = MobileProductionServerRecord.fromJson(
        productionObject(data['production']),
      );

      if (central.status != MobileProductionStatus.pending ||
          central.feedId != payload['feed_id'] ||
          central.formulaId != payload['formula_id'] ||
          central.revision != payload['formula_version'] ||
          central.batchDate != payload['batch_date'] ||
          central.planned != _input(payload['target_quantity'])) {
        throw invalidProductionResponse;
      }
    }

    final remarks = payload['remarks'];
    if (remarks != null &&
        (remarks is! String ||
            remarks.runes.length > maxMobileProductionTextLength)) {
      throw invalidProductionResponse;
    }
    switch (action) {
      case MobileProductionAction.create:
        productionId(payload['feed_id']);
        productionId(payload['formula_id']);
        parseProductionDate(productionText(payload['batch_date']));
        if (!isMobileProductionRevision(
              productionText(payload['formula_version']),
            ) ||
            _input(payload['target_quantity']) <= 0 ||
            payload.keys.any(
              (key) => ![
                'feed_id',
                'formula_id',
                'formula_version',
                'batch_date',
                'target_quantity',
                'remarks',
              ].contains(key),
            )) {
          throw invalidProductionResponse;
        }
      case MobileProductionAction.complete:
        _input(payload['actual_output_kg']);
        if (payload.keys.any(
          (key) => !['actual_output_kg', 'remarks'].contains(key),
        )) {
          throw invalidProductionResponse;
        }
      case MobileProductionAction.cancel:
        if (payload.length != 1 ||
            productionText(payload['reason']).runes.length >
                maxMobileProductionTextLength) {
          throw invalidProductionResponse;
        }
      case MobileProductionAction.start || MobileProductionAction.finish:
        if (payload.isNotEmpty) throw invalidProductionResponse;
    }
  }

  late final String uuid;
  late final int sequence;
  late final MobileProductionAction action;
  late final String originalTime;
  late final DateTime deviceTime;
  late final DateTime serverReceived;
  late final DateTime? appliedAt;
  late final String status;

  late final String? conflictCode;
  late final String originalStatus;
  late final String? originalConflictCode;
  late final ProductionJson? effectiveReceipt;
  late final String? resolutionUuid;
  late final ProductionJson payload;

  bool get hasEffectiveApplication =>
      effectiveReceipt != null && resolutionUuid != null;
}

int _input(Object? value) {
  final text = value is int ? value.toString() : productionText(value);
  final grams = parseProductionKg(text);
  if (grams == null) throw invalidProductionResponse;
  return grams;
}

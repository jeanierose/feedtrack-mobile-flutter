import 'package:flutter/foundation.dart';

import 'mobile_production_operation.dart';
import 'mobile_production_status.dart';
import 'mobile_production_timestamp.dart';
import 'production_quantities.dart';

typedef ProductionJson = Map<String, Object?>;

const invalidProductionResponse = FormatException(
  'Invalid production API response.',
);

ProductionJson productionObject(Object? value) {
  if (value is! Map<String, Object?>) throw invalidProductionResponse;
  return value;
}

String productionText(Object? value) {
  if (value is! String || value.trim().isEmpty) throw invalidProductionResponse;
  return value;
}

int productionId(Object? value) {
  if (value is! int || value < 1 || value > 9007199254740991) {
    throw invalidProductionResponse;
  }
  return value;
}

DateTime productionTime(Object? value) =>
    parseProductionDeviceTimestamp(productionText(value));

int productionWeight(Object? value, {bool signed = false}) {
  if (value is! String || !RegExp(r'^-?\d+\.\d{2,3}$').hasMatch(value)) {
    throw invalidProductionResponse;
  }
  final negative = value.startsWith('-');
  final grams = parseProductionKg(negative ? value.substring(1) : value);
  if (grams == null || (negative && (!signed || grams == 0))) {
    throw invalidProductionResponse;
  }
  return negative ? -grams : grams;
}

String productionUuid(Object? value) {
  if (value is! String || !isMobileProductionUuid(value)) {
    throw invalidProductionResponse;
  }
  return value;
}

class MobileProductionServerRecord {
  MobileProductionServerRecord.fromJson(ProductionJson data) {
    id = productionId(data['id']);
    batchCode = productionText(data['batch_code']);
    feedId = productionId(data['feed_id']);
    formulaId = productionId(data['formula_id']);
    batchDate = productionText(data['batch_date']);
    parseProductionDate(batchDate);
    status = MobileProductionStatus.parse(data['status']);
    planned = productionWeight(data['target_quantity']);
    formulated = productionWeight(data['formulated_input_kg']);
    final formulation = productionObject(data['formulation_snapshot']);
    revision = productionText(formulation['formula_revision']);
    feedName = productionText(formulation['feed_name']);
    productionText(formulation['formula_name']);
    productionId(formulation['formula_version']);
    final ingredients = formulation['ingredients'];
    if (!isMobileProductionRevision(revision) ||
        planned <= 0 ||
        formulated <= 0 ||
        formulation['feed_id'] != feedId ||
        formulation['formula_id'] != formulaId ||
        formulation['reservation_created'] != true ||
        formulation['base_unit'] != 'kg' ||
        productionWeight(formulation['base_quantity']) <= 0 ||
        productionWeight(formulation['planned_quantity']) != planned ||
        productionWeight(formulation['total_input_kg']) != formulated ||
        ingredients is! List ||
        ingredients.isEmpty) {
      throw invalidProductionResponse;
    }
    final quantities = <int, int>{};
    for (final value in ingredients) {
      final ingredient = productionObject(value);
      final material = productionId(ingredient['raw_material_id']);
      productionText(ingredient['material_name']);
      if (ingredient['unit'] != 'kg' ||
          quantities.containsKey(material) ||
          productionWeight(ingredient['formula_quantity']) <= 0) {
        throw invalidProductionResponse;
      }
      quantities[material] = productionWeight(ingredient['required_quantity']);
    }
    if (quantities.values.fold<int>(0, (sum, value) => sum + value) !=
        formulated) {
      throw invalidProductionResponse;
    }
    requirements = Map.unmodifiable(quantities);
    final completed = status == MobileProductionStatus.completed;
    final cancelled = status == MobileProductionStatus.cancelled;
    final started =
        completed ||
        status == MobileProductionStatus.inProgress ||
        status == MobileProductionStatus.awaitingResults;
    DateTime? timestamp(String key, bool expected) {
      if (!data.containsKey(key)) throw invalidProductionResponse;
      return expected
          ? productionTime(data[key])
          : data[key] == null
          ? null
          : throw invalidProductionResponse;
    }

    final start = timestamp('started_at', started);
    final finish = timestamp(
      'production_ended_at',
      completed || status == MobileProductionStatus.awaitingResults,
    );
    final end = timestamp('completed_at', completed);
    timestamp('cancelled_at', cancelled);
    timestamp('materials_deducted_at', started);
    timestamp('finished_stock_posted_at', completed);
    if ((finish != null && finish.isBefore(start!)) ||
        (end != null && end.isBefore(finish!)) ||
        (data['remarks'] != null && data['remarks'] is! String)) {
      throw invalidProductionResponse;
    }
    cancellationReason = cancelled
        ? productionText(data['cancellation_reason'])
        : null;
    if (!cancelled && data['cancellation_reason'] != null) {
      throw invalidProductionResponse;
    }
    if (completed) {
      output = productionWeight(data['total_weight']);
      final difference = productionWeight(
        data['production_difference_kg'],
        signed: true,
      );
      final sacks = productionWeight(data['sacks']);
      if (difference != formulated - output! || sacks != output! ~/ 500 * 10) {
        throw invalidProductionResponse;
      }
    } else {
      if ([
        'total_weight',
        'production_difference_kg',
        'sacks',
      ].any((field) => !data.containsKey(field) || data[field] != null)) {
        throw invalidProductionResponse;
      }
      output = null;
    }
  }

  late final int id;
  late final String batchCode;
  late final int feedId;
  late final String feedName;
  late final int formulaId;
  late final String revision;
  late final String batchDate;
  late final MobileProductionStatus status;
  late final int planned;
  late final int formulated;
  late final int? output;
  late final String? cancellationReason;
  late final Map<int, int> requirements;

  void verifyCreation(MobileProductionOperation operation) {
    final payload = operation.immutablePayload;
    final evidence = operation.localEvidence;
    if (feedId != payload['feed_id'] ||
        formulaId != payload['formula_id'] ||
        revision != payload['formula_version'] ||
        batchDate != payload['batch_date'] ||
        planned !=
            parseProductionKg(productionText(payload['target_quantity'])) ||
        (evidence != null && !mapEquals(requirements, evidence.requirements))) {
      throw invalidProductionResponse;
    }
  }
}

class MobileProductionSyncResponse {
  MobileProductionSyncResponse.parse(
    Object? body,
    MobileProductionOperation operation, {
    required this.replayed,
    MobileProductionOperation? creation,
    int? expectedProductionId,
    String? expectedBatchCode,
  }) : envelope = productionObject(body) {
    final data = productionObject(envelope['data']);
    if (envelope['success'] != true ||
        !_matches(data, operation) ||
        data['sync_status'] != 'applied' ||
        data['next_sequence'] is! int ||
        data['next_sequence'] != operation.sequenceNumber + 1 ||
        data['device_recorded_at'] != operation.deviceTimestamp) {
      throw invalidProductionResponse;
    }
    appliedAt = productionTime(data['server_applied_at']);
    production = MobileProductionServerRecord.fromJson(
      productionObject(data['production']),
    );
    if (production.status != operation.action.resultStatus ||
        (expectedProductionId != null &&
            production.id != expectedProductionId) ||
        (expectedBatchCode != null &&
            production.batchCode != expectedBatchCode) ||
        (operation.action == MobileProductionAction.complete &&
            production.output !=
                parseProductionKg(
                  productionText(
                    operation.immutablePayload['actual_output_kg'],
                  ),
                )) ||
        (operation.action == MobileProductionAction.cancel &&
            production.cancellationReason !=
                operation.immutablePayload['reason'])) {
      throw invalidProductionResponse;
    }
    final original = operation.action == MobileProductionAction.create
        ? operation
        : creation;
    if (original != null) production.verifyCreation(original);
  }

  final ProductionJson envelope;
  final bool replayed;
  late final DateTime appliedAt;
  late final MobileProductionServerRecord production;
}

bool _matches(ProductionJson data, MobileProductionOperation operation) =>
    data['client_batch_uuid'] == operation.clientBatchUuid &&
    data['operation_uuid'] == operation.operationUuid &&
    data['sequence_number'] is int &&
    data['sequence_number'] == operation.sequenceNumber &&
    data['action'] == operation.action.apiValue;

enum MobileProductionFailureKind {
  uncertain,
  throttled,
  authorization,
  ordering,
  review,
}

class MobileProductionSyncFailure implements Exception {
  const MobileProductionSyncFailure(
    this.kind,
    this.code,
    this.message, {
    this.retryAfter,
    this.envelope,
  });

  final MobileProductionFailureKind kind;
  final String code;
  final String message;
  final Duration? retryAfter;
  final ProductionJson? envelope;

  factory MobileProductionSyncFailure.conflict(
    Object? body,
    MobileProductionOperation operation,
  ) {
    final root = productionObject(body);
    if (root['success'] != false) throw invalidProductionResponse;
    final code = productionText(root['code']);
    final message = productionText(root['message']);
    final raw = root['data'];
    final ProductionJson data = raw is List && raw.isEmpty
        ? const {}
        : productionObject(raw);

    final kind = switch (code) {
      'missing_predecessor' => MobileProductionFailureKind.ordering,
      'sequence_already_used' ||
      'batch_requires_review' ||
      'idempotency_mismatch' ||
      'lifecycle_validation_failed' ||
      'insufficient_raw_material_stock' ||
      'required_record_unavailable' => MobileProductionFailureKind.review,
      _ => throw invalidProductionResponse,
    };

    final recorded =
        code == 'lifecycle_validation_failed' ||
        code == 'insufficient_raw_material_stock' ||
        code == 'required_record_unavailable';
    if (recorded ||
        [
          'client_batch_uuid',
          'operation_uuid',
          'sequence_number',
          'action',
          'sync_status',
          'next_sequence',
        ].any(data.containsKey)) {
      if (!_matches(data, operation) ||
          data['sync_status'] != 'conflict' ||
          data['next_sequence'] is! int ||
          data['next_sequence'] != operation.sequenceNumber) {
        throw invalidProductionResponse;
      }
    }
    if (data.containsKey('expected_sequence') &&
        (data['expected_sequence'] is! int ||
            productionId(data['expected_sequence']) >
                maxMobileProductionSequence + 1)) {
      throw invalidProductionResponse;
    }
    if ((code == 'missing_predecessor' &&
            !data.containsKey('expected_sequence')) ||
        (data.containsKey('received_sequence') &&
            (data['received_sequence'] is! int ||
                data['received_sequence'] != operation.sequenceNumber))) {
      throw invalidProductionResponse;
    }
    final errors = root['errors'];
    if (errors != null && !(errors is List && errors.isEmpty)) {
      for (final entry in productionObject(errors).entries) {
        final values = entry.value;
        if (entry.key.isEmpty || values is! List || values.isEmpty) {
          throw invalidProductionResponse;
        }
        for (final value in values) {
          productionText(value);
        }
      }
    }
    return MobileProductionSyncFailure(kind, code, message, envelope: root);
  }
}

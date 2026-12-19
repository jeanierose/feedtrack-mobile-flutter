import 'mobile_production_status.dart';
import 'mobile_production_timestamp.dart';
import 'production_quantities.dart';

typedef _Json = Map<String, Object?>;

const maxInventorySnapshotBatches = 80;

Never _invalid() =>
    throw const FormatException('Invalid production inventory snapshot.');

_Json _object(Object? value) => value is _Json ? value : _invalid();
List<Object?> _list(Object? value) =>
    value is List<Object?> ? value : _invalid();
int _positive(Object? value) =>
    value is int && value > 0 && value <= 9007199254740991 ? value : _invalid();
String _uuid(Object? value) =>
    value is String && isMobileProductionUuid(value) ? value : _invalid();

int _stock(Object? value, {bool signed = false}) {
  if (value is! String ||
      !RegExp(r'^-?(?:0|[1-9][0-9]*)\.[0-9]{3}$').hasMatch(value)) {
    return _invalid();
  }
  final negative = value.startsWith('-');
  if (negative && !signed) return _invalid();
  final grams = parseProductionKg(negative ? value.substring(1) : value);
  return grams == null ? _invalid() : (negative ? -grams : grams);
}

class ProductionInventoryRow {
  ProductionInventoryRow._(_Json data)
    : id = _positive(data['inventory_id']),
      rawMaterialId = data['raw_material_id'] == null
          ? null
          : _positive(data['raw_material_id']),
      feedId = data['feed_id'] == null ? null : _positive(data['feed_id']),
      unit = data['unit'] is String ? data['unit']! as String : _invalid(),
      physical = _stock(data['physical_stock']),
      reserved = _stock(data['reserved_stock']),
      available = _stock(data['available_stock'], signed: true) {
    if (unit.trim().isEmpty ||
        available != physical - reserved ||
        (data['item_type'] == 'raw_material'
            ? rawMaterialId == null || feedId != null
            : data['item_type'] != 'feed_product' ||
                  feedId == null ||
                  rawMaterialId != null)) {
      _invalid();
    }
  }

  final int id;
  final int? rawMaterialId;
  final int? feedId;
  final String unit;
  final int physical;
  final int reserved;
  final int available;

  bool get supportsKg =>
      const {'kg', 'kilogram', 'kilograms'}.contains(unit.trim().toLowerCase());

  _Json _toJson() => {
    'inventory_id': id,
    'item_type': rawMaterialId == null ? 'feed_product' : 'raw_material',
    'raw_material_id': rawMaterialId,
    'feed_id': feedId,
    'unit': unit,
    'physical_stock': formatProductionKg(physical),
    'reserved_stock': formatProductionKg(reserved),
    'available_stock': formatProductionKg(available),
  };
}

class ProductionInventoryReceipt {
  ProductionInventoryReceipt._(_Json row)
    : uuid = _uuid(row['operation_uuid']),
      sequence = _positive(row['sequence_number']),
      action = MobileProductionAction.parse(row['action']),
      status = row['status'] is String ? row['status']! as String : _invalid(),
      originalStatus = row.containsKey('original_status')
          ? row['original_status'] is String
                ? row['original_status']! as String
                : _invalid()
          : row['status'] is String
          ? row['status']! as String
          : _invalid(),
      resolutionUuid = row['resolution_uuid'] == null
          ? null
          : _uuid(row['resolution_uuid']) {
    const validStatuses = {'applied', 'conflict', 'pending'};

    if (sequence > 4 ||
        !validStatuses.contains(status) ||
        !validStatuses.contains(originalStatus)) {
      _invalid();
    }

    if (resolutionUuid != null) {
      if (status != 'applied' ||
          originalStatus != 'conflict' ||
          sequence != 1 ||
          action != MobileProductionAction.create) {
        _invalid();
      }
    } else if (status != originalStatus) {
      _invalid();
    }
  }

  final String uuid;
  final int sequence;
  final MobileProductionAction action;
  final String status;
  final String originalStatus;
  final String? resolutionUuid;

  bool get hasEffectiveApplication =>
      status == 'applied' &&
      originalStatus == 'conflict' &&
      resolutionUuid != null;

  _Json _toJson() => {
    'operation_uuid': uuid,
    'sequence_number': sequence,
    'action': action.apiValue,
    'status': status,
    'original_status': originalStatus,
    'resolution_uuid': resolutionUuid,
  };
}

class ProductionInventoryBatchEvidence {
  ProductionInventoryBatchEvidence._(_Json data)
    : uuid = _uuid(data['client_batch_uuid']),
      productionId = data['production_id'] == null
          ? null
          : _positive(data['production_id']),
      lastAppliedSequence = data['last_applied_sequence'] is int
          ? data['last_applied_sequence']! as int
          : _invalid(),
      receipts = Map.unmodifiable({
        for (final entry in _list(
          data['operations'],
        ).map((row) => ProductionInventoryReceipt._(_object(row))))
          entry.sequence: entry,
      }) {
    if (lastAppliedSequence < 0 ||
        lastAppliedSequence > 4 ||
        (productionId == null) != (lastAppliedSequence == 0) ||
        receipts.length != _list(data['operations']).length) {
      _invalid();
    }
    MobileProductionStatus? status;
    for (var index = 1; index <= lastAppliedSequence; index++) {
      final receipt = receipts[index];
      if (receipt == null ||
          receipt.status != 'applied' ||
          receipt.action.previousStatus != status) {
        _invalid();
      }
      status = receipt.action.resultStatus;
    }
    if (receipts.values.any(
      (item) =>
          item.uuid == uuid ||
          item.sequence > lastAppliedSequence &&
              (item.status == 'applied' ||
                  item.sequence != lastAppliedSequence + 1),
    )) {
      _invalid();
    }
  }

  final String uuid;
  final int? productionId;
  final int lastAppliedSequence;
  final Map<int, ProductionInventoryReceipt> receipts;

  _Json _toJson() => {
    'client_batch_uuid': uuid,
    'production_id': productionId,
    'last_applied_sequence': lastAppliedSequence,
    'operations': receipts.values.map((entry) => entry._toJson()).toList(),
  };
}

class ProductionInventorySnapshot {
  ProductionInventorySnapshot._(
    _Json data, {
    required this.scope,
    required int userId,
    required this.downloadedAt,
    required Iterable<String> legacyReceipts,
  }) : id = _uuid(data['snapshot_id']),
       serverTime = parseProductionDeviceTimestamp(
         data['server_time'] is String
             ? (data['server_time']! as String).replaceFirst(
                 RegExp(r'Z$'),
                 '+00:00',
               )
             : _invalid(),
       ),
       ownerId = _positive(data['user_id']),
       legacyReceipts = Set.unmodifiable(legacyReceipts),
       rows = List.unmodifiable(
         _list(data['inventory'])
             .map((row) => ProductionInventoryRow._(_object(row))),
       ),
       complete = _object(data['reconciliation'])['complete'] == true,
       coveredBatches = Set.unmodifiable(
         _list(_object(data['reconciliation'])['covered_batches']).map(_uuid),
       ),
       batches = Map.unmodifiable({
         for (final evidence in _list(
           _object(data['reconciliation'])['batches'],
         ).map((entry) => ProductionInventoryBatchEvidence._(_object(entry))))
           evidence.uuid: evidence,
       }) {
    final reconciliation = _object(data['reconciliation']);
    if (data['version'] != 1 ||
        scope.trim().isEmpty ||
        ownerId != userId ||
        !scope.endsWith('/production_staff/$userId') ||
        reconciliation['complete'] is! bool ||
        coveredBatches.length > maxInventorySnapshotBatches ||
        coveredBatches.length !=
            _list(reconciliation['covered_batches']).length ||
        batches.length != _list(reconciliation['batches']).length ||
        !coveredBatches.containsAll(batches.keys) ||
        rows.map((row) => row.id).toSet().length != rows.length ||
        rows.map((row) => (row.rawMaterialId, row.feedId)).toSet().length !=
            rows.length) {
      _invalid();
    }
    final receiptIds = <String>{};
    for (final batch in batches.values) {
      if (batch.receipts.values.any((op) => !receiptIds.add(op.uuid))) {
        _invalid();
      }
    }
  }

  factory ProductionInventorySnapshot.fromServer(
    Object? body, {
    required String scope,
    required int userId,
    required DateTime downloadedAt,
    Iterable<String> legacyReceipts = const [],
  }) {
    final envelope = _object(body);
    if (envelope['success'] != true) _invalid();
    return ProductionInventorySnapshot._(
      _object(envelope['data']),
      scope: scope,
      userId: userId,
      downloadedAt: downloadedAt,
      legacyReceipts: legacyReceipts,
    );
  }

  factory ProductionInventorySnapshot.fromStorage(
    Map<String, Object?> row, {
    required String scope,
    required int userId,
  }) {
    final date = row['downloaded_at'];
    if (row['scope'] != scope ||
        row['storage_version'] != 1 ||
        date is! String) {
      _invalid();
    }
    final time = DateTime.tryParse(date);
    if (time == null || !time.isUtc || time.toIso8601String() != date) {
      _invalid();
    }
    return ProductionInventorySnapshot._(
      _object(row['data']),
      scope: scope,
      userId: userId,
      downloadedAt: time,
      legacyReceipts: _list(row['legacy_receipts']).map(
        (value) => value is String && value.isNotEmpty ? value : _invalid(),
      ),
    );
  }

  final String id;
  final String scope;
  final int ownerId;
  final DateTime serverTime;
  final DateTime downloadedAt;
  final List<ProductionInventoryRow> rows;
  final bool complete;
  final Set<String> coveredBatches;
  final Map<String, ProductionInventoryBatchEvidence> batches;
  final Set<String> legacyReceipts;

  Map<String, Object?> toStorage() => {
    'storage_version': 1,
    'scope': scope,
    'downloaded_at': downloadedAt.toUtc().toIso8601String(),
    'legacy_receipts': legacyReceipts.toList()..sort(),
    'data': {
      'version': 1,
      'snapshot_id': id,
      'server_time': formatProductionDeviceTimestamp(serverTime),
      'user_id': ownerId,
      'inventory': rows.map((row) => row._toJson()).toList(),
      'reconciliation': {
        'complete': complete,
        'covered_batches': coveredBatches.toList(),
        'batches': batches.values.map((entry) => entry._toJson()).toList(),
      },
    },
  };
}

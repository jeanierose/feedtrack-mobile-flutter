import '../models/mobile_production_operation.dart';
import '../models/mobile_production_status.dart';
import '../models/production_inventory_snapshot.dart';
import '../models/production_quantities.dart';
import '../models/provisional_inventory.dart';
import '../offline/mobile_production_store.dart';
import '../offline/offline_operation.dart';
import '../offline/offline_store.dart';
import '../offline/production_inventory_snapshot_store.dart';

class ProvisionalInventoryService {
  const ProvisionalInventoryService({
    required this.journal,
    required this.snapshots,
  });

  final MobileProductionStore journal;
  final ProductionInventorySnapshotStore snapshots;

  Future<Map<String, Json?>> legacyRows(
    ProductionInventoryAccount account,
  ) async {
    snapshots.ensureCurrent(account);
    final rows = await snapshots.reads.store.storage.keyedRows(
      OfflineTable.operations,
      account.scope,
    );
    snapshots.ensureCurrent(account);
    return rows;
  }

  Future<ProvisionalInventoryProjection> recover(
    ProductionInventoryAccount account,
  ) async {
    final snapshot = await snapshots.read(account);
    final recovered = await journal.recover();
    final legacy = await legacyRows(account);
    snapshots.ensureCurrent(account);
    return project(snapshot: snapshot, recovered: recovered, legacy: legacy);
  }

  /// Only receipts already observed before the read request can witness
  /// inclusion in the resulting writer-side snapshot.
  static Set<String> observedLegacyReceipts(Map<String, Json?> rows) => {
    for (final row in rows.entries)
      if (_legacyOperation(row) case final operation?)
        ?_legacyReceipt(operation),
  };

  static ProvisionalInventoryProjection project({
    required ProductionInventorySnapshot? snapshot,
    required MobileProductionRecovery recovered,
    Map<String, Json?> legacy = const {},
  }) {
    final materials = <int, _Material>{
      for (final row in snapshot?.rows ?? const <ProductionInventoryRow>[])
        ?row.rawMaterialId: _Material(row),
    };
    _Material material(int id) =>
        materials.putIfAbsent(id, () => _Material(null));
    final evidence = <String, InventoryInclusion>{};
    final receiptIds = {
      for (final batch
          in snapshot?.batches.values ??
              const <ProductionInventoryBatchEvidence>[])
        for (final receipt in batch.receipts.values) receipt.uuid,
    };
    final unresolved = <String>{};
    final output = <int, int>{};
    final overflowedFeeds = <int>{};
    var blocked = snapshot?.complete != true || recovered.issues.isNotEmpty;
    var unresolvedLegacy = 0;

    bool recordOutput(int feed, int amount) {
      if (overflowedFeeds.contains(feed)) return false;
      final total = (output[feed] ?? 0) + amount;
      if (total > maxProductionMilliKg) {
        overflowedFeeds.add(feed);
        output.remove(feed);
        return false;
      }
      output[feed] = total;
      return true;
    }

    for (final batch in recovered.operationsByBatch.entries) {
      final operations = batch.value;
      if (operations.isEmpty ||
          snapshot != null && operations.first.accountScope != snapshot.scope) {
        blocked = true;
        continue;
      }
      final formulation = operations.first.localEvidence!;
      final requirements = formulation.requirements;
      final server = snapshot?.batches[batch.key];
      var chainKnown =
          server == null ||
          server.lastAppliedSequence <= operations.last.sequenceNumber;
      var createIncluded = false;

      final effectiveCreation =
          operations.first.effectiveReview?.effectiveReceipt;

      if (effectiveCreation != null) {
        final creationReceipt = server?.receipts[1];

        final verifiedSnapshot =
            snapshot != null &&
            snapshot.complete &&
            snapshot.coveredBatches.contains(batch.key) &&
            !snapshot.serverTime.isBefore(effectiveCreation.appliedAt) &&
            server != null &&
            server.productionId == effectiveCreation.productionId &&
            server.lastAppliedSequence >= 1 &&
            creationReceipt != null &&
            creationReceipt.uuid == operations.first.operationUuid &&
            creationReceipt.action == MobileProductionAction.create &&
            creationReceipt.status == 'applied' &&
            creationReceipt.hasEffectiveApplication &&
            creationReceipt.resolutionUuid == effectiveCreation.resolutionUuid;

        if (!verifiedSnapshot) {
          chainKnown = false;
        }
      }

      for (final op in operations) {
        final inclusion = chainKnown
            ? _inclusion(server, receiptIds, op)
            : InventoryInclusion.unknown;
        evidence[op.operationUuid] = inclusion;
        if (inclusion == InventoryInclusion.unknown) {
          chainKnown = false;
          unresolved.add(batch.key);
          if (_changesMaterials(op.action)) {
            for (final id in requirements.keys) {
              material(id).unresolved = true;
            }
          }
          continue;
        }
        if (op.action == MobileProductionAction.create) {
          createIncluded = inclusion == InventoryInclusion.included;
          if (createIncluded && server?.lastAppliedSequence == 1) {
            for (final entry in requirements.entries) {
              material(entry.key).centralClaim(entry.value);
            }
          }
        }
        if (inclusion == InventoryInclusion.included) continue;
        for (final entry in requirements.entries) {
          if (_changesMaterials(op.action)) {
            material(entry.key).record(
              op.action,
              entry.value,
              centralReservation: createIncluded,
            );
          }
        }
        if (op.action == MobileProductionAction.complete &&
            !recordOutput(
              formulation.feedId,
              parseProductionKg(
                op.immutablePayload['actual_output_kg']! as String,
              )!,
            )) {
          unresolved.add(batch.key);
        }
      }
    }

    for (final row in legacy.entries) {
      final kind = row.value?['kind'];
      if (OfflineKind.values.any(
        (item) => item != OfflineKind.batch && item.name == kind,
      )) {
        continue;
      }
      final op = _legacyOperation(row);
      final receipt = op == null ? null : _legacyReceipt(op);
      if (receipt != null &&
          snapshot?.legacyReceipts.contains(receipt) == true) {
        continue;
      }
      final usage = op != null && op.supported && op.priorPayloads.isEmpty
          ? _legacyUsage(op.payload)
          : null;
      if (usage == null) {
        blocked = true;
        unresolvedLegacy++;
        continue;
      }
      if (op!.status != OfflineStatus.pending ||
          op.attempts != 0 ||
          op.lastAttempt != null) {
        unresolvedLegacy++;
        for (final id in usage.keys) {
          material(id).unresolved = true;
        }
        continue;
      }
      for (final entry in usage.entries) {
        material(entry.key).legacyDeduction(entry.value);
      }
      final feed = op.payload['feed_id'];
      final amount = _quantity(op.payload['actual_output_kg']);
      if (feed is int && feed > 0 && amount != null) recordOutput(feed, amount);
    }

    return ProvisionalInventoryProjection(
      snapshot: snapshot,
      materials: materials.map((id, value) => MapEntry(id, value.finish())),
      operationEvidence: evidence,
      provisionalFinishedByFeed: output,
      unresolvedBatches: unresolved,
      globallyBlocked: blocked,
      unresolvedLegacyCount: unresolvedLegacy,
    );
  }

  static InventoryInclusion _inclusion(
    ProductionInventoryBatchEvidence? batch,
    Set<String> receiptIds,
    MobileProductionOperation operation,
  ) {
    final row = batch?.receipts[operation.sequenceNumber];
    if (row != null) {
      if (row.hasEffectiveApplication) {
        final effective = operation.effectiveReview?.effectiveReceipt;

        if (effective == null ||
            row.resolutionUuid != effective.resolutionUuid ||
            batch?.productionId != effective.productionId) {
          return InventoryInclusion.unknown;
        }
      }

      if (operation.hasEffectiveApplication && !row.hasEffectiveApplication) {
        return InventoryInclusion.unknown;
      }

      return row.uuid == operation.operationUuid &&
              row.action == operation.action &&
              row.status == 'applied'
          ? InventoryInclusion.included
          : InventoryInclusion.unknown;
    }
    if (receiptIds.contains(operation.operationUuid)) {
      return InventoryInclusion.unknown;
    }
    // A recorded attempt can still be in flight. An absent receipt, even
    // with explicit coverage, cannot prove that it won't commit afterwards.
    return operation.syncStatus == MobileProductionOperationStatus.pending &&
            operation.delivery.attempts == 0 &&
            operation.delivery.lastAttempt == null
        ? InventoryInclusion.notIncluded
        : InventoryInclusion.unknown;
  }

  static bool _changesMaterials(MobileProductionAction action) =>
      action == MobileProductionAction.create ||
      action == MobileProductionAction.start ||
      action == MobileProductionAction.cancel;

  static OfflineOperation? _legacyOperation(MapEntry<String, Json?> row) {
    if (row.value?['kind'] != OfflineKind.batch.name) return null;
    try {
      final operation = OfflineOperation.fromJson(row.value!);
      return operation.id == row.key ? operation : null;
    } catch (_) {
      return null;
    }
  }

  static String? _legacyReceipt(OfflineOperation entry) =>
      entry.supported &&
          entry.status == OfflineStatus.synced &&
          (entry.serverId ?? 0) > 0
      ? '${entry.id}:${entry.serverId}'
      : null;

  static int? _quantity(Object? value) =>
      value is String ? parseProductionKg(value) : null;

  static Map<int, int>? _legacyUsage(Json payload) {
    final rows = payload['ingredients'];
    if (rows is! List || rows.isEmpty) return null;
    final usage = <int, int>{};
    for (final row in rows) {
      if (row is! Map) return null;
      final id = row['raw_material_id'];
      final quantity = _quantity(row['actual_quantity_kg']);
      if (id is! int || id <= 0 || quantity == null || usage.containsKey(id)) {
        return null;
      }
      usage[id] = quantity;
    }
    return usage;
  }
}

class _Material {
  _Material(this.row);

  final ProductionInventoryRow? row;
  int _physical = 0;
  int _reserved = 0;
  int _centralReductions = 0;
  int _centralClaims = 0;
  int _held = 0;
  bool unresolved = false;

  void legacyDeduction(int grams) {
    _physical = _sum(_physical, -grams);
  }

  void centralClaim(int grams) {
    _centralClaims = _sum(_centralClaims, grams);
  }

  void record(
    MobileProductionAction action,
    int grams, {
    required bool centralReservation,
  }) {
    if (action == MobileProductionAction.create) {
      _reserved = _sum(_reserved, grams);
      return;
    }
    _reserved = _sum(_reserved, -grams);
    if (centralReservation) {
      _centralReductions = _sum(_centralReductions, grams);
    }
    if (action == MobileProductionAction.start) {
      _physical = _sum(_physical, -grams);
    } else if (centralReservation) {
      _held = _sum(_held, grams);
    }
  }

  int _sum(int current, int delta) {
    final sum = current + delta;
    if (sum.abs() <= maxProductionMilliKg) return sum;
    unresolved = true;
    return current;
  }

  ProvisionalMaterialInventory finish() => ProvisionalMaterialInventory(
    authoritative: row,
    reservationDelta: _reserved,
    physicalDelta: _physical,
    heldRelease: _held,
    unresolved:
        unresolved ||
        row?.supportsKg != true ||
        _centralClaims > (row?.reserved ?? 0) ||
        _centralReductions > (row?.reserved ?? 0),
  );
}

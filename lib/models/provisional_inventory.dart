import 'production_inventory_snapshot.dart';
import 'production_quantities.dart';

enum InventoryInclusion { included, notIncluded, unknown }

class ProvisionalMaterialInventory {
  const ProvisionalMaterialInventory({
    required this.authoritative,
    required this.reservationDelta,
    required this.physicalDelta,
    required this.heldRelease,
    required this.unresolved,
  });

  final ProductionInventoryRow? authoritative;
  final int reservationDelta;
  final int physicalDelta;
  final int heldRelease;
  final bool unresolved;

  int? get projectedPhysical => authoritative?.supportsKg == true
      ? authoritative!.physical + physicalDelta
      : null;
  int? get projectedReserved => authoritative?.supportsKg == true
      ? authoritative!.reserved + reservationDelta
      : null;
  int? get projectedAvailable {
    final physical = projectedPhysical;
    final reserved = projectedReserved;
    if (physical == null ||
        reserved == null ||
        physical < 0 ||
        reserved < 0 ||
        physical > maxProductionMilliKg ||
        reserved > maxProductionMilliKg) {
      return null;
    }
    return physical - reserved;
  }

  /// Negative availability remains visible and never authorizes an allocation.
  int? get safeAvailable => unresolved || projectedAvailable == null
      ? null
      : projectedAvailable! - heldRelease;
}

class ProvisionalInventoryProjection {
  ProvisionalInventoryProjection({
    required this.snapshot,
    required Map<int, ProvisionalMaterialInventory> materials,
    required Map<String, InventoryInclusion> operationEvidence,
    required Map<int, int> provisionalFinishedByFeed,
    required Set<String> unresolvedBatches,
    required this.globallyBlocked,
    required this.unresolvedLegacyCount,
  }) : materials = Map.unmodifiable(materials),
       operationEvidence = Map.unmodifiable(operationEvidence),
       provisionalFinishedByFeed = Map.unmodifiable(provisionalFinishedByFeed),
       unresolvedBatches = Set.unmodifiable(unresolvedBatches);

  final ProductionInventorySnapshot? snapshot;
  final Map<int, ProvisionalMaterialInventory> materials;
  final Map<String, InventoryInclusion> operationEvidence;
  final Map<int, int> provisionalFinishedByFeed;
  final Set<String> unresolvedBatches;
  final bool globallyBlocked;
  final int unresolvedLegacyCount;

  int? safeAvailable(int id) =>
      globallyBlocked ? null : materials[id]?.safeAvailable;
}

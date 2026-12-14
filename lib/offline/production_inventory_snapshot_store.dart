import 'dart:convert';

import '../models/mobile_production_status.dart';
import '../models/production_inventory_snapshot.dart';
import '../models/user.dart';
import 'mobile_production_store.dart';
import 'offline_reads.dart';
import 'offline_store.dart';

typedef ProductionInventoryAccount = ({
  String scope,
  int generation,
  int userId,
});

class ProductionInventorySnapshotStore {
  ProductionInventorySnapshotStore(this.reads);

  final OfflineReads reads;
  static const _key = 'production_inventory_snapshot_v1';
  final _unverified = <String>{};

  ProductionInventoryAccount? accountFor(User? owner) {
    if (owner == null ||
        !owner.isApproved ||
        owner.role != User.roleProductionStaff ||
        owner.id <= 0) {
      return null;
    }
    final scope = OfflineReads.scopeFor(owner);
    return reads.scope == scope
        ? (scope: scope, generation: reads.generation, userId: owner.id)
        : null;
  }

  bool isCurrent(ProductionInventoryAccount account) =>
      reads.scope == account.scope && reads.generation == account.generation;

  void ensureCurrent(ProductionInventoryAccount account) {
    if (!isCurrent(account)) {
      throw const MobileProductionException(
        'account_changed',
        'The active account changed.',
      );
    }
  }

  Future<ProductionInventorySnapshot?> read(
    ProductionInventoryAccount account,
  ) async {
    ensureCurrent(account);
    if (_unverified.contains(account.scope)) return null;
    final row = await _read(account.scope);
    ensureCurrent(account);
    return row == null ||
            row['blocked'] == true ||
            _unverified.contains(account.scope)
        ? null
        : ProductionInventorySnapshot.fromStorage(
            row,
            scope: account.scope,
            userId: account.userId,
          );
  }

  Future<void> invalidate(ProductionInventoryAccount account) async {
    ensureCurrent(account);
    await withProductionJournalLock(account.scope, () async {
      ensureCurrent(account);
      await _block(account.scope);
    });
    ensureCurrent(account);
  }

  Future<void> replace(
    ProductionInventoryAccount account,
    ProductionInventorySnapshot snapshot,
  ) async {
    ensureCurrent(account);
    if (snapshot.scope != account.scope || snapshot.ownerId != account.userId) {
      throw const FormatException(
        'Inventory snapshot belongs to another account.',
      );
    }
    final encoded = snapshot.toStorage();
    await withProductionJournalLock(account.scope, () async {
      ensureCurrent(account);
      try {
        await _write(account.scope, encoded);
        final persisted = await _read(account.scope);
        if (persisted == null ||
            jsonEncode(
                  ProductionInventorySnapshot.fromStorage(
                    persisted,
                    scope: account.scope,
                    userId: account.userId,
                  ).toStorage(),
                ) !=
                jsonEncode(encoded)) {
          throw const FormatException(
            'Inventory snapshot read-back did not match.',
          );
        }
        _unverified.remove(account.scope);
      } catch (_) {
        await _block(account.scope);
        throw const MobileProductionException(
          'provisional_inventory_unavailable',
          'The production inventory snapshot could not be verified in local storage.',
        );
      }
    });
    ensureCurrent(account);
  }

  Future<void> _block(String scope) async {
    _unverified.add(scope);
    try {
      await _write(scope, {'blocked': true});
    } catch (_) {
      // Keep this scope blocked in memory when persistent storage is unavailable.
    }
  }

  Future<Json?> _read(String scope) =>
      reads.store.storage.read(OfflineTable.snapshots, scope, _key);

  Future<void> _write(String scope, Json row) =>
      reads.store.storage.write(OfflineTable.snapshots, scope, _key, row);
}

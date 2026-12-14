import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/api_exception.dart';
import '../models/mobile_production_status.dart';
import '../models/provisional_inventory.dart';
import '../models/user.dart';
import '../offline/production_inventory_snapshot_store.dart';
import '../services/production_inventory_snapshot_service.dart';
import '../services/provisional_inventory_service.dart';

class ProvisionalInventoryProvider extends ChangeNotifier {
  ProvisionalInventoryProvider({
    required this.inventory,
    required this.snapshots,
  });

  final ProvisionalInventoryService inventory;
  final ProductionInventorySnapshotService snapshots;
  ProductionInventoryAccount? _account;
  ProductionInventoryAccount? _downloading;
  Future<bool>? _downloadFlight;
  ProvisionalInventoryProjection? _projection;
  Future<void>? _flight;
  bool _dirty = false;
  bool _disposed = false;
  String? _downloadError;
  String? _readError;

  bool _active(ProductionInventoryAccount? account) =>
      !_disposed &&
      account != null &&
      _account == account &&
      snapshots.store.isCurrent(account);

  bool get loading =>
      _active(_account) && (_downloading == _account || _flight != null);
  String? get error => _active(_account) ? _readError ?? _downloadError : null;
  ProvisionalInventoryProjection? get projection =>
      _active(_account) ? _projection : null;

  Future<void> select(User? owner) {
    if (_disposed) return Future.value();
    final account = snapshots.store.accountFor(owner);
    if (account == _account) return _flight ?? Future.value();
    _account = account;
    _projection = null;
    _readError = null;
    _downloadError = null;
    notifyListeners();
    return reload();
  }

  Future<void> reload() {
    if (!_active(_account)) return Future.value();
    _dirty = true;
    return _flight ??= Future<void>.microtask(_read).whenComplete(() {
      _flight = null;
      if (!_disposed) {
        if (_dirty && _active(_account)) {
          unawaited(reload());
        } else {
          notifyListeners();
        }
      }
    });
  }

  Future<void> _read() async {
    while (_dirty && _active(_account)) {
      _dirty = false;
      final account = _account!;
      try {
        final projected = await inventory.recover(account);
        if (_active(account)) {
          _projection = projected;
          _readError = null;
        }
      } catch (_) {
        if (_active(account)) {
          _projection = null;
          _readError = 'Saved production inventory could not be verified.';
        }
      }
    }
  }

  Future<bool> download(
    User owner,
    String token, {
    Set<String> priority = const {},
  }) async {
    final account = snapshots.store.accountFor(owner);
    if (account == null || !_active(account)) return false;
    while (_downloading == account && _downloadFlight != null) {
      final previous = _downloadFlight!;
      if (priority.isEmpty) return previous;
      await previous;
      if (!_active(account)) return false;
    }
    _downloading = account;
    final flight = Future<bool>.microtask(
      () => _download(account, token, priority),
    );
    _downloadFlight = flight;
    return flight;
  }

  Future<bool> _download(
    ProductionInventoryAccount account,
    String token,
    Set<String> priority,
  ) async {
    if (!_active(account)) return false;
    _downloadError = null;
    notifyListeners();
    try {
      final recovered = await inventory.journal.recover();
      final legacy = await inventory.legacyRows(account);
      if (!_active(account)) return false;
      // Prioritize batches with delivery evidence that can require reconciliation.
      final operations = recovered.operationsByBatch.entries;
      final batchIds = [
        ...priority,
        for (final entry in operations)
          if (entry.value.any(
            (op) =>
                op.delivery.attempts > 0 ||
                op.syncStatus != MobileProductionOperationStatus.pending,
          ))
            entry.key,
        ...operations.map((entry) => entry.key),
      ];
      await snapshots.download(
        account,
        token: token,
        batchIds: batchIds,
        legacyReceipts: ProvisionalInventoryService.observedLegacyReceipts(
          legacy,
        ),
      );
      return _active(account);
    } on ApiException catch (error) {
      if (_active(account)) _downloadError = error.message;
    } on MobileProductionException catch (error) {
      if (_active(account)) _downloadError = error.message;
    } catch (_) {
      if (_active(account)) {
        _downloadError = 'Production inventory could not be refreshed.';
      }
    } finally {
      if (_downloading == account) {
        _downloading = null;
        _downloadFlight = null;
      }
      if (_active(account)) await reload();
    }
    return false;
  }

  @override
  void dispose() {
    _disposed = true;
    _account = null;
    super.dispose();
  }
}

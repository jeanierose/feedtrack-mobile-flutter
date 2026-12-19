import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../api/api_exception.dart';
import '../models/production_offline_readiness.dart';
import '../models/user.dart';
import '../offline/offline_reads.dart';
import '../services/production_prefetch_service.dart';

class ProductionOfflineProvider extends ChangeNotifier {
  ProductionOfflineProvider({
    required this.prefetch,
    required this.authorize,
    this.onInventoryRefresh,
    this.onInventoryCleared,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    _reads.onProductionCacheChange = _cacheChanged;
    _reads.verifyOfflineProduction = _verifyFormulation;
    _reads.verifySelectedProduction = _reads.verifySavedFormulation;
    _reads.store.onSnapshotsCleared = _snapshotsCleared;
  }

  final ProductionPrefetchService prefetch;
  final Future<String?> Function(User owner) authorize;
  final FutureOr<void> Function(User owner, String token)? onInventoryRefresh;
  final VoidCallback? onInventoryCleared;
  final DateTime Function() _now;
  OfflineReads get _reads => prefetch.reads;

  static const _interval = Duration(minutes: 5);
  static const _needsRefresh =
      'Connect to FeedTrack and refresh production data.';
  static const _storageFailure =
      'FeedTrack could not verify the saved production data on this device.';
  static const _inventoryFailure =
      'FeedTrack could not verify production inventory. Refresh and try again.';

  User? _owner;
  int? _generation;
  Future<void>? _restoring;
  Future<void>? _flight;
  User? _pendingOwner;
  DateTime? _lastRoutineAttempt;
  bool _disposed = false;
  bool _validating = false;
  ProductionOfflineReadiness? _state;
  ProductionPrefetchProgress? _progress;

  ProductionOfflineReadiness? get state => _state;
  ProductionPrefetchProgress? get progress => _progress;

  Future<void> select(User? user) {
    final eligible =
        user?.isApproved == true && user?.role == User.roleProductionStaff;
    final owner = eligible ? user : null;
    final scope = owner == null ? null : OfflineReads.scopeFor(owner);
    if (_state?.scope == scope && _generation == _reads.generation) {
      return _restoring ?? Future.value();
    }
    _owner = owner;
    _generation = _reads.generation;
    _pendingOwner = null;
    _lastRoutineAttempt = null;
    _progress = null;
    _state = scope == null ? null : ProductionOfflineReadiness(scope: scope);
    final restoration = scope == null ? null : _restore(scope, _generation!);
    _restoring = restoration;
    notifyListeners();
    return restoration ?? Future.value();
  }

  bool _active(String scope, int generation) =>
      !_disposed &&
      _state?.scope == scope &&
      _reads.scope == scope &&
      _reads.generation == generation;

  Future<void> _restore(String scope, int generation) async {
    try {
      final row = await _reads.store.readProductionReadiness(scope);
      final restored = row == null
          ? null
          : ProductionOfflineReadiness.fromJson(row);
      if (!_active(scope, generation)) return;
      if (restored?.scope != scope) {
        if (row != null) {
          _set(
            _state!.copyWith(
              status: ProductionOfflineReadinessStatus.stale,
              failure: _needsRefresh,
            ),
          );
        }
        return;
      }
      final verified =
          !restored!.cacheVerified || await prefetch.verifySnapshots(restored);
      if (!_active(scope, generation)) return;
      if (verified) {
        _set(restored);
      } else {
        await _invalidate(restored, generation, _needsRefresh);
      }
    } catch (_) {
      if (_active(scope, generation)) {
        _set(
          _state!.copyWith(
            status: ProductionOfflineReadinessStatus.stale,
            failure: _storageFailure,
          ),
        );
      }
    }
  }

  Future<void> refresh() {
    final owner = _owner;
    if (owner == null) return Future.value();
    return _request(owner, force: true, manual: true);
  }

  Future<void> requestAutomatic(User owner, bool force) =>
      _request(owner, force: force, manual: false);

  Future<void> _request(
    User owner, {
    required bool force,
    required bool manual,
  }) {
    final scope = OfflineReads.scopeFor(owner);
    final generation = _reads.generation;
    if (!_active(scope, generation)) return Future.value();
    final flight = _flight;
    if (flight != null) {
      if (_lastRoutineAttempt == null || (!manual && force)) {
        _pendingOwner = owner;
      }
      return flight;
    }
    final previous = _lastRoutineAttempt;
    if (!force && previous != null && _now().difference(previous) < _interval) {
      return Future.value();
    }
    if (_reads.networkAvailable == false) {
      if (manual) {
        _set(
          _state!.copyWith(
            failure:
                'FeedTrack is offline. Reconnect to refresh production data.',
          ),
        );
      }
      return Future.value();
    }
    _lastRoutineAttempt = _now();
    final job = _download(owner, scope, generation).whenComplete(() {
      _flight = null;
      final pending = _pendingOwner;
      _pendingOwner = null;
      if (pending != null && !_disposed) {
        unawaited(requestAutomatic(pending, true));
      }
    });
    _flight = job;
    return job;
  }

  Future<void> _download(User owner, String scope, int generation) async {
    await _restoring;
    if (!_active(scope, generation)) return;
    final previous = _state!;
    final attempt = _now().toUtc();
    final inProgress = previous.copyWith(
      status: ProductionOfflineReadinessStatus.downloading,
      cacheVerified: false,
      lastAttemptedDownload: attempt,
    );
    var beganDownload = false;
    try {
      _set(inProgress);
      final token = await authorize(owner);
      if (!_active(scope, generation)) return;
      if (token == null || token.isEmpty) {
        throw const ApiException(
          'Sign in again before refreshing production data.',
        );
      }
      final markerSaved = await _persist(
        inProgress.copyWith(failure: _needsRefresh),
      );
      if (!_active(scope, generation)) return;
      if (!markerSaved) throw const ApiException(_storageFailure);
      beganDownload = true;
      final result = await prefetch.download(
        owner: owner,
        token: token,
        onProgress: (value) {
          if (_active(scope, generation) && value != _progress) {
            _progress = value;
            notifyListeners();
          }
        },
      );
      if (!_active(scope, generation)) return;
      var inventoryDownloaded = result.inventoryDownloaded;
      if (inventoryDownloaded) {
        try {
          await onInventoryRefresh?.call(owner, token);
        } on ApiException {
          inventoryDownloaded = false;
        }
      }
      if (!_active(scope, generation)) return;
      final complete = result.isComplete && inventoryDownloaded;
      final status = complete && result.isReady
          ? ProductionOfflineReadinessStatus.ready
          : complete
          ? ProductionOfflineReadinessStatus.unavailable
          : result.downloadedFormulations > 0 || result.inventoryDownloaded
          ? ProductionOfflineReadinessStatus.partial
          : ProductionOfflineReadinessStatus.failed;
      var next = ProductionOfflineReadiness(
        scope: scope,
        status: status,
        totalFeeds: result.totalFeeds,
        usableFeeds: result.usableFeeds,
        downloadedFormulations: result.downloadedFormulations,
        unavailableFeedIds: result.unavailableFeedIds,
        failedFeedIds: result.failedFeedIds,
        inventoryDownloaded: inventoryDownloaded,
        cacheVerified: complete,
        lastSuccessfulDownload: previous.lastSuccessfulDownload,
        lastAttemptedDownload: attempt,
        failure: result.cacheWriteFailed
            ? _storageFailure
            : result.inventoryDownloaded && !inventoryDownloaded
            ? _inventoryFailure
            : complete
            ? null
            : 'Some production data could not be downloaded. Refresh to try again.',
        formulations: result.formulations,
      );
      if (complete) {
        final valid = await prefetch.verifySnapshots(next);
        if (!_active(scope, generation)) return;
        next = valid
            ? next.copyWith(lastSuccessfulDownload: result.finishedAt)
            : next.copyWith(
                status: ProductionOfflineReadinessStatus.stale,
                cacheVerified: false,
                failure: _needsRefresh,
              );
      }
      final saved = await _persist(next);
      if (!_active(scope, generation)) return;
      _finish(
        saved
            ? next
            : next.copyWith(
                status: ProductionOfflineReadinessStatus.stale,
                cacheVerified: false,
                failure: _storageFailure,
              ),
      );
    } catch (error) {
      if (!_active(scope, generation)) return;
      final failure = error is ApiException
          ? error.message
          : 'Unable to refresh production data. Try again.';
      final retain =
          previous.isReady &&
          (error is ApiException && error.transportFailure) &&
          (!beganDownload || await prefetch.verifySnapshots(previous));
      if (!_active(scope, generation)) return;
      final next = previous.copyWith(
        status: retain
            ? ProductionOfflineReadinessStatus.ready
            : previous.lastSuccessfulDownload != null
            ? ProductionOfflineReadinessStatus.stale
            : ProductionOfflineReadinessStatus.failed,
        cacheVerified: retain,
        lastAttemptedDownload: attempt,
        failure: failure,
      );
      final saved = await _persist(next);
      if (!_active(scope, generation)) return;
      _finish(
        saved
            ? next
            : next.copyWith(
                status: ProductionOfflineReadinessStatus.stale,
                cacheVerified: false,
                failure: _storageFailure,
              ),
      );
    }
  }

  Future<bool> _persist(ProductionOfflineReadiness value) async {
    try {
      final json = value.toJson();
      await _reads.store.saveProductionReadiness(value.scope, json);
      return jsonEncode(
            await _reads.store.readProductionReadiness(value.scope),
          ) ==
          jsonEncode(json);
    } catch (_) {
      return false;
    }
  }

  Future<void> _invalidate(
    ProductionOfflineReadiness value,
    int generation,
    String message,
  ) async {
    if (!_active(value.scope, generation)) return;
    final stale = value.copyWith(
      status: ProductionOfflineReadinessStatus.stale,
      cacheVerified: false,
      failure: message,
    );
    _set(stale);
    await _persist(stale);
  }

  void _snapshotsCleared(String scope) {
    final value = _state;
    if (value?.scope == scope && value != null) {
      onInventoryCleared?.call();
      _finish(
        value.copyWith(
          status: ProductionOfflineReadinessStatus.stale,
          cacheVerified: false,
          failure: _needsRefresh,
        ),
      );
    }
  }

  void _cacheChanged(String scope, bool saved) {
    final value = _state;
    if (value == null || !value.cacheVerified || value.scope != scope) return;
    if (!saved) {
      unawaited(_invalidate(value, _reads.generation, _storageFailure));
    } else if (!_validating) {
      unawaited(_verifyCurrent(value, _reads.generation));
    }
  }

  Future<bool> verifyOfflineProduction() async {
    await _restoring;
    final value = _state;
    final generation = _reads.generation;
    if (value == null || !value.isReady || !_active(value.scope, generation)) {
      return false;
    }
    return _verifyCurrent(value, generation);
  }

  Future<bool> _verifyCurrent(
    ProductionOfflineReadiness value,
    int generation,
  ) async {
    _validating = true;
    try {
      final verified = await prefetch.verifySnapshots(value);
      if (!_active(value.scope, generation) || !identical(value, _state)) {
        return false;
      }
      if (!verified) await _invalidate(value, generation, _needsRefresh);
      return verified;
    } finally {
      _validating = false;
    }
  }

  Future<bool> _verifyFormulation(
    int feedId,
    int formulaId,
    String revision,
  ) async {
    if (!await verifyOfflineProduction()) return false;
    return _state?.formulations[feedId]?[formulaId] == revision;
  }

  bool get canFetchLive => _reads.backendReachable;

  Future<void> refreshAllocation() async {
    final owner = _owner;
    final refresh = onInventoryRefresh;
    if (owner == null || refresh == null) return;
    final scope = OfflineReads.scopeFor(owner);
    final generation = _reads.generation;
    final token = await authorize(owner);
    if (!_active(scope, generation) || token == null || token.isEmpty) {
      throw const ApiException('Sign in again before creating a batch.');
    }
    await refresh(owner, token);
  }

  void _set(ProductionOfflineReadiness value) {
    _state = value;
    notifyListeners();
  }

  void _finish(ProductionOfflineReadiness value) {
    _progress = null;
    _set(value);
  }

  @override
  void dispose() {
    _disposed = true;
    _reads.onProductionCacheChange = null;
    _reads.verifyOfflineProduction = null;
    _reads.verifySelectedProduction = null;
    _reads.store.onSnapshotsCleared = null;
    super.dispose();
  }
}

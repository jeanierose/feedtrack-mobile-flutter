import 'package:flutter/foundation.dart';

import '../models/mobile_production_batch.dart';
import '../models/mobile_production_status.dart';
import '../models/user.dart';
import '../offline/mobile_production_store.dart';
import '../offline/offline_reads.dart';
import '../services/mobile_production_lifecycle_service.dart';

class MobileProductionProvider extends ChangeNotifier {
  MobileProductionProvider({required this.lifecycle});

  final MobileProductionLifecycleService lifecycle;

  MobileProductionStore get _store => lifecycle.store;

  OfflineReads get _reads => _store.reads;

  String? _scope;
  int? _accountGeneration;

  bool _disposed = false;
  bool _loading = false;
  bool _hasLoaded = false;

  int _requestGeneration = 0;

  String? _error;

  MobileProductionStatus? _selectedStatus;

  List<MobileProductionBatch> _batches = const [];

  List<MobileProductionRecoveryIssue> _recoveryIssues = const [];

  // Account and loading state.

  bool get isAvailable {
    final owner = _store.currentUser();

    return !_disposed &&
        owner != null &&
        owner.isApproved &&
        owner.role == User.roleProductionStaff &&
        _scope != null &&
        OfflineReads.scopeFor(owner) == _scope &&
        _reads.scope == _scope &&
        _reads.generation == _accountGeneration;
  }

  bool get loading => isAvailable && _loading;

  bool get hasLoaded => isAvailable && _hasLoaded;

  String? get error => isAvailable ? _error : null;

  bool get hasError => error != null;

  // Local production records.

  List<MobileProductionBatch> get batches => isAvailable ? _batches : const [];

  List<MobileProductionRecoveryIssue> get recoveryIssues =>
      isAvailable ? _recoveryIssues : const [];

  MobileProductionStatus? get selectedStatus =>
      isAvailable ? _selectedStatus : null;

  List<MobileProductionBatch> get filteredBatches {
    final status = selectedStatus;

    if (status == null) {
      return batches;
    }

    return List.unmodifiable(
      batches.where((batch) => batch.localStatus == status),
    );
  }

  List<MobileProductionBatch> get activeBatches =>
      List.unmodifiable(batches.where((batch) => !batch.isTerminal));

  List<MobileProductionBatch> get pendingBatches =>
      List.unmodifiable(batches.where((batch) => batch.isPending));

  List<MobileProductionBatch> get inProgressBatches =>
      List.unmodifiable(batches.where((batch) => batch.isInProgress));

  List<MobileProductionBatch> get awaitingResultsBatches =>
      List.unmodifiable(batches.where((batch) => batch.isAwaitingResults));

  List<MobileProductionBatch> get completedBatches =>
      List.unmodifiable(batches.where((batch) => batch.isCompleted));

  List<MobileProductionBatch> get cancelledBatches =>
      List.unmodifiable(batches.where((batch) => batch.isCancelled));

  // Synchronization information.

  List<MobileProductionBatch> get unsynchronizedBatches =>
      List.unmodifiable(batches.where((batch) => batch.hasPendingOperations));

  List<MobileProductionBatch> get reviewBatches =>
      List.unmodifiable(batches.where((batch) => batch.requiresReview));

  int get totalCount => batches.length;

  int get activeCount => activeBatches.length;

  int get pendingCount => pendingBatches.length;

  int get inProgressCount => inProgressBatches.length;

  int get awaitingResultsCount => awaitingResultsBatches.length;

  int get completedCount => completedBatches.length;

  int get cancelledCount => cancelledBatches.length;

  int get unsynchronizedCount => unsynchronizedBatches.length;

  int get recoveryIssueCount => recoveryIssues.length;

  int get pendingOperationCount => batches.fold<int>(
    0,
    (total, batch) =>
        total + batch.lastLocalSequence - batch.lastServerAppliedSequence,
  );

  bool get requiresReview =>
      recoveryIssues.isNotEmpty || reviewBatches.isNotEmpty;

  bool get isEmpty =>
      hasLoaded &&
      !loading &&
      !hasError &&
      batches.isEmpty &&
      recoveryIssues.isEmpty;

  // Account selection.

  Future<void> select(User? owner) async {
    if (_disposed) return;

    final eligible =
        owner != null &&
        owner.isApproved &&
        owner.role == User.roleProductionStaff &&
        owner.id > 0;

    final scope = eligible ? OfflineReads.scopeFor(owner) : null;

    final generation = _reads.generation;

    if (scope == _scope && generation == _accountGeneration) {
      return;
    }

    // Invalidate previously running journal reads.
    _requestGeneration++;

    _scope = scope;
    _accountGeneration = generation;

    _batches = const [];
    _recoveryIssues = const [];

    _selectedStatus = null;

    _loading = false;
    _hasLoaded = false;
    _error = null;

    _notify();

    if (scope != null && isAvailable) {
      await refresh();
    }
  }

  // Reload the local production journal.

  Future<void> refresh() async {
    if (!isAvailable || _disposed) {
      return;
    }

    final scope = _scope!;
    final accountGeneration = _reads.generation;
    final requestGeneration = ++_requestGeneration;

    _loading = true;
    _error = null;

    _notify();

    try {
      final recovery = await _store.recover();

      if (!_isCurrent(scope, accountGeneration, requestGeneration)) {
        return;
      }

      final recoveredBatches = recovery.batches.toList()
        ..sort((left, right) => right.updatedAt.compareTo(left.updatedAt));

      _batches = List.unmodifiable(recoveredBatches);

      _recoveryIssues = List.unmodifiable(recovery.issues);

      _hasLoaded = true;
    } on MobileProductionException catch (failure) {
      if (!_isCurrent(scope, accountGeneration, requestGeneration)) {
        return;
      }

      _error = failure.message;
    } catch (_) {
      if (!_isCurrent(scope, accountGeneration, requestGeneration)) {
        return;
      }

      _error =
          'FeedTrack could not load the local '
          'production records. Refresh and try again.';
    } finally {
      if (_isCurrent(scope, accountGeneration, requestGeneration)) {
        _loading = false;
        _notify();
      }
    }
  }

  // Production status filters.

  void selectStatus(MobileProductionStatus? status) {
    if (!isAvailable || _selectedStatus == status) {
      return;
    }

    _selectedStatus = status;

    _notify();
  }

  void clearFilter() {
    selectStatus(null);
  }

  MobileProductionBatch? findBatch(String clientBatchUuid) {
    for (final batch in batches) {
      if (batch.clientBatchUuid == clientBatchUuid) {
        return batch;
      }
    }

    return null;
  }

  // Controlled account and request validation.

  bool _isCurrent(String scope, int accountGeneration, int requestGeneration) {
    return !_disposed &&
        isAvailable &&
        _scope == scope &&
        _reads.scope == scope &&
        _reads.generation == accountGeneration &&
        _requestGeneration == requestGeneration;
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;

    _requestGeneration++;

    _batches = const [];
    _recoveryIssues = const [];

    super.dispose();
  }
}

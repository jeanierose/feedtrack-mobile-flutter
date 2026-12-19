import 'package:flutter/foundation.dart';

import '../models/feed_formula.dart';
import '../models/mobile_production_batch.dart';
import '../models/mobile_production_operation.dart';
import '../models/mobile_production_requests.dart';
import '../models/mobile_production_status.dart';
import '../models/production_lifecycle_capabilities.dart';
import '../models/user.dart';
import '../offline/mobile_production_store.dart';
import '../offline/offline_reads.dart';
import '../services/mobile_production_lifecycle_service.dart';

class MobileProductionProvider extends ChangeNotifier {
  MobileProductionProvider({
    required this._lifecycle,
    this.capabilities = const ProductionLifecycleCapabilities(),
    this.onRecorded,
  });

  final MobileProductionLifecycleService _lifecycle;
  final ProductionLifecycleCapabilities capabilities;
  final void Function()? onRecorded;

  MobileProductionStore get _store => _lifecycle.store;

  OfflineReads get _reads => _store.reads;

  String? _scope;
  int? _accountGeneration;

  bool _disposed = false;
  bool _loading = false;
  bool _hasLoaded = false;

  int _requestGeneration = 0;

  String? _error;
  bool _recording = false;
  MobileProductionException? _mutationFailure;
  MobileProductionCreateRequest? _unconfirmed;
  String? _unconfirmedBatch;
  bool _retryAllowed = false;

  static const _accountChanged = MobileProductionException(
    'account_changed',
    'The active account changed.',
  );
  static const _recordingUnconfirmed = MobileProductionException(
    'recording_unconfirmed',
    'FeedTrack could not confirm the local write. Check the local journal before retrying.',
  );

  MobileProductionStatus? _selectedStatus;

  List<MobileProductionBatch> _batches = const [];

  List<MobileProductionRecoveryIssue> _recoveryIssues = const [];
  Map<String, List<MobileProductionOperation>> _operationsByBatch = const {};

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

  ({String scope, int generation})? get activeAccount =>
      isAvailable ? (scope: _scope!, generation: _accountGeneration!) : null;
  bool get isRecording => isAvailable && _recording;
  bool get canCreateProduction =>
      isAvailable &&
      capabilities.operationalCreationEnabled &&
      !_recording &&
      _unconfirmed == null &&
      _unconfirmedBatch == null;
  String? get mutationError => isAvailable ? _mutationFailure?.message : null;
  String? get mutationErrorCode => isAvailable ? _mutationFailure?.code : null;
  MobileProductionCreateRequest? get unconfirmedCreation =>
      isAvailable ? _unconfirmed : null;
  bool get canRetryUnconfirmed =>
      isAvailable &&
      capabilities.operationalCreationEnabled &&
      !_recording &&
      _unconfirmed != null &&
      _retryAllowed;

  bool hasUnconfirmedBatch(String id) => isAvailable && _unconfirmedBatch == id;

  bool canRecordAction(String id, MobileProductionAction action) {
    final batch = findBatch(id);

    return canCreateProduction &&
        batch != null &&
        batch.localStatus == action.previousStatus &&
        !batch.requiresReview &&
        !operationsForBatch(id)
            .any((operation) => operation.hasEffectiveApplication) &&
        !_hasRecoveryIssue(id, _recoveryIssues);
  }

  Future<bool> verifyFormulation(FeedFormula formula) async {
    final account = activeAccount;
    final verify =
        _reads.verifySelectedProduction ?? _reads.verifyOfflineProduction;
    final revision = formula.version;
    if (account == null || verify == null || revision == null) return false;
    final ready = await verify(formula.feedId, formula.id, revision);
    return ready && activeAccount == account;
  }

  // Local production records.

  List<MobileProductionBatch> get batches => isAvailable ? _batches : const [];

  List<MobileProductionRecoveryIssue> get recoveryIssues =>
      isAvailable ? _recoveryIssues : const [];

  List<MobileProductionOperation> operationsForBatch(String id) =>
      isAvailable ? _operationsByBatch[id] ?? const [] : const [];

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
    _operationsByBatch = const {};

    _selectedStatus = null;

    _loading = false;
    _hasLoaded = false;
    _error = null;
    _recording = false;
    _mutationFailure = null;
    _unconfirmed = null;
    _unconfirmedBatch = null;
    _retryAllowed = false;

    _notify();

    if (scope != null && isAvailable) {
      await refresh();
    }
  }

  Future<MobileProductionBatch> createProduction(
    MobileProductionCreateRequest request,
  ) => _runMutation(() {
    if (_unconfirmed != null || _unconfirmedBatch != null) {
      throw _recordingUnconfirmed;
    }
    return _record(request);
  });

  Future<MobileProductionBatch?> recoverCreation() => _runMutation(() async {
    final request = _unconfirmed;
    if (request == null) return null;

    final account = activeAccount!;
    _retryAllowed = false;
    final batch = await _store.batch(request.intent.clientBatchUuid);
    if (activeAccount != account) throw _accountChanged;
    if (batch == null) {
      _retryAllowed = true;
      return null;
    }

    final operations = await _store.operationsForBatch(batch.clientBatchUuid);
    if (activeAccount != account) throw _accountChanged;
    if (operations.isEmpty ||
        operations.first.operationUuid != request.intent.operationUuid) {
      throw const MobileProductionException(
        'creation_intent_conflict',
        'The local journal contains a different creation intent for this batch.',
      );
    }
    _unconfirmed = null;
    await refresh();
    return batch;
  });

  Future<MobileProductionBatch> retryUnconfirmedCreation() => _runMutation(() {
    final request = _unconfirmed;
    if (request == null || !_retryAllowed) throw _recordingUnconfirmed;
    _retryAllowed = false;
    return _record(request);
  });

  Future<MobileProductionBatch> _record(
    MobileProductionCreateRequest request,
  ) async {
    final account = activeAccount!;
    final MobileProductionBatch batch;
    try {
      batch = await _lifecycle.createProduction(
        request,
        checkAvailableStock: true,
      );
    } on MobileProductionException catch (failure) {
      if (activeAccount != account) throw _accountChanged;
      if (failure.code == 'recording_unconfirmed') {
        _unconfirmed = request;
      } else if (failure.code != 'journal_unavailable' &&
          failure.code != 'journal_requires_review') {
        _unconfirmed = null;
      }
      rethrow;
    }
    if (activeAccount != account) throw _accountChanged;
    _unconfirmed = null;
    _retryAllowed = false;
    await refresh();
    if (activeAccount == account) onRecorded?.call();
    return batch;
  }

  Future<T> _runMutation<T>(Future<T> Function() action) async {
    final account = activeAccount;
    if (account == null) {
      throw const MobileProductionException(
        'ineligible_account',
        'Sign in with an approved production staff account.',
      );
    }
    if (!capabilities.operationalCreationEnabled) {
      throw const MobileProductionException(
        'lifecycle_creation_disabled',
        'Recording becomes available when inventory integration and lifecycle synchronization are ready.',
      );
    }
    if (_recording) {
      throw const MobileProductionException(
        'recording_in_progress',
        'A production recording request is already in progress.',
      );
    }
    _recording = true;
    _mutationFailure = null;
    _notify();
    try {
      if (activeAccount != account) throw _accountChanged;
      final result = await action();
      if (activeAccount != account) throw _accountChanged;
      return result;
    } on MobileProductionException catch (failure) {
      if (activeAccount != account) throw _accountChanged;
      _mutationFailure = failure;
      rethrow;
    } finally {
      if (activeAccount == account) {
        _recording = false;
        _notify();
      }
    }
  }

  Future<MobileProductionBatch> startPendingBatch(String id) =>
      _recordBatchAction(id, () => _lifecycle.startProduction(id));

  Future<MobileProductionBatch> cancelPendingBatch(String id, String reason) =>
      _recordBatchAction(
        id,
        () => _lifecycle.cancelProduction(clientBatchUuid: id, reason: reason),
      );

  Future<MobileProductionBatch> finishProduction(String id) =>
      _recordBatchAction(id, () => _lifecycle.finishProduction(id));

  Future<MobileProductionBatch> completeProduction({
    required String clientBatchUuid,
    required int actualOutputGrams,
    String? remarks,
  }) => _recordBatchAction(
    clientBatchUuid,
    () => _lifecycle.completeProduction(
      clientBatchUuid: clientBatchUuid,
      actualOutputGrams: actualOutputGrams,
      remarks: remarks,
    ),
  );

  Future<MobileProductionBatch> _recordBatchAction(
    String id,
    Future<MobileProductionBatch> Function() record,
  ) => _runMutation(() async {
    if (_unconfirmed != null || _unconfirmedBatch != null) {
      throw _recordingUnconfirmed;
    }
    final account = activeAccount!;
    try {
      final batch = await record();
      if (activeAccount != account) throw _accountChanged;
      await refresh();
      if (activeAccount == account) onRecorded?.call();
      return batch;
    } on MobileProductionException catch (failure) {
      if (activeAccount != account) throw _accountChanged;
      if (failure.code == 'recording_unconfirmed') {
        _unconfirmedBatch = id;
      } else if (failure.code == 'invalid_transition' ||
          failure.code == 'batch_not_found' ||
          failure.code == 'journal_requires_review') {
        await refresh();
      }
      rethrow;
    }
  });

  // Reload the local production journal.

  Future<void> refresh() async {
    if (!isAvailable || _disposed) {
      return;
    }

    final scope = _scope!;
    final accountGeneration = _reads.generation;
    final requestGeneration = ++_requestGeneration;
    final uncertainAtStart = _unconfirmedBatch;

    _loading = true;
    _error = null;

    _notify();

    try {
      final recovery = await _store.recover();

      if (!_isCurrent(scope, accountGeneration, requestGeneration)) {
        return;
      }

      _batches = recovery.batches;
      _operationsByBatch = recovery.operationsByBatch;
      if (uncertainAtStart != null &&
          _unconfirmedBatch == uncertainAtStart &&
          !_hasRecoveryIssue(uncertainAtStart, recovery.issues) &&
          recovery.operationsByBatch.containsKey(uncertainAtStart)) {
        _unconfirmedBatch = null;
      }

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

  bool _hasRecoveryIssue(
    String id,
    List<MobileProductionRecoveryIssue> issues,
  ) => issues.any(
    (issue) => issue.clientBatchUuid == null || issue.clientBatchUuid == id,
  );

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
    _operationsByBatch = const {};

    super.dispose();
  }
}

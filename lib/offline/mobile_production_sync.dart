import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/mobile_production_operation.dart';
import '../models/mobile_production_status.dart';
import '../models/mobile_production_sync_response.dart';
import '../models/user.dart';
import '../services/mobile_production_api_service.dart';
import 'mobile_production_store.dart';
import 'offline_lock.dart' if (dart.library.js_interop) 'offline_lock_web.dart';
import 'offline_reads.dart';

typedef ProductionReconcile = Future<bool> Function(
  User owner,
  String token,
  Set<String> batches,
);

class MobileProductionSync extends ChangeNotifier {
  MobileProductionSync({
    required this.journal,
    required this.api,
    required this.authorize,
    required this.online,
    required this.refresh,
    this.reconcile,
    this.needsReconciliation,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final MobileProductionStore journal;
  final MobileProductionApiService api;
  final Future<String?> Function(User) authorize;
  final bool Function() online;
  final Future<void> Function() refresh;
  final ProductionReconcile? reconcile;
  final Future<bool> Function()? needsReconciliation;
  final DateTime Function() _now;
  OfflineReads get _reads => journal.reads;

  static const _maxAttempts = 5;
  Future<void>? _flight;
  ({String scope, int generation})? _active;
  bool _disposed = false;
  MobileProductionRecovery? _recovered;
  List<MobileProductionOperation> get operations => _current
      ? List.unmodifiable(
          _recovered?.operationsByBatch.values.expand((items) => items) ??
              const [],
        )
      : const [];
  bool get _current =>
      !_disposed &&
      _active != null &&
      _active!.scope == _reads.scope &&
      _active!.generation == _reads.generation;
  bool get busy => _current && _flight != null;
  bool get available => _current;
  int get recoveryIssues => _current ? _recovered?.issues.length ?? 0 : 0;
  int get confirmed => operations
      .where((op) => op.syncStatus == MobileProductionOperationStatus.applied)
      .length;
  int get remaining => operations.length - confirmed;
  int get failed => operations
      .where((op) => op.syncStatus == MobileProductionOperationStatus.failed)
      .length;
  int get review => operations
      .where(
        (op) => op.syncStatus == MobileProductionOperationStatus.requiresReview,
      )
      .length;
  int get uncertain => operations
      .where(
        (op) =>
            op.delivery.outcomeUncertain ||
            op.syncStatus == MobileProductionOperationStatus.synchronizing,
      )
      .length;
  int _attempted = 0;
  int get attempted => _current ? _attempted : 0;
  int _newlyConfirmed = 0;
  int get newlyConfirmed => _current ? _newlyConfirmed : 0;
  String? _error;
  bool _pauseScheduling = false;
  String? get error => _current ? _error : null;
  DateTime? _lastInventory;
  DateTime? get lastInventory => _current ? _lastInventory : null;
  bool get inventoryPending => _current && _inventoryRetry != null;
  DateTime? get lastBusinessConfirmation {
    DateTime? last;
    for (final operation in operations) {
      final time = operation.effectiveServerAppliedAt;
      if (time != null && (last == null || time.isAfter(last))) last = time;
    }
    return last;
  }

  DateTime? _inventoryRetry;
  DateTime? get nextAttempt {
    if (!_current || _pauseScheduling) return null;
    DateTime? next = _inventoryRetry;
    for (final batch
        in _recovered?.operationsByBatch.values ??
            const <List<MobileProductionOperation>>[]) {
      final head = _head(batch);
      final time = head?.delivery.nextAttempt;
      if (head?.syncStatus == MobileProductionOperationStatus.pending &&
          time != null &&
          (next == null || time.isBefore(next))) {
        next = time;
      }
    }
    return next;
  }

  void select(User? owner) {
    final selected =
        owner?.isApproved == true && owner?.role == User.roleProductionStaff
        ? (scope: OfflineReads.scopeFor(owner!), generation: _reads.generation)
        : null;
    if (_active == selected || _disposed) return;
    _active = selected;
    _recovered = null;
    _error = null;
    _pauseScheduling = false;
    _attempted = 0;
    _newlyConfirmed = 0;
    _lastInventory = null;
    _inventoryRetry = null;
    notifyListeners();
  }

  Future<void> reload() async {
    final account = _active;
    if (!_current) return;
    try {
      final saved = await journal.recover();
      if (_current && _active == account) {
        _recovered = saved;
        notifyListeners();
      }
    } on MobileProductionException catch (failure) {
      if (_current && _active == account) {
        _error = failure.message;
        notifyListeners();
      }
    }
  }

  Future<void> run(User owner, {String? retryOperation}) {
    final account = _active;
    if (!_current ||
        !online() ||
        account!.scope != OfflineReads.scopeFor(owner)) {
      return Future.value();
    }
    return _flight ??=
        Future<void>.microtask(() async {
          bool current() => _current && _active == account;
          try {
            await withOfflineLock(
              '${account.scope}/production-delivery',
              () async {
                if (!current() || !online()) return;
                _attempted = 0;
                _newlyConfirmed = 0;
                _error = null;
                _pauseScheduling = false;
                final saved = await journal.recover();
                if (!current()) return;
                _recovered = saved;
                if (saved.issues.any(
                  (issue) => issue.clientBatchUuid == null,
                )) {
                  _error = 'Unidentified records in the production journal require review.';
                  _pauseScheduling = true;
                  return;
                }
                final queue = saved.operationsByBatch.values.where(
                  (batch) => !saved.issues.any(
                    (issue) =>
                        issue.clientBatchUuid == batch.first.clientBatchUuid,
                  ),
                );
                if (queue
                    .map(_head)
                    .any(
                      (op) =>
                          op?.delivery.errorCode == 'http_429' &&
                          op?.delivery.nextAttempt?.isAfter(_now()) == true,
                    )) {
                  return;
                }
                final needsInventory =
                    reconcile != null &&
                    (_inventoryRetry == null ||
                        !_now().isBefore(_inventoryRetry!)) &&
                    (_inventoryRetry != null ||
                        await (needsReconciliation?.call() ??
                            Future.value(false)));
                if (!current() ||
                    (!needsInventory &&
                        !queue.any(
                          (batch) => _eligible(_head(batch), retryOperation),
                        ))) {
                  return;
                }
                final token = await authorize(owner);
                if (!current() || !online()) return;
                if (token == null || token.isEmpty) {
                  _error = 'Sign in to synchronize production.';
                  _pauseScheduling = true;
                  return;
                }
                final touched = <String>{};
                var authorized = true;
                var deferRequests = false;
                for (final batch in queue) {
                  if (!current() || !online() || !authorized || deferRequests) {
                    break;
                  }
                  var latest = await journal.operationsForBatch(
                    batch.first.clientBatchUuid,
                  );
                  while (current() && online()) {
                    final head = _head(latest);
                    if (!_eligible(head, retryOperation)) break;
                    final original = head!;
                    final MobileProductionServerRecord? predecessor;
                    try {
                      predecessor = _verifiedPrefix(
                        latest,
                        original.sequenceNumber,
                      );
                    } on FormatException {
                      await journal.updateOperationSyncState(
                        original.withSyncState(
                          MobileProductionDelivery(
                            status:
                                MobileProductionOperationStatus.requiresReview,
                            attempts: original.delivery.attempts,
                            lastAttempt: original.delivery.lastAttempt,
                            outcomeUncertain:
                                original.delivery.outcomeUncertain,
                            conflictCode: 'predecessor_receipt_unverified',
                            errorMessage: 'The preceding server receipt could not be verified.',
                          ),
                        ),
                        expected: original.delivery,
                        accountGeneration: account.generation,
                      );
                      if (current()) await refresh();
                      break;
                    }
                    final attempts = original.delivery.attempts + 1;
                    final started = _now().toUtc();
                    final running = original.withSyncState(
                      MobileProductionDelivery(
                        status: MobileProductionOperationStatus.synchronizing,
                        attempts: attempts,
                        lastAttempt: started,
                        outcomeUncertain: true,
                      ),
                    );
                    await journal.updateOperationSyncState(
                      running,
                      expected: original.delivery,
                      accountGeneration: account.generation,
                    );
                    if (!current() || !online()) break;
                    _attempted++;
                    touched.add(original.clientBatchUuid);
                    MobileProductionDelivery state;
                    try {
                      final response = await api.syncOperation(
                        running,
                        token: token,
                        creation: latest.first,
                        expectedProductionId: predecessor?.id,
                        expectedBatchCode: predecessor?.batchCode,
                      );
                      state = MobileProductionDelivery(
                        status: MobileProductionOperationStatus.applied,
                        attempts: attempts,
                        lastAttempt: started,
                        serverAppliedAt: response.appliedAt,
                        serverResponse: response.envelope,
                      );
                    } on MobileProductionSyncFailure catch (failure) {
                      authorized =
                          failure.kind !=
                          MobileProductionFailureKind.authorization;
                      if (!authorized) _pauseScheduling = true;
                      deferRequests =
                          failure.kind == MobileProductionFailureKind.throttled;
                      state = _failed(failure, attempts, started);
                    }
                    if (!current()) return;
                    await journal.updateOperationSyncState(
                      running.withSyncState(state),
                      expected: running.delivery,
                      accountGeneration: account.generation,
                    );
                    if (!current()) return;
                    if (state.status ==
                        MobileProductionOperationStatus.applied) {
                      _newlyConfirmed++;
                    }
                    await reload();
                    if (!current()) return;
                    await refresh();
                    if (state.status !=
                        MobileProductionOperationStatus.applied) {
                      break;
                    }
                    latest = await journal.operationsForBatch(
                      original.clientBatchUuid,
                    );
                  }
                }
                if (current() &&
                    online() &&
                    authorized &&
                    !deferRequests &&
                    (touched.isNotEmpty || needsInventory) &&
                    reconcile != null) {
                  final refreshed = await reconcile!(owner, token, touched);
                  if (!current()) return;
                  if (refreshed) _lastInventory = _now().toUtc();
                  _inventoryRetry = refreshed
                      ? null
                      : _now().add(const Duration(minutes: 1));
                }
              },
            );
          } on MobileProductionException catch (failure) {
            if (current()) {
              _error = failure.message;
              _pauseScheduling = true;
            }
          } catch (_) {
            if (current()) {
              _error = 'Production synchronization could not be verified. Check the original journal before retrying.';
              _pauseScheduling = true;
            }
          } finally {
            if (current()) await reload();
          }
        }).whenComplete(() {
          _flight = null;
          if (!_disposed) notifyListeners();
        });
  }

  static MobileProductionOperation? _head(
    List<MobileProductionOperation> operations,
  ) {
    // Temporary rollout protection:
    // Do not deliver dependent operations following a
    // management-effective creation until rollout is enabled.
    if (operations.any((operation) => operation.hasEffectiveApplication)) {
      return null;
    }

    return operations
        .where(
          (operation) =>
              operation.syncStatus != MobileProductionOperationStatus.applied,
        )
        .firstOrNull;
  }

  static MobileProductionServerRecord? _verifiedPrefix(
    List<MobileProductionOperation> batch,
    int nextSequence,
  ) {
    MobileProductionServerRecord? record;
    for (final operation in batch.take(nextSequence - 1)) {
      if (operation.syncStatus != MobileProductionOperationStatus.applied) {
        throw invalidProductionResponse;
      }
      record = MobileProductionSyncResponse.parse(
        operation.effectiveServerResponse,
        operation,
        replayed: false,
        creation: batch.first,
        expectedProductionId: record?.id,
        expectedBatchCode: record?.batchCode,
      ).production;
    }
    return record;
  }

  bool canRetry(MobileProductionOperation operation) =>
      _current &&
      _eligible(operation, operation.operationUuid) &&
      _head(
            _recovered?.operationsByBatch[operation.clientBatchUuid] ??
                const [],
          )?.operationUuid ==
          operation.operationUuid;

  bool _eligible(MobileProductionOperation? op, String? manual) {
    if (op == null || op.hasEffectiveApplication) {
      return false;
    }
    final d = op.delivery;
    return switch (d.status) {
      MobileProductionOperationStatus.pending =>
        d.nextAttempt == null || !_now().isBefore(d.nextAttempt!),
      MobileProductionOperationStatus.synchronizing =>
        d.attempts < _maxAttempts || op.operationUuid == manual,
      MobileProductionOperationStatus.failed =>
        op.operationUuid == manual &&
            (d.errorCode == 'retry_limit' || d.errorCode == 'authorization'),
      _ => false,
    };
  }

  MobileProductionDelivery _failed(
    MobileProductionSyncFailure failure,
    int attempts,
    DateTime started,
  ) {
    final review =
        failure.kind == MobileProductionFailureKind.review ||
        failure.kind == MobileProductionFailureKind.ordering;
    final unauthorized =
        failure.kind == MobileProductionFailureKind.authorization;
    final exhausted = attempts >= _maxAttempts;
    final backoff = Duration(
      seconds: 5 * (1 << min(attempts - 1, _maxAttempts - 1)),
    );
    final delay = failure.retryAfter != null && failure.retryAfter! > backoff
        ? failure.retryAfter!
        : backoff;
    return MobileProductionDelivery(
      status: review
          ? MobileProductionOperationStatus.requiresReview
          : unauthorized || exhausted
          ? MobileProductionOperationStatus.failed
          : MobileProductionOperationStatus.pending,
      attempts: attempts,
      lastAttempt: started,
      nextAttempt: review || unauthorized || exhausted
          ? null
          : _now().toUtc().add(delay),
      conflictCode: review ? failure.code : null,
      errorCode: review
          ? failure.code
          : unauthorized
          ? 'authorization'
          : exhausted
          ? 'retry_limit'
          : failure.code,
      errorMessage: failure.message,
      serverResponse: failure.envelope,
      outcomeUncertain: !review,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

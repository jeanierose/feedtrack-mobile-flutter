import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../api/api_exception.dart';
import '../models/submission_token.dart';
import '../models/user.dart';
import '../services/api_health_service.dart';
import 'offline_lock.dart' if (dart.library.js_interop) 'offline_lock_web.dart';
import 'mobile_production_sync.dart';
import 'offline_operation.dart';
import 'offline_reads.dart';
import 'offline_store.dart';

export 'offline_operation.dart';

class OfflineSync extends ChangeNotifier {
  OfflineSync({
    required this.reads,
    required this.reachable,
    required this.authorize,
    required this.send,
    this.refresh,
    this.productionHealth,
    this.currentToken,
    this.onProductionRefresh,
    this.lifecycle,
    this.requireQueuedPreconditions = false,
    this.allowNewLegacyProduction = true,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    reads.onTransportFailure = _checkAfterRequestFailure;
    reads.onCacheRead = _notify;
  }

  final OfflineReads reads;
  final Future<bool> Function() reachable;
  final Future<String?> Function(User) authorize;
  final Future<SyncReceipt> Function(OfflineOperation) send;
  final Future<void> Function(OfflineOperation)? refresh;
  final Future<ApiHealthResult> Function()? productionHealth;
  final Future<String?> Function()? currentToken;
  final void Function(User owner, bool force)? onProductionRefresh;
  final MobileProductionSync? lifecycle;
  final bool requireQueuedPreconditions;
  final bool allowNewLegacyProduction;
  final _foreground = <String>{};
  final DateTime Function() _now;
  OfflineStore get _store => reads.store;

  static const _maxAttempts = 5;
  User? _user;
  Future<void>? _flight;
  Timer? _timer;
  bool _disposed = false;
  bool _networkAvailable = true;
  int _probeFailures = 0;

  OfflineConnection connection = OfflineConnection.checking;
  List<OfflineOperation> operations = const [];
  DateTime? lastSync;
  int productionConfirmationRevision = 0;
  String? error;
  bool get busy => _flight != null;
  bool get isOffline => connection == OfflineConnection.offline;
  int get pendingCount => operations.where((op) => op.isQueued).length;
  int get failedCount =>
      operations.where((op) => op.status == OfflineStatus.failed).length;
  int get reviewCount => operations
      .where((op) => op.status == OfflineStatus.requiresReview)
      .length;

  Future<void> select(User? user) async {
    if (user?.isApproved != true || user?.isMobileRole != true) user = null;
    final previous = reads.scope;
    final scope = user == null ? null : OfflineReads.scopeFor(user);
    if (scope == previous) return;
    _user = user;
    reads.select(user);
    lifecycle?.select(user);
    _timer?.cancel();
    _probeFailures = 0;
    operations = const [];
    lastSync = null;
    error = null;
    _notify();
    if (previous != null) {
      try {
        await _store.clearSnapshots(previous);
      } catch (_) {
        // The prior account remains isolated even when storage cannot be cleared.
      }
    }
    if (scope != null) await _reload(scope);
    await lifecycle?.reload();
  }

  Future<void> _reload(String scope) async {
    try {
      final local = await _store.operations(scope);
      final latest = await _store.lastSync(scope);
      if (reads.scope != scope || _disposed) return;
      operations =
          _decodeOperations(local)
              .where((entry) => !_foreground.contains(entry.id))
              .toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      lastSync = latest;
      _notify();
    } catch (_) {
      if (reads.scope == scope) {
        error = 'FeedTrack could not read local synchronization data.';
        _notify();
      }
    }
  }

  Future<OfflineOperation> submit(OfflineKind kind, Json payload) async {
    if (kind == OfflineKind.batch) return submitProduction(payload);
    final scope = _requireScope();
    final generation = reads.generation;
    if (_user?.role != kind.role || _user?.isApproved != true) {
      throw StateError('The active account cannot submit this transaction.');
    }
    final token = payload['submission_token'] ?? newSubmissionToken();
    final savedPayload = (jsonDecode(
      jsonEncode({...payload, 'submission_token': token}),
    ) as Map).cast<String, Object?>();
    late OfflineOperation op;
    await withOfflineLock(scope, () async {
      if (!_selected(scope, generation)) throw _accountChanged;
      final existing = _findSubmission(
        _decodeOperations(await _store.operations(scope)),
        kind,
        token,
        savedPayload,
      );
      if (!_selected(scope, generation)) throw _accountChanged;
      if (existing != null) {
        op = existing;
        return;
      }
      op = OfflineOperation(
        id: newSubmissionToken(),
        kind: kind,
        payload: savedPayload,
        createdAt: _now(),
      );
      await _save(scope, op);
    });
    if (_selected(scope, generation) && op.isQueued && !isOffline) {
      await check();
      if (_selected(scope, generation) &&
          connection == OfflineConnection.online &&
          (await _store.operation(scope, op.id))?['attempts'] == 0 &&
          (await _store.operation(scope, op.id))?['status'] ==
              OfflineStatus.pending.name) {
        await check();
      }
    }
    if (!_selected(scope, generation)) throw _accountChanged;
    return OfflineOperation.fromJson(
      (await _store.operation(scope, op.id)) ?? op.toJson(),
    );
  }

  static const _accountChanged = ApiException(
    'The active account changed.',
    statusCode: 401,
  );

  bool _selected(String scope, int generation) =>
      !_disposed && reads.scope == scope && reads.generation == generation;

  List<OfflineOperation> _decodeOperations(List<Json> rows) {
    final result = <OfflineOperation>[];
    for (final row in rows) {
      try {
        final op = OfflineOperation.fromJson(row);
        result.add(
          op.supported
              ? op
              : op.change(
                  OfflineStatus.requiresReview,
                  errorCode: 'unsupported_payload',
                  error: 'This draft uses an unsupported version. It was not submitted.',
                ),
        );
      } catch (_) {
        error = 'Some saved queue records could not be read and were not submitted.';
      }
    }
    return result;
  }

  OfflineOperation? _findSubmission(
    List<OfflineOperation> operations,
    OfflineKind kind,
    Object key,
    Json payload,
  ) {
    for (final existing in operations.where((entry) => entry.kind == kind)) {
      if (existing.priorPayloads.any(
        (body) => body['submission_token'] == key,
      )) {
        throw const ApiException(
          'This submission has already been superseded by a reviewed draft.',
          statusCode: 409,
        );
      }
      if (existing.payload['submission_token'] == key) {
        if (jsonEncode(_canonical(existing.payload)) !=
            jsonEncode(_canonical(payload))) {
          throw const ApiException(
            'This submission key is already in use for different details.',
            statusCode: 409,
          );
        }
        return existing;
      }
    }
    return null;
  }

  static Object? _canonical(Object? value) => switch (value) {
    Map() => {
      for (final key in value.keys.cast<String>().toList()..sort())
        key: _canonical(value[key]),
    },
    List() => value.map(_canonical).toList(),
    _ => value,
  };

  bool _hasPreconditions(OfflineOperation operation) =>
      switch (operation.kind) {
        OfflineKind.batch =>
          (operation.lastAttempt != null &&
                  operation.payload['actual_output_kg'] == null) ||
              (operation.payload['formula_version'] is String &&
                  RegExp(
                    r'^[a-f0-9]{64}$',
                  ).hasMatch(operation.payload['formula_version'] as String)),
        OfflineKind.sale || OfflineKind.customerOrder =>
          operation.payload['offline_expectations'] is Map,
        OfflineKind.serviceRequest => true,
      };

  String _productionLock(String scope, Object? key) => '$scope/production/$key';

  Future<OfflineOperation> submitProduction(
    Json payload, {
    bool requireFormulaVersionForDraft = false,
  }) async {
    final scope = _requireScope();
    final generation = reads.generation;
    final owner = _user;
    if (owner?.role != OfflineKind.batch.role || owner?.isApproved != true) {
      throw const ApiException(
        'This account cannot record production.',
        statusCode: 403,
      );
    }

    final key = payload['submission_token'] ?? newSubmissionToken();
    final body = (jsonDecode(
      jsonEncode({...payload, 'submission_token': key}),
    ) as Map).cast<String, Object?>();
    late OfflineOperation result;
    await withOfflineLock(_productionLock(scope, key), () async {
      if (!_selected(scope, generation)) throw _accountChanged;
      final existing = _findSubmission(
        _decodeOperations(await _store.operations(scope)),
        OfflineKind.batch,
        key,
        body,
      );
      if (!_selected(scope, generation)) throw _accountChanged;
      if (existing == null && !allowNewLegacyProduction) {
        throw const ApiException(
          'Use Create Production Batch in the Production Lifecycle workspace.',
          code: 'legacy_production_disabled',
          statusCode: 409,
        );
      }
      if (existing != null && !existing.isQueued) {
        result = existing;
        return;
      }
      final probe = productionHealth;
      final health = probe == null
          ? (await reachable()
                ? const ApiHealthResult.connected()
                : const ApiHealthResult.unreachable(
                    'FeedTrack is unavailable.',
                  ))
          : await probe();
      if (!_selected(scope, generation)) throw _accountChanged;
      final op =
          existing ??
          OfflineOperation(
            id: newSubmissionToken(),
            kind: OfflineKind.batch,
            payload: body,
            createdAt: _now(),
          );
      if (health.isUnreachable) {
        final verify = reads.verifyOfflineProduction;
        if (existing == null && verify != null) {
          final feedId = body['feed_id'];
          final formulaId = body['formula_id'];
          final revision = body['formula_version'];
          if (feedId is! int ||
              formulaId is! int ||
              revision is! String ||
              !await verify(feedId, formulaId, revision)) {
            throw const ApiException(
              'Connect to FeedTrack and refresh production data before saving a new offline batch.',
              code: 'formula_refresh_required',
            );
          }
          if (!_selected(scope, generation)) throw _accountChanged;
        }
        if (existing == null &&
            requireFormulaVersionForDraft &&
            body['formula_version'] == null) {
          throw const ApiException(
            'Connect to FeedTrack and load the current recipe before saving this offline batch.',
          );
        }
        if (existing == null) await _save(scope, op);
        _transportLost();
        result = op;
        return;
      }
      if (!health.isConnected) throw ApiException(health.message);
      _setConnection(OfflineConnection.online);

      final token = await (currentToken?.call() ?? authorize(owner!));
      if (token == null || token.isEmpty || !_selected(scope, generation)) {
        throw const ApiException(
          'Sign in again to record production.',
          statusCode: 401,
        );
      }
      _foreground.add(op.id);
      try {
        await _attempt(scope, op, token, foreground: true);
        result = OfflineOperation.fromJson(
          (await _store.operation(scope, op.id))!,
        );
      } finally {
        _foreground.remove(op.id);
        await _reload(scope);
      }
    });
    _schedule();
    return result;
  }

  Future<void> retry(OfflineOperation operation) async {
    final scope = _requireScope();
    await withOfflineLock(scope, () async {
      final op = await _lookup(scope, operation.id);
      if (op.status == OfflineStatus.failed &&
          (op.errorCode == 'retry_limit' ||
              op.errorCode == 'authorization' ||
              op.errorCode == 'server_failure')) {
        await _save(scope, op.change(OfflineStatus.pending, attempts: 0));
      }
    });
    await check(resetProbeFailures: true);
  }

  Future<void> acceptReview(
    OfflineOperation operation,
    Json expectations,
  ) async {
    final scope = _requireScope();
    await withOfflineLock(scope, () async {
      final op = await _lookup(scope, operation.id);
      if (op.status != OfflineStatus.requiresReview ||
          op.errorCode != 'offline_conflict' ||
          op.payload['submission_token'] !=
              operation.payload['submission_token']) {
        throw StateError('The operation no longer needs this review.');
      }
      // A 409 conflict is returned before any write. Explicit review creates a new submission.
      await _save(
        scope,
        op.change(
          OfflineStatus.pending,
          attempts: 0,
          replacement: {
            ...op.payload,
            'offline_expectations': expectations,
            'submission_token': newSubmissionToken(),
          },
        ),
      );
    });
    await check(resetProbeFailures: true);
  }

  Future<void> discard(OfflineOperation operation) async {
    final scope = _requireScope();
    await withOfflineLock(scope, () async {
      final op = await _lookup(scope, operation.id);
      if (!op.canDiscard) {
        throw StateError(
          'Confirm the server outcome before removing this operation.',
        );
      }
      await _store.removeOperation(scope, op.id);
      await _reload(scope);
    });
  }

  Future<OfflineOperation> _lookup(String scope, String id) async {
    final row = await _store.operation(scope, id);
    if (reads.scope != scope || row == null) {
      throw StateError('The operation is no longer available.');
    }
    return _decodeOperations([row]).single;
  }

  Future<void> _save(String scope, OfflineOperation op) async {
    await _store.saveOperation(scope, op.id, op.toJson());
    await _reload(scope);
  }

  String _requireScope() =>
      reads.scope ??
      (throw StateError('Sign in to access offline transactions.'));

  Future<void> networkChanged(bool available) async {
    _networkAvailable = available;
    reads.networkAvailable = available;
    if (!available) {
      _timer?.cancel();
      _setConnection(OfflineConnection.offline);
      return;
    }
    await check(resetProbeFailures: true);
  }

  Future<void> check({
    bool resetProbeFailures = false,
    String? retryProductionOperation,
  }) {
    if (_disposed || !_networkAvailable) return Future.value();
    if (resetProbeFailures) _probeFailures = 0;
    if (_flight case final active?) return active;
    final generation = reads.generation;
    return _flight =
        Future<void>.microtask(() => _check(retryProductionOperation))
            .whenComplete(() {
              _flight = null;
              _notify();
              _schedule();
              if (reads.scope != null && generation != reads.generation) {
                unawaited(check());
              }
            });
  }

  Future<void> _check(String? retryProductionOperation) async {
    error = null;
    final needsRevalidation = connection != OfflineConnection.online;
    if (needsRevalidation) _setConnection(OfflineConnection.checking);
    try {
      if (!await OfflineReads.live(reachable)
              .timeout(const Duration(seconds: 12)) ||
          !_networkAvailable) {
        _probeFailures++;
        error = _networkAvailable
            ? 'Cannot reach FeedTrack. Check the server address and try again.'
            : null;
        _setConnection(
          _networkAvailable
              ? OfflineConnection.unavailable
              : OfflineConnection.offline,
        );
        return;
      }
      _setConnection(OfflineConnection.online);
      final selected = reads.scope;
      final user = _user;
      if (selected == null || user == null || _disposed) {
        _probeFailures = 0;
        return;
      }

      final generation = reads.generation;
      final previousSync = lastSync;

      await withOfflineLock(
        selected,
        () => _drain(selected, user, needsRevalidation),
      );

      if (!isOffline) {
        _probeFailures = 0;
      }

      if (_selected(selected, generation) &&
          _networkAvailable &&
          connection == OfflineConnection.online &&
          user.role == User.roleProductionStaff &&
          user.isApproved) {
        await lifecycle?.run(user, retryOperation: retryProductionOperation);
        if (!_selected(selected, generation) ||
            !_networkAvailable ||
            isOffline) {
          return;
        }
        if ((lifecycle?.newlyConfirmed ?? 0) > 0) {
          productionConfirmationRevision++;
        }
        onProductionRefresh?.call(
          user,
          needsRevalidation ||
              previousSync != lastSync ||
              (lifecycle?.newlyConfirmed ?? 0) > 0,
        );
      }
    } on TimeoutException {
      _probeFailures++;
      error = 'FeedTrack did not answer in time. Try checking the connection again.';
      _setConnection(
        _networkAvailable
            ? OfflineConnection.unavailable
            : OfflineConnection.offline,
      );
    } on ApiException catch (failure) {
      _probeFailures++;
      error = failure.message;
      if (_networkAvailable && connection == OfflineConnection.checking) {
        _setConnection(OfflineConnection.unavailable);
      }
    } catch (_) {
      if (!_disposed) {
        error = 'FeedTrack could not complete synchronization. Try again.';
        if (connection == OfflineConnection.checking) {
          _setConnection(
            _networkAvailable
                ? OfflineConnection.unavailable
                : OfflineConnection.offline,
          );
        }
        _notify();
      }
    }
  }

  Future<void> _drain(String scope, User owner, bool needsRevalidation) async {
    final generation = reads.generation;
    if (!_selected(scope, generation)) return;
    final rows = _decodeOperations(await _store.operations(scope))
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final ready = rows
        .where((op) => op.isQueued)
        .takeWhile((op) => !(op.nextAttempt?.isAfter(_now()) ?? false))
        .toList();
    final refreshable = rows.where(
      (op) =>
          op.supported &&
          op.status == OfflineStatus.synced &&
          op.refreshPending &&
          op.serverId != null,
    );
    if (ready.isEmpty && refreshable.isEmpty && !needsRevalidation) {
      await _reload(scope);
      return;
    }

    String? token;
    ApiException? denied;
    try {
      token = await OfflineReads.live(() => authorize(owner));
    } on ApiException catch (failure) {
      if (failure.transportFailure && failure.statusCode == null) {
        _transportLost();
        return;
      }
      if (failure.statusCode == 401 || failure.statusCode == 403) {
        denied = failure;
      } else {
        rethrow;
      }
    }
    if (!_selected(scope, generation)) return;
    if (token == null || token.isEmpty) {
      for (final op in ready) {
        await _save(
          scope,
          op.change(
            OfflineStatus.failed,
            errorCode: 'authorization',
            error:
                denied?.message ??
                'Sign in again to synchronize this operation.',
          ),
        );
      }
      return;
    }
    for (final op in ready) {
      if (!_selected(scope, generation) || !_networkAvailable) return;
      if (op.kind.role != owner.role) {
        await _save(
          scope,
          op.change(
            OfflineStatus.requiresReview,
            errorCode: 'role_mismatch',
            error: 'This draft does not belong to the current role and was not submitted.',
          ),
        );
        continue;
      }
      if (requireQueuedPreconditions &&
          op.kind == OfflineKind.batch &&
          op.lastAttempt == null &&
          op.payload['actual_output_kg'] == null) {
        await _save(
          scope,
          op.change(
            OfflineStatus.requiresReview,
            errorCode: 'missing_precondition',
            error: 'This older draft has no measured output. Open a new production entry and record the measured quantities.',
          ),
        );
        continue;
      }
      if (requireQueuedPreconditions && !_hasPreconditions(op)) {
        await _save(
          scope,
          op.change(
            OfflineStatus.requiresReview,
            errorCode: 'missing_precondition',
            error: op.lastAttempt == null
                ? 'The saved recipe or catalog snapshot is missing. Prepare a new draft from current data.'
                : 'The saved recipe or catalog snapshot is missing. Verify the original submission in FeedTrack before creating another.',
          ),
        );
        continue;
      }
      if (op.attempts >= _maxAttempts) {
        await _save(
          scope,
          op.change(
            OfflineStatus.failed,
            errorCode: 'retry_limit',
            error: 'The last server outcome is unavailable. Retry to check this submission.',
          ),
        );
        continue;
      }
      if (op.kind == OfflineKind.batch) {
        var proceed = true;
        await withOfflineLock(
          _productionLock(scope, op.payload['submission_token']),
          () async {
            final row = await _store.operation(scope, op.id);
            if (row == null || !_selected(scope, generation)) return;
            final latest = OfflineOperation.fromJson(row);
            if (latest.isQueued &&
                !(latest.nextAttempt?.isAfter(_now()) ?? false)) {
              proceed = await _attempt(scope, latest, token!);
            }
          },
        );
        if (!proceed) return;
      } else if (!await _attempt(scope, op, token)) {
        return;
      }
    }
    for (final op in refreshable) {
      if (!_selected(scope, generation) || !_networkAvailable) return;
      await _refreshConfirmed(scope, op, token);
    }
    await _reload(scope);
  }

  Future<bool> _attempt(
    String scope,
    OfflineOperation op,
    String token, {
    bool foreground = false,
  }) async {
    final running = op.change(
      OfflineStatus.synchronizing,
      attempts: op.attempts + 1,
      lastAttempt: _now(),
    );
    await _save(scope, running);

    SyncReceipt result;
    try {
      result = await OfflineReads.live(() => send(running), token: token);
      if (result.id <= 0) {
        throw const FormatException(
          'Laravel did not return a valid saved identifier.',
        );
      }
    } on ApiException catch (failure) {
      final code = failure.statusCode;
      if (foreground &&
          op.kind == OfflineKind.batch &&
          code != null &&
          code >= 500) {
        await _save(
          scope,
          running.change(
            OfflineStatus.failed,
            error: failure.message,
            errorCode: 'server_failure',
          ),
        );
        return true;
      }
      if (failure == ApiException.invalidResponse ||
          failure.transportFailure ||
          code == 408 ||
          code == 429 ||
          (code != null && code >= 500)) {
        await _recordRetry(
          scope,
          running,
          failure.message,
          retryAfter: failure.retryAfter,
        );
        if (!foreground &&
            (failure.transportFailure || (code != null && code >= 500))) {
          _transportLost();
        }
        return false;
      }
      final review = code == 409 || code == 400 || code == 422 || code == 404;
      final authorization = code == 401 || code == 403;
      await _save(
        scope,
        running.change(
          review ? OfflineStatus.requiresReview : OfflineStatus.failed,
          error: failure.message,
          errorCode: authorization
              ? 'authorization'
              : failure.code ??
                    (code == 409
                        ? 'conflict'
                        : code == 400 || code == 422
                        ? 'validation'
                        : null),
        ),
      );
      return !authorization;
    } on FormatException {
      await _recordRetry(
        scope,
        running,
        'FeedTrack did not return a valid confirmation.',
      );
      return false;
    } catch (_) {
      // An unexpected failure cannot determine whether the request committed.
      await _recordRetry(
        scope,
        running,
        'FeedTrack could not confirm the server outcome.',
      );
      return false;
    }

    final confirmed = running.change(
      OfflineStatus.synced,
      result: result,
      refreshPending: refresh != null,
    );
    await _save(scope, confirmed);
    await _store.markSync(scope, _now());
    await _reload(scope);

    if (!foreground && reads.scope == scope) {
      await _refreshConfirmed(scope, confirmed, token);
    }

    final owner = _user;

    if (foreground &&
        op.kind == OfflineKind.batch &&
        !_disposed &&
        reads.scope == scope &&
        _networkAvailable &&
        connection == OfflineConnection.online &&
        owner != null &&
        owner.role == User.roleProductionStaff &&
        owner.isApproved) {
      onProductionRefresh?.call(owner, true);
    }

    return true;
  }

  Future<void> _refreshConfirmed(
    String scope,
    OfflineOperation op,
    String token,
  ) async {
    final refreshSaved = refresh;
    if (!op.refreshPending || refreshSaved == null) return;
    try {
      await OfflineReads.live(() => refreshSaved(op), token: token);
      await _save(scope, op.withRefreshedData());
    } catch (_) {
      // Keep the confirmed record and retry only reads on the next sync trigger.
    }
  }

  Future<void> _recordRetry(
    String scope,
    OfflineOperation running,
    String message, {
    Duration? retryAfter,
  }) async {
    final exhausted = running.attempts >= _maxAttempts;
    final backoff = Duration(seconds: 5 * (1 << (running.attempts - 1)));
    final delay = retryAfter != null && retryAfter > backoff
        ? retryAfter
        : backoff;
    await _save(
      scope,
      running.change(
        exhausted ? OfflineStatus.failed : OfflineStatus.pending,
        error: message,
        errorCode: exhausted ? 'retry_limit' : null,
        nextAttempt: exhausted ? null : _now().add(delay),
      ),
    );
  }

  void _transportLost() {
    if (!_networkAvailable) {
      _setConnection(OfflineConnection.offline);
      return;
    }
    _checkAfterRequestFailure();
  }

  void _checkAfterRequestFailure() {
    if (_disposed ||
        !_networkAvailable ||
        _flight != null ||
        _timer?.isActive == true) {
      return;
    }
    _timer = Timer(const Duration(seconds: 2), check);
  }

  void _setConnection(OfflineConnection state) {
    if (_disposed) return;
    connection = state;
    reads.backendReachable = state == OfflineConnection.online;
    reads.offline =
        state == OfflineConnection.offline ||
        (state == OfflineConnection.checking && reads.offline);
    _notify();
  }

  void _schedule() {
    _timer?.cancel();
    if (_disposed || !_networkAvailable || _user == null) return;
    if ((connection == OfflineConnection.offline || _probeFailures > 0) &&
        _probeFailures < _maxAttempts) {
      final seconds = min(120, 5 * (1 << min(_probeFailures, _maxAttempts)));
      _timer = Timer(Duration(seconds: seconds), check);
      return;
    }
    if (_probeFailures > 0) return;
    if (connection != OfflineConnection.online) return;
    final head = operations.reversed.where((op) => op.isQueued).firstOrNull;
    final legacyRetry = head?.nextAttempt;
    final lifecycleRetry = lifecycle?.nextAttempt;
    final retry =
        lifecycleRetry != null &&
            (legacyRetry == null || lifecycleRetry.isBefore(legacyRetry))
        ? lifecycleRetry
        : legacyRetry;
    if (retry == null) return;
    final next = retry.difference(_now()).inMilliseconds;
    _timer = Timer(Duration(milliseconds: max(250, next)), check);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    reads.onTransportFailure = null;
    reads.onCacheRead = null;
    super.dispose();
  }
}

import 'dart:convert';

import '../models/mobile_production_batch.dart';
import '../models/mobile_production_operation.dart';
import '../models/mobile_production_conflict_review.dart';
import '../models/mobile_production_status.dart';
import '../models/user.dart';
import 'offline_lock.dart' if (dart.library.js_interop) 'offline_lock_web.dart';
import 'offline_reads.dart';
import 'offline_store.dart';

typedef _Account = ({String scope, int generation});

Future<void> withProductionJournalLock(
  String scope,
  Future<void> Function() body,
) => withOfflineLock('$scope/production-lifecycle', body);
typedef _Recovered = ({
  MobileProductionBatch batch,
  List<MobileProductionOperation> operations,
});
typedef _Journal = ({
  Map<String, _Recovered> batches,
  Map<String, MobileProductionOperation> operations,
  List<MobileProductionRecoveryIssue> issues,
});

enum MobileProductionRecoveryReason {
  malformedRecord,
  unsupportedVersion,
  sequenceConflict,
}

class MobileProductionRecoveryIssue {
  const MobileProductionRecoveryIssue({
    required this.recordKey,
    required this.clientBatchUuid,
    required this.reason,
  });

  final String recordKey;
  final String? clientBatchUuid;
  final MobileProductionRecoveryReason reason;
}

class MobileProductionRecovery {
  MobileProductionRecovery(
    Iterable<MobileProductionBatch> batches,
    Iterable<MobileProductionRecoveryIssue> issues,
    Map<String, List<MobileProductionOperation>> operations,
  ) : batches = List.unmodifiable(batches),
      issues = List.unmodifiable(issues),
      operationsByBatch = Map.unmodifiable(operations);

  final List<MobileProductionBatch> batches;
  final List<MobileProductionRecoveryIssue> issues;
  final Map<String, List<MobileProductionOperation>> operationsByBatch;
}

class MobileProductionStore {
  MobileProductionStore({required this.reads, required this.currentUser});

  final OfflineReads reads;
  final User? Function() currentUser;
  static const _table = OfflineTable.productionLifecycleOperations;
  static const _accountChanged = MobileProductionException(
    'account_changed',
    'The active account changed.',
  );
  static const _review = MobileProductionException(
    'journal_requires_review',
    'This production journal contains records that require review.',
  );
  static const _writeFailed = MobileProductionException(
    'recording_unconfirmed',
    'FeedTrack could not confirm the local write. Reopen the batch before retrying.',
  );
  static const _journalUnavailable = MobileProductionException(
    'journal_unavailable',
    'FeedTrack could not open the local production journal on this device.',
  );

  _Account _account() {
    final user = currentUser();
    if (user == null ||
        !user.isApproved ||
        user.id <= 0 ||
        user.role != User.roleProductionStaff) {
      throw const MobileProductionException(
        'ineligible_account',
        'Only approved Production Staff can access the local production journal.',
      );
    }
    final scope = OfflineReads.scopeFor(user);
    if (scope != reads.scope) throw _accountChanged;
    return (scope: scope, generation: reads.generation);
  }

  void _check(_Account account) {
    if (reads.generation != account.generation ||
        reads.scope != account.scope) {
      throw _accountChanged;
    }
    final user = currentUser();
    if (user == null ||
        !user.isApproved ||
        OfflineReads.scopeFor(user) != account.scope) {
      throw _accountChanged;
    }
  }

  String _key(MobileProductionOperation operation) =>
      '${operation.clientBatchUuid}/${operation.sequenceNumber}';

  Future<MobileProductionRecovery> recover() => _forAccount((journal) {
    final batches =
        journal.batches.values.map((result) => result.batch).toList()
          ..sort((left, right) {
            final latest = right.updatedAt.compareTo(left.updatedAt);
            return latest != 0
                ? latest
                : left.clientBatchUuid.compareTo(right.clientBatchUuid);
          });
    return MobileProductionRecovery(batches, journal.issues, {
      for (final entry in journal.batches.entries)
        entry.key: entry.value.operations,
    });
  });

  Future<List<MobileProductionBatch>> batches() async =>
      (await recover()).batches;

  Future<MobileProductionBatch?> batch(String clientBatchUuid) =>
      _forAccount((journal) {
        _requireHealthy(journal, clientBatchUuid);
        return journal.batches[clientBatchUuid]?.batch;
      });

  Future<List<MobileProductionOperation>> operationsForBatch(
    String clientBatchUuid,
  ) => _forAccount((journal) {
    _requireHealthy(journal, clientBatchUuid);
    return journal.batches[clientBatchUuid]?.operations ?? const [];
  });

  Future<List<MobileProductionOperation>> allOperations() =>
      _forAccount((journal) {
        _requireHealthy(journal, null);
        return List.unmodifiable(
          journal.batches.values.expand((result) => result.operations),
        );
      });

  Future<MobileProductionOperation?> operation(String operationUuid) =>
      _forAccount((journal) {
        final result = journal.operations[operationUuid];
        _requireHealthy(journal, result?.clientBatchUuid);
        return result;
      });

  String _reviewKey(String operationUuid) =>
      'production_conflict_review_v1:$operationUuid';

  Future<MobileProductionConflictReview?> _readReview(
    _Account account,
    MobileProductionOperation operation,
  ) async {
    _check(account);

    final key = _reviewKey(operation.operationUuid);
    final Map<String, Json?> records;

    try {
      records = await reads.store.storage.keyedRows(
        OfflineTable.metadata,
        account.scope,
      );
    } catch (_) {
      _check(account);
      throw _journalUnavailable;
    }

    _check(account);

    // A missing record is different from an existing
    // record whose JSON could not be decoded.
    if (!records.containsKey(key)) {
      return null;
    }

    final row = records[key];

    if (row == null) {
      throw _review;
    }

    if (row['storage_version'] != 1 ||
        row['account_scope'] != account.scope ||
        row['operation_uuid'] != operation.operationUuid) {
      throw _review;
    }

    try {
      return MobileProductionConflictReview.parse(row['response'], operation);
    } on FormatException {
      throw _review;
    } on TypeError {
      throw _review;
    }
  }

  Future<MobileProductionConflictReview?> conflictReview(
    String operationUuid,
  ) async {
    final account = _account();

    if (!isMobileProductionUuid(operationUuid)) {
      throw _review;
    }

    final journal = await _read(account);

    _check(account);

    final operation = journal.operations[operationUuid];

    if (operation == null) {
      return null;
    }

    _requireHealthy(journal, operation.clientBatchUuid);

    final result = await _readReview(account, operation);

    _check(account);

    return result;
  }

  Future<MobileProductionConflictReview> saveConflictReview(
    MobileProductionOperation original,
    MobileProductionConflictReview incoming, {
    required int accountGeneration,
  }) async {
    final account = _account();

    if (account.generation != accountGeneration ||
        original.accountScope != account.scope ||
        incoming.accountScope != account.scope) {
      throw _accountChanged;
    }

    late MobileProductionConflictReview result;

    await _locked(account, () async {
      final journal = await _read(account);

      _check(account);

      _requireHealthy(journal, original.clientBatchUuid);

      final operation = journal.operations[original.operationUuid];

      if (operation == null ||
          !operation.sameRequest(original) ||
          operation.deliveryStatus !=
              MobileProductionOperationStatus.requiresReview ||
          operation.delivery.serverResponse == null) {
        throw _review;
      }

      final MobileProductionConflictReview verified;

      try {
        verified = MobileProductionConflictReview.parse(
          incoming.toJson(),
          operation,
        );
      } on FormatException {
        throw _review;
      } on TypeError {
        throw _review;
      }

      final previous = await _readReview(account, operation);

      if (previous != null) {
        // A stale response must not overwrite a newer review.
        if (verified.revision < previous.revision) {
          result = previous;
          return;
        }

        // Identical revisions must contain identical evidence.
        if (verified.revision == previous.revision) {
          if (!sameReviewJson(previous.toJson(), verified.toJson())) {
            throw _review;
          }

          result = previous;
          return;
        }

        // Terminal decisions must never be silently replaced.
        if (previous.isRejected || previous.isResolved) {
          throw _review;
        }

        if (previous.reviewedAt != null &&
            verified.reviewedAt != null &&
            verified.reviewedAt!.isBefore(previous.reviewedAt!)) {
          throw _review;
        }

        if (verified.resolutionUuid != null &&
            verified.resolutionUuid == previous.resolutionUuid) {
          throw _review;
        }
      }

      final key = _reviewKey(operation.operationUuid);

      final data = <String, Object?>{
        'storage_version': 1,
        'account_scope': account.scope,
        'operation_uuid': operation.operationUuid,
        'response': verified.toJson(),
      };

      _check(account);

      try {
        await reads.store.storage.write(
          OfflineTable.metadata,
          account.scope,
          key,
          data,
        );

        _check(account);

        final persisted = await reads.store.storage.read(
          OfflineTable.metadata,
          account.scope,
          key,
        );

        _check(account);

        if (persisted == null || !sameReviewJson(persisted, data)) {
          throw _writeFailed;
        }

        final confirmed = await _readReview(account, operation);

        if (confirmed == null ||
            !sameReviewJson(confirmed.toJson(), verified.toJson())) {
          throw _writeFailed;
        }

        result = confirmed;
      } on MobileProductionException {
        rethrow;
      } catch (_) {
        _check(account);
        throw _writeFailed;
      }
    });

    _check(account);

    return result;
  }

  Future<T> _forAccount<T>(T Function(_Journal) read) async {
    final account = _account();
    final journal = await _read(account);
    _check(account);
    return read(journal);
  }

  Future<MobileProductionBatch> appendOperation(
    MobileProductionOperation operation,
  ) => record(operation.clientBatchUuid, (_, _) async => operation);

  /// Uses a scope-wide lock so UUID checks also cover other batches in the scope.
  Future<MobileProductionBatch> record(
    String clientBatchUuid,
    Future<MobileProductionOperation> Function(
      MobileProductionBatch?,
      MobileProductionOperation?,
    )
    prepare,
  ) async {
    final account = _account();
    if (!isMobileProductionUuid(clientBatchUuid)) {
      throw const MobileProductionException(
        'invalid_batch',
        'The local batch identifier is invalid.',
      );
    }
    late MobileProductionBatch result;
    await _locked(account, () async {
      final journal = await _read(account);
      _check(account);
      _requireHealthy(journal, clientBatchUuid);
      final existing = journal.batches[clientBatchUuid];
      final next = await prepare(existing?.batch, existing?.operations.first);
      _check(account);
      if (next.accountScope != account.scope ||
          next.clientBatchUuid != clientBatchUuid) {
        throw _accountChanged;
      }
      final duplicate = journal.operations[next.operationUuid];
      if (duplicate != null) {
        if (!duplicate.sameRequest(next)) {
          throw const MobileProductionException(
            'operation_uuid_conflict',
            'That operation identifier is already in use.',
          );
        }
        result = existing!.batch;
        return;
      }
      if (next.sequenceNumber != (existing?.batch.nextLocalSequence ?? 1)) {
        throw const MobileProductionException(
          'invalid_sequence',
          'The operation must follow the last recorded action.',
        );
      }
      if (next.action.previousStatus != existing?.batch.localStatus ||
          existing?.batch.requiresReview == true ||
          existing?.operations.any(
                (operation) => operation.hasEffectiveApplication,
              ) ==
              true) {
        throw const MobileProductionException(
          'invalid_transition',
          'This production action is unavailable in the current batch state.',
        );
      }
      if (existing != null &&
          next.deviceRecordedAt.isBefore(existing.batch.updatedAt)) {
        throw const MobileProductionException(
          'clock_moved_backward',
          'The device clock is earlier than the last recorded action. Check the clock before retrying.',
        );
      }
      if (next.syncStatus != MobileProductionOperationStatus.pending ||
          next.delivery.attempts != 0) {
        throw const MobileProductionException(
          'invalid_delivery',
          'New production operations must be pending.',
        );
      }
      final projected = _project([...?existing?.operations, next]);
      await _write(account, next, insertOnly: true);
      result = projected;
    });
    _check(account);
    return result;
  }

  Future<void> updateOperationSyncState(
    MobileProductionOperation replacement, {
    MobileProductionDelivery? expected,
    int? accountGeneration,
  }) async {
    final account = _account();
    if (replacement.accountScope != account.scope ||
        (accountGeneration != null &&
            accountGeneration != account.generation)) {
      throw _accountChanged;
    }
    await _locked(account, () async {
      final journal = await _read(account);
      _requireHealthy(journal, replacement.clientBatchUuid);
      final original = journal.operations[replacement.operationUuid];
      if (original == null || !original.sameRequest(replacement)) {
        throw const MobileProductionException(
          'immutable_operation',
          'Only delivery metadata can change on a recorded production operation.',
        );
      }
      if (jsonEncode(original.delivery.toJson()) ==
          jsonEncode(replacement.delivery.toJson())) {
        return;
      }

      final recordedConflict =
          original.deliveryStatus ==
              MobileProductionOperationStatus.requiresReview &&
          original.delivery.serverResponse != null &&
          const {
            'insufficient_raw_material_stock',
            'lifecycle_validation_failed',
            'required_record_unavailable',
          }.contains(original.delivery.conflictCode);

      if (recordedConflict) {
        throw const MobileProductionException(
          'immutable_conflict_receipt',
          'A recorded server conflict must be resolved through management review.',
        );
      }

      if (original.syncStatus == MobileProductionOperationStatus.applied ||
          replacement.delivery.attempts < original.delivery.attempts ||
          (expected != null &&
              jsonEncode(expected.toJson()) !=
                  jsonEncode(original.delivery.toJson()))) {
        throw const MobileProductionException(
          'invalid_delivery',
          'Delivery metadata is older than the recorded result.',
        );
      }
      final batch = journal.batches[replacement.clientBatchUuid]!;
      _project([
        for (final item in batch.operations)
          item.operationUuid == replacement.operationUuid ? replacement : item,
      ]);
      await _write(account, replacement, insertOnly: false);
    });
    _check(account);
  }

  Future<void> _locked(_Account account, Future<void> Function() work) async {
    try {
      // Legacy queue writers already serialize on the account lock. Acquire
      // it first so allocation and journal append observe the same queue.
      await withOfflineLock(
        account.scope,
        () => withProductionJournalLock(account.scope, work),
      );
    } on StateError {
      _check(account);
      throw _journalUnavailable;
    }
  }

  Future<void> _write(
    _Account account,
    MobileProductionOperation operation, {
    required bool insertOnly,
  }) async {
    _check(account);
    final key = _key(operation);
    final data = operation.toJson();
    try {
      await reads.store.storage.write(
        _table,
        account.scope,
        key,
        data,
        insertOnly: insertOnly,
      );
      _check(account);
      final stored = await reads.store.storage.read(_table, account.scope, key);
      _check(account);
      if (stored == null || jsonEncode(stored) != jsonEncode(data)) {
        throw _writeFailed;
      }
    } on MobileProductionException {
      rethrow;
    } catch (_) {
      _check(account);
      throw _writeFailed;
    }
  }

  Future<_Journal> _read(_Account account) async {
    _check(account);
    final Map<String, Json?> rows;
    try {
      rows = await reads.store.storage.keyedRows(_table, account.scope);
    } catch (_) {
      _check(account);
      throw _journalUnavailable;
    }
    _check(account);
    final issues = <MobileProductionRecoveryIssue>[];
    final operations = <String, MobileProductionOperation>{};
    final grouped = <String, List<MobileProductionOperation>>{};
    final damagedBatches = <String>{};

    for (final entry in rows.entries) {
      final prefix = entry.key.split('/').first;
      final batchId = isMobileProductionUuid(prefix) ? prefix : null;
      final row = entry.value;
      if (row?['version'] is int &&
          row!['version'] != MobileProductionOperation.serializationVersion) {
        issues.add(
          MobileProductionRecoveryIssue(
            recordKey: entry.key,
            clientBatchUuid: batchId,
            reason: MobileProductionRecoveryReason.unsupportedVersion,
          ),
        );
        if (batchId != null) damagedBatches.add(batchId);
        continue;
      }
      try {
        if (row == null) throw const FormatException('Unreadable journal row.');
        var operation = MobileProductionOperation.fromJson(row);
        if (operation.accountScope != account.scope ||
            _key(operation) != entry.key) {
          throw const FormatException(
            'Journal identity does not match its stored key.',
          );
        }

        if (operation.deliveryStatus ==
                MobileProductionOperationStatus.requiresReview &&
            operation.delivery.serverResponse != null) {
          try {
            final review = await _readReview(account, operation);

            _check(account);

            if (review?.hasEffectiveReceipt == true) {
              operation = operation.withEffectiveReview(review!);
            }
          } on MobileProductionException catch (failure) {
            _check(account);

            if (failure.code == 'account_changed') {
              rethrow;
            }

            throw const FormatException(
              'Stored conflict review could not be verified.',
            );
          }
        }

        final duplicate = operations[operation.operationUuid];
        if (duplicate != null) {
          damagedBatches.add(duplicate.clientBatchUuid);
          issues.add(
            MobileProductionRecoveryIssue(
              recordKey: _key(duplicate),
              clientBatchUuid: duplicate.clientBatchUuid,
              reason: MobileProductionRecoveryReason.sequenceConflict,
            ),
          );
          damagedBatches.add(operation.clientBatchUuid);
          issues.add(
            MobileProductionRecoveryIssue(
              recordKey: entry.key,
              clientBatchUuid: operation.clientBatchUuid,
              reason: MobileProductionRecoveryReason.sequenceConflict,
            ),
          );
        } else {
          operations[operation.operationUuid] = operation;
        }
        grouped.putIfAbsent(operation.clientBatchUuid, () => []).add(operation);
      } on FormatException {
        issues.add(
          MobileProductionRecoveryIssue(
            recordKey: entry.key,
            clientBatchUuid: batchId,
            reason: MobileProductionRecoveryReason.malformedRecord,
          ),
        );
        if (batchId != null) damagedBatches.add(batchId);
      } on TypeError {
        issues.add(
          MobileProductionRecoveryIssue(
            recordKey: entry.key,
            clientBatchUuid: batchId,
            reason: MobileProductionRecoveryReason.malformedRecord,
          ),
        );
        if (batchId != null) damagedBatches.add(batchId);
      }
    }

    final batches = <String, _Recovered>{};
    for (final group in grouped.entries) {
      if (damagedBatches.contains(group.key)) continue;
      final ordered = group.value
        ..sort(
          (left, right) => left.sequenceNumber.compareTo(right.sequenceNumber),
        );
      try {
        batches[group.key] = (
          batch: _project(ordered),
          operations: List.unmodifiable(ordered),
        );
      } on MobileProductionException {
        issues.add(
          MobileProductionRecoveryIssue(
            recordKey: _key(ordered.first),
            clientBatchUuid: group.key,
            reason: MobileProductionRecoveryReason.sequenceConflict,
          ),
        );
      }
    }
    return (batches: batches, operations: operations, issues: issues);
  }

  void _requireHealthy(_Journal journal, String? batchUuid) {
    if (journal.issues.any(
      (issue) =>
          issue.clientBatchUuid == null || issue.clientBatchUuid == batchUuid,
    )) {
      throw _review;
    }
  }

  MobileProductionBatch _project(List<MobileProductionOperation> operations) {
    try {
      return MobileProductionBatch.fromJournal(operations);
    } on FormatException {
      throw _review;
    } on TypeError {
      throw _review;
    }
  }
}

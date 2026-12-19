import '../models/user.dart';
import '../models/cashier_amounts.dart';
import 'offline_store.dart';

enum OfflineConnection { checking, offline, unavailable, online }

enum OfflineStatus { pending, synchronizing, synced, failed, requiresReview }

enum OfflineKind {
  batch('Production batch', User.roleProductionStaff),
  sale('Walk-in sale', User.roleCashier),
  customerOrder('Feed order', User.roleCustomer),
  serviceRequest('Service request', User.roleCustomer);

  const OfflineKind(this.label, this.role);
  final String label;
  final String role;
}

class SyncReceipt {
  const SyncReceipt(this.id, {this.label, this.total, this.status});
  final int id;
  final String? label;
  final double? total;
  final String? status;
}

class OfflineOperation {
  const OfflineOperation({
    required this.id,
    required this.kind,
    required this.payload,
    required this.createdAt,
    this.status = OfflineStatus.pending,
    this.attempts = 0,
    this.lastAttempt,
    this.nextAttempt,
    this.error,
    this.errorCode,
    this.serverId,
    this.serverLabel,
    this.serverTotal,
    this.serverStatus,
    this.payloadVersion = currentPayloadVersion,
    this.priorPayloads = const [],
    this.refreshPending = false,
  });

  static const currentPayloadVersion = 1;

  factory OfflineOperation.fromJson(Json row) => OfflineOperation(
    id: row['id'] as String,
    kind: OfflineKind.values.byName(row['kind'] as String),
    payload: (row['payload'] as Map).cast<String, Object?>(),
    createdAt: DateTime.parse(row['created_at'] as String),
    status: OfflineStatus.values.byName(row['status'] as String),
    attempts: row['attempts'] as int,
    lastAttempt: DateTime.tryParse(row['last_attempt'].toString()),
    nextAttempt: DateTime.tryParse(row['next_attempt'].toString()),
    error: row['error'] as String?,
    errorCode: row['error_code'] as String?,
    serverId: row['server_id'] as int?,
    serverLabel: row['server_label'] as String?,
    serverTotal: row['server_total_centavos'] is int
        ? (row['server_total_centavos'] as int) / 100
        : (row['server_total'] as num?)?.toDouble(),
    serverStatus: row['server_status'] as String?,
    payloadVersion: row['payload_version'] == null
        ? currentPayloadVersion
        : (row['payload_version'] is int ? row['payload_version'] as int : -1),
    priorPayloads:
        (row['prior_payloads'] as List?)
            ?.map((value) => (value as Map).cast<String, Object?>())
            .toList() ??
        const [],
    refreshPending: row['refresh_pending'] == true,
  );

  final String id;
  final OfflineKind kind;
  final Json payload;
  final DateTime createdAt;
  final OfflineStatus status;
  final int attempts;
  final DateTime? lastAttempt;
  final DateTime? nextAttempt;
  final String? error;
  final String? errorCode;
  final int? serverId;
  final String? serverLabel;
  final double? serverTotal;
  final String? serverStatus;
  final int payloadVersion;
  final List<Json> priorPayloads;
  final bool refreshPending;

  bool get supported => payloadVersion == currentPayloadVersion;
  bool get isQueued =>
      supported &&
      (status == OfflineStatus.pending ||
          status == OfflineStatus.synchronizing);
  bool get canDiscard =>
      (status == OfflineStatus.pending && lastAttempt == null) ||
      (status == OfflineStatus.requiresReview &&
          (errorCode == 'offline_conflict' ||
              errorCode == 'formula_changed' ||
              errorCode == 'validation' ||
              ((errorCode == 'unsupported_payload' ||
                      errorCode == 'missing_precondition') &&
                  lastAttempt == null)));

  OfflineOperation change(
    OfflineStatus status, {
    int? attempts,
    DateTime? lastAttempt,
    DateTime? nextAttempt,
    String? error,
    String? errorCode,
    SyncReceipt? result,
    Json? replacement,
    bool refreshPending = false,
  }) => OfflineOperation(
    id: id,
    kind: kind,
    payload: replacement ?? payload,
    createdAt: createdAt,
    status: status,
    attempts: attempts ?? this.attempts,
    lastAttempt: replacement != null
        ? lastAttempt
        : lastAttempt ?? this.lastAttempt,
    nextAttempt: nextAttempt,
    error: error,
    errorCode: errorCode,
    serverId: result?.id,
    serverLabel: result?.label,
    serverTotal: result?.total,
    serverStatus: result?.status,
    payloadVersion: payloadVersion,
    priorPayloads: replacement == null
        ? priorPayloads
        : [...priorPayloads, payload],
    refreshPending: refreshPending,
  );

  OfflineOperation withRefreshedData() =>
      OfflineOperation.fromJson({...toJson(), 'refresh_pending': false});

  Json toJson() => {
    'id': id,
    'kind': kind.name,
    'payload': payload,
    'status': status.name,
    'created_at': createdAt.toUtc().toIso8601String(),
    'attempts': attempts,
    'last_attempt': lastAttempt?.toUtc().toIso8601String(),
    'next_attempt': nextAttempt?.toUtc().toIso8601String(),
    'error': error,
    'error_code': errorCode,
    'server_id': serverId,
    'server_label': serverLabel,
    'server_total_centavos': CashierAmounts.parse(serverTotal),
    'refresh_pending': refreshPending,
    'server_status': serverStatus,
    'payload_version': payloadVersion,
    if (priorPayloads.isNotEmpty) 'prior_payloads': priorPayloads,
  };
}

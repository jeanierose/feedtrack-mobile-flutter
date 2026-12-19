import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/api_client.dart';
import '../app/feedtrack_ui.dart';
import '../app/theme.dart';
import '../models/mobile_production_status.dart';
import '../providers/production_offline_provider.dart';
import '../screens/cashier/sale_receipt_dialog.dart';
import '../screens/orders/order_details.dart';
import '../services/order_service.dart';
import '../services/sale_service.dart';
import '../widgets/production_offline_status_card.dart';
import 'offline_gateway.dart';
import 'mobile_production_sync.dart';
import 'offline_sync.dart';

const pendingSyncText = 'Pending Sync — Not Yet Recorded in FeedTrack';

String _draftLabel(OfflineOperation op) =>
    '${op.kind.label} · Draft ${op.id.split('-').first.toUpperCase()}';

String _stateLabel(OfflineOperation op) => switch (op.status) {
  OfflineStatus.pending when op.lastAttempt == null => pendingSyncText,
  OfflineStatus.pending => 'Pending Sync — Awaiting FeedTrack Confirmation',
  OfflineStatus.synchronizing => 'Synchronizing',
  OfflineStatus.synced => 'Synced',
  OfflineStatus.failed => 'Failed',
  OfflineStatus.requiresReview => 'Requires Review',
};

Future<void> showLocalOperation(BuildContext context, OfflineOperation op) =>
    showDialog<void>(
      context: context,
      builder: (_) => FeedTrackDetailDialog(
        title: Text(_stateLabel(op)),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_draftLabel(op)),
            const SizedBox(height: 8),
            Text(
              op.error ??
                  (op.lastAttempt != null
                      ? 'FeedTrack has yet to confirm the server outcome.'
                      : switch (op.kind) {
                          OfflineKind.batch => 'Production entry saved locally. Pending server confirmation.',
                          OfflineKind.sale => 'Sale draft saved locally. Payment and stock are not yet confirmed.',
                          OfflineKind.customerOrder => 'Order saved locally. It will receive an official reference after server confirmation.',
                          OfflineKind.serviceRequest => 'Request saved locally. FeedTrack has not confirmed it yet.',
                        }),
            ),
            if (op.kind == OfflineKind.sale)
              const Text(
                'The sale is unfinalized. An official receipt is available after FeedTrack confirms it.',
              ),
            if (op.kind == OfflineKind.batch &&
                op.payload['actual_output_kg'] != null) ...[
              const SizedBox(height: 8),
              FeedTrackAmountRow(
                'Planned batch',
                '${op.payload['target_quantity']} kg',
              ),
              FeedTrackAmountRow(
                'Measured output',
                '${op.payload['actual_output_kg']} kg',
              ),
              if (op.errorCode == 'formula_changed')
                const Text(
                  'Open a new production entry with the current formulation and review the measured quantities before submitting.',
                ),
            ],
            const SizedBox(height: 8),
            const Text(
              'Open Sync center to check the outcome or review changes.',
            ),
          ],
        ),
      ),
    );

String _stamp(BuildContext context, DateTime moment) {
  final local = moment.toLocal();
  final format = MaterialLocalizations.of(context);
  return '${format.formatShortDate(local)} ${format.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}

Future<void> showSyncCenter(BuildContext context, OfflineSync manager) async {
  final scope = manager.reads.scope;
  if (scope == null) return;
  final generation = manager.reads.generation;
  final productionOffline = context.read<ProductionOfflineProvider?>();
  await showDialog<void>(
    context: context,
    builder: (_) => _SyncCenter(manager, scope, generation, productionOffline),
  );
}

class OfflineSyncBanner extends StatefulWidget {
  const OfflineSyncBanner({
    this.onSynchronized,
    this.onReconnect,
    this.onConnectionChanged,
    this.visible = true,
    this.showSyncAction = true,
    super.key,
  });
  final VoidCallback? onSynchronized;
  final VoidCallback? onReconnect;
  final ValueChanged<OfflineConnection>? onConnectionChanged;
  final bool visible;
  final bool showSyncAction;

  @override
  State<OfflineSyncBanner> createState() => _OfflineSyncBannerState();
}

class _OfflineSyncBannerState extends State<OfflineSyncBanner> {
  OfflineSync? _manager;
  DateTime? _observed;
  int _observedProduction = 0;
  bool _wasOffline = false;
  OfflineConnection? _observedConnection;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final manager = context.watch<OfflineSync?>();
    if (manager != _manager) {
      _manager = manager;
      _observedConnection = null;
      _observed = manager?.lastSync;
      _observedProduction = manager?.productionConfirmationRevision ?? 0;
      _wasOffline =
          manager != null && manager.connection != OfflineConnection.online;
    } else if (manager != null &&
        (manager.lastSync != _observed && manager.lastSync != null ||
            manager.productionConfirmationRevision != _observedProduction)) {
      _observed = manager.lastSync;
      _observedProduction = manager.productionConfirmationRevision;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onSynchronized?.call();
      });
    }
    if (manager?.reads.offline == true ||
        manager?.connection == OfflineConnection.unavailable) {
      _wasOffline = true;
    }
    final connection = manager?.connection;
    if (manager?.reads.scope != null &&
        connection != null &&
        connection != OfflineConnection.checking &&
        connection != _observedConnection) {
      _observedConnection = connection;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && connection == _observedConnection) {
          widget.onConnectionChanged?.call(connection);
        }
      });
    }
    if (_wasOffline && manager?.connection == OfflineConnection.online) {
      _wasOffline = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onReconnect?.call();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final manager = _manager;
    if (!widget.visible || manager == null || manager.reads.scope == null) {
      return const SizedBox.shrink();
    }
    final (label, icon) = switch (manager.connection) {
      OfflineConnection.checking => ('Checking', Icons.wifi_find),
      OfflineConnection.offline => ('Offline', Icons.cloud_off_outlined),
      OfflineConnection.unavailable => (
        'FeedTrack unavailable',
        Icons.cloud_off_outlined,
      ),
      OfflineConnection.online => ('Online', Icons.cloud_done_outlined),
    };
    final actionCount = manager.operations
        .where((op) => op.status != OfflineStatus.synced)
        .length;
    final cached = manager.reads.lastCachedRead;
    final lastRefresh = manager.reads.lastValidatedSnapshot;
    return ColoredBox(
      color: AppTheme.platinum,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      size: 16,
                      color: manager.isOffline
                          ? AppTheme.darkTeal
                          : AppTheme.seaGreen,
                    ),
                    const SizedBox(width: 6),
                    Text(label),
                  ],
                ),
                if (widget.showSyncAction)
                  TextButton.icon(
                    onPressed: () => showSyncCenter(context, manager),
                    icon: const Icon(Icons.sync, size: 17),
                    label: Text(
                      actionCount == 0
                          ? 'Sync Center'
                          : 'Sync center ($actionCount)',
                    ),
                  ),
              ],
            ),
            if (manager.operations.any(
              (op) => op.status == OfflineStatus.synchronizing,
            ))
              const LinearProgressIndicator(),
            if (manager.reads.offline)
              Text(
                cached != null
                    ? 'Saved data may be out of date. Last viewed snapshot ${_stamp(context, cached)}.'
                    : lastRefresh != null
                    ? 'Saved data may be out of date. Last refresh ${_stamp(context, lastRefresh)}.'
                    : 'Saved data may be out of date.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ),
    );
  }
}

class _SyncCenter extends StatelessWidget {
  const _SyncCenter(
    this.manager,
    this.scope,
    this.generation,
    this.productionOffline,
  );
  final OfflineSync manager;
  final String scope;
  final int generation;
  final ProductionOfflineProvider? productionOffline;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: manager,
    builder: (context, _) =>
        manager.reads.scope != scope || manager.reads.generation != generation
        ? const FeedTrackDetailDialog(
            title: Text('Session Ended'),
            content: Text('Sign in to see your synchronization queue.'),
          )
        : FeedTrackDetailDialog(
            title: const Text('Sync Center'),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(switch (manager.connection) {
                  OfflineConnection.online => 'FeedTrack reachable',
                  OfflineConnection.offline =>
                    'Offline - saved data may be out of date',
                  OfflineConnection.checking => 'Checking FeedTrack',
                  OfflineConnection.unavailable =>
                    'FeedTrack is unavailable. Check and sync to retry.',
                }),
                Text(
                  '${manager.pendingCount} pending - ${manager.failedCount} failed - ${manager.reviewCount} require review',
                ),
                if (manager.busy) const LinearProgressIndicator(),
                if ((manager.reads.lastValidatedSnapshot ??
                        manager.reads.lastCachedRead)
                    case final DateTime refreshed)
                  Text('Last verified snapshot ${_stamp(context, refreshed)}'),
                if (manager.reads.cacheWriteFailed)
                  const Text(
                    'The last response could not be cached on this device.',
                  ),
                if (manager.lastSync case final DateTime last)
                  Text('Last synchronized ${_stamp(context, last)}'),
                if (manager.error case final String error) Text(error),
                const SizedBox(height: 8),
                if (productionOffline
                    case final ProductionOfflineProvider provider)
                  ProductionOfflineStatusCard(
                    provider: provider,
                    offline: manager.isOffline,
                    scope: scope,
                  ),
                if (manager.lifecycle case final lifecycle?
                    when lifecycle.available)
                  _LifecycleQueue(manager: manager, lifecycle: lifecycle),
                if (manager.operations.isEmpty)
                  const FeedTrackEmptyState(
                    'There are no local transactions for this account.',
                  ),
                for (final op in manager.operations) _record(context, op),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
              FilledButton(
                onPressed: manager.busy
                    ? null
                    : () => unawaited(manager.check(resetProbeFailures: true)),
                child: Text(manager.busy ? 'Checking…' : 'Check and sync'),
              ),
            ],
          ),
  );

  Widget _record(BuildContext context, OfflineOperation op) {
    final statusCode = switch (op.status) {
      OfflineStatus.pending => 'pending',
      OfflineStatus.synchronizing => 'processing',
      OfflineStatus.synced => 'completed',
      OfflineStatus.failed => 'failed',
      OfflineStatus.requiresReview => 'review',
    };
    final quantity =
        op.payload['quantity'] ??
        op.payload['sacks'] ??
        op.payload['target_quantity'];
    final unit =
        op.payload['unit'] ??
        (op.payload.containsKey('sacks') ? 'sacks' : 'kg');
    final items = op.payload['items'] as List?;
    return FeedTrackRecordCard(
      title:
          op.serverLabel ??
          (op.serverId == null
              ? _draftLabel(op)
              : 'Confirmed server ID #${op.serverId}'),
      subtitle: [
        if (op.kind == OfflineKind.batch &&
            op.payload['actual_output_kg'] != null) ...[
          '$quantity $unit planned',
          '${op.payload['actual_output_kg']} kg measured output',
        ] else if (quantity != null)
          '$quantity $unit',
        if (items != null) '${items.length} line item(s)',
        if (op.error != null) op.error!,
        if (op.refreshPending)
          'Recorded in FeedTrack; local data still needs refresh.',
      ].join(' · '),
      value: op.serverTotal == null ? null : feedTrackMoney(op.serverTotal!),
      statuses: [
        FeedTrackStatusBadge(statusCode, displayText: _stateLabel(op)),
      ],
      actions: [
        if (op.status == OfflineStatus.requiresReview &&
            op.errorCode == 'offline_conflict')
          TextButton(
            onPressed: manager.isOffline ? null : () => _review(context, op),
            child: const Text('Review changes'),
          ),
        if (op.status == OfflineStatus.failed &&
            (op.errorCode == 'authorization' ||
                op.errorCode == 'retry_limit' ||
                op.errorCode == 'server_failure'))
          TextButton(
            onPressed: manager.busy
                ? null
                : () => _run(context, () => manager.retry(op)),
            child: const Text('Retry'),
          ),
        if (op.status == OfflineStatus.synced && op.kind == OfflineKind.sale)
          TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => SaleReceiptLoader(
                saleId: op.serverId!,
                load: () =>
                    SaleService(apiClient: context.read<ApiClient?>())
                        .getReceipt(op.serverId!),
                download: () =>
                    SaleService(apiClient: context.read<ApiClient?>())
                        .downloadReceipt(op.serverId!),
              ),
            ),
            child: const Text('View Receipt'),
          ),
        if (op.status == OfflineStatus.synced &&
            op.kind == OfflineKind.customerOrder)
          TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => OrderDetailsScreen(
                  orderId: op.serverId!,
                  service: OrderService(apiClient: context.read<ApiClient?>()),
                  customerView: true,
                ),
              ),
            ),
            child: const Text('View Order'),
          ),
        if (op.canDiscard)
          TextButton(
            onPressed: () async {
              final confirmed = await feedTrackConfirm(
                context,
                title: 'Discard Draft?',
                message: _draftLabel(op),
                action: 'Discard draft',
              );
              if (context.mounted && confirmed) {
                await _run(context, () => manager.discard(op));
              }
            },
            child: const Text('Discard'),
          ),
      ],
    );
  }

  Future<void> _run(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } catch (error) {
      if (context.mounted) {
        await feedTrackResult(
          context,
          title: 'Unable to Update Draft',
          message: error.toString(),
          success: false,
        );
      }
    }
  }

  Future<void> _review(BuildContext context, OfflineOperation op) =>
      _run(context, () async {
        final review = await context.read<OfflineGateway>().review(op);
        if (!context.mounted) return;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => FeedTrackDetailDialog(
            title: const Text('Review Current Price and Stock'),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final line in review.lines) ...[
                  Text(line),
                  const SizedBox(height: 8),
                ],
                Text('Draft total ${feedTrackMoney(review.oldTotal)}'),
                if (review.problem == null)
                  Text('Current total ${feedTrackMoney(review.total)}'),
                if (review.problem case final String problem) Text(problem),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
              if (review.problem == null)
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('Accept and submit'),
                ),
            ],
          ),
        );
        if (confirmed == true && context.mounted) {
          await manager.acceptReview(op, review.expectations);
        }
      });
}

class _LifecycleQueue extends StatefulWidget {
  const _LifecycleQueue({required this.manager, required this.lifecycle});

  final OfflineSync manager;
  final MobileProductionSync lifecycle;

  @override
  State<_LifecycleQueue> createState() => _LifecycleQueueState();
}

class _LifecycleQueueState extends State<_LifecycleQueue> {
  static const _perPage = 8;
  int _page = 0;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.lifecycle,
    builder: (context, _) {
      final sync = widget.lifecycle;
      final all = sync.operations;
      final page = all.isEmpty
          ? 0
          : _page.clamp(0, (all.length - 1) ~/ _perPage);
      final running = all
          .where(
            (op) =>
                op.syncStatus == MobileProductionOperationStatus.synchronizing,
          )
          .length;
      final retry = all.where((op) => op.delivery.nextAttempt != null).length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text(
            'Lifecycle synchronization',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          Text(
            '${sync.remaining} outstanding · ${sync.confirmed} confirmed · ${sync.review} require review',
          ),
          Text(
            '$running synchronizing · $retry scheduled retries · ${sync.uncertain} unconfirmed outcomes',
          ),
          if (sync.recoveryIssues > 0)
            Text('${sync.recoveryIssues} journal records require review'),
          if (sync.error case final error?) Text(error),
          if (sync.lastInventory case final time?)
            Text('Production inventory refreshed ${_stamp(context, time)}'),
          if (sync.lastBusinessConfirmation case final time?)
            Text('Last lifecycle confirmation ${_stamp(context, time)}'),
          if (sync.inventoryPending)
            const Text('The production inventory refresh will be retried.'),
          for (final op in all.skip(page * _perPage).take(_perPage))
            FeedTrackRecordCard(
              title: '${op.sequenceNumber}. ${op.action.apiValue}',
              subtitle: [
                ?all
                    .where(
                      (item) =>
                          item.clientBatchUuid == op.clientBatchUuid &&
                          item.localEvidence != null,
                    )
                    .firstOrNull
                    ?.localEvidence
                    ?.feedName,
                'Batch ${op.clientBatchUuid.split('-').first.toUpperCase()}',
                _stamp(context, op.deviceRecordedAt),
                if (op.delivery.attempts > 0)
                  '${op.delivery.attempts} attempts',
                ?op.delivery.errorMessage,
              ].join(' · '),
              statuses: [
                FeedTrackStatusBadge(
                  switch (op.syncStatus) {
                    MobileProductionOperationStatus.applied => 'completed',
                    MobileProductionOperationStatus.requiresReview => 'review',
                    MobileProductionOperationStatus.failed => 'failed',
                    _ => 'pending',
                  },
                  displayText: switch (op.syncStatus) {
                    MobileProductionOperationStatus.applied =>
                      'Server confirmed',
                    MobileProductionOperationStatus.requiresReview =>
                      'Requires review',
                    MobileProductionOperationStatus.failed => 'Sync failed',
                    MobileProductionOperationStatus.synchronizing
                        when sync.busy =>
                      'Synchronizing',
                    _ when op.delivery.nextAttempt != null => 'Retry scheduled',
                    _
                        when op.delivery.outcomeUncertain ||
                            op.delivery.attempts > 0 =>
                      'Outcome unconfirmed',
                    _ => 'Pending',
                  },
                ),
              ],
              actions: [
                if (sync.canRetry(op) && op.delivery.attempts > 0)
                  TextButton(
                    onPressed: widget.manager.busy || widget.manager.isOffline
                        ? null
                        : () => unawaited(
                            widget.manager.check(
                              retryProductionOperation: op.operationUuid,
                            ),
                          ),
                    child: const Text('Retry original operation'),
                  ),
              ],
            ),
          if (all.length > _perPage)
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: page == 0
                      ? null
                      : () => setState(() => _page = page - 1),
                  child: const Text('Previous operations'),
                ),
                TextButton(
                  onPressed: (page + 1) * _perPage >= all.length
                      ? null
                      : () => setState(() => _page = page + 1),
                  child: const Text('Next operations'),
                ),
              ],
            ),
        ],
      );
    },
  );
}

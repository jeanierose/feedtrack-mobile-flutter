import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../app/feedtrack_ui.dart';
import '../../app/theme.dart';
import '../../models/mobile_production_batch.dart';
import '../../models/mobile_production_status.dart';
import '../../models/production_quantities.dart';
import '../../offline/mobile_production_store.dart';
import '../../offline/offline_sync.dart';
import '../../providers/feed_provider.dart';
import '../../providers/mobile_production_provider.dart';
import '../../providers/production_offline_provider.dart';
import '../../providers/provisional_inventory_provider.dart';
import '../../services/feed_formula_service.dart';
import '../../services/mobile_production_api_service.dart';
import 'create_production_batch_form.dart';
import 'production_lifecycle_details.dart';
import 'production_server_history.dart';
import 'widgets/production_allocation_status.dart';
import 'widgets/production_sync_status_badge.dart';

class ProductionLifecycleWorkspace extends StatelessWidget {
  const ProductionLifecycleWorkspace({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<MobileProductionProvider?>();

    // Preserve compatibility with older dashboard
    // tests and screens without the lifecycle provider.
    if (provider == null ||
        !provider.isAvailable ||
        !provider.capabilities.canBrowse) {
      return const SizedBox.shrink();
    }
    final batches = provider.filteredBatches;
    final historyApi = context.read<MobileProductionApiService?>();
    final sync = context.read<OfflineSync?>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(provider),
        const ProductionAllocationStatus(),
        if (historyApi != null && sync != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.history),
              label: const Text('Server production history'),
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) =>
                      ProductionServerHistory(api: historyApi, sync: sync),
                ),
              ),
            ),
          ),
        if (provider.capabilities.canPrepareBatch) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: context.read<FeedProvider?>() == null
                ? null
                : () => _openPreparation(context, provider),
            icon: const Icon(Icons.add),
            label: const Text('Create Production Batch'),
          ),
        ],

        const SizedBox(height: 10),

        if (provider.loading)
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: LinearProgressIndicator(
              minHeight: 3,
              semanticsLabel: 'Loading local production records',
            ),
          ),

        if (provider.hasError) ...[
          _buildError(provider),
          const SizedBox(height: 10),
        ],

        if (provider.hasLoaded) ...[
          _buildOverview(provider),

          const SizedBox(height: 12),

          _buildSynchronizationSummary(provider),

          const SizedBox(height: 12),

          if (provider.requiresReview) ...[
            _buildRecoveryNotice(provider),
            const SizedBox(height: 12),
          ],

          const Text(
            'Lifecycle Batches',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppTheme.blackForest,
            ),
          ),

          const SizedBox(height: 8),

          _buildFilters(provider),

          const SizedBox(height: 10),

          if (batches.isEmpty)
            _buildEmptyState(provider)
          else
            _LifecycleBatchList(
              key: ValueKey((provider.activeAccount, provider.selectedStatus)),
              batches: batches,
              onOpen: (id) => _openBatch(context, provider, id),
            ),
        ] else if (!provider.loading && !provider.hasError)
          const Text('Local production records have not been loaded.'),

        const SizedBox(height: 12),

        const Divider(height: 1),

        const SizedBox(height: 16),
      ],
    );
  }

  void _openBatch(
    BuildContext context,
    MobileProductionProvider provider,
    String id,
  ) {
    if (provider.activeAccount == null || !provider.capabilities.canBrowse) {
      return;
    }
    final details = ProductionLifecycleDetails(
      production: provider,
      clientBatchUuid: id,
      inventory: context.read<ProvisionalInventoryProvider?>(),
    );
    Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => details));
  }

  Future<void> _openPreparation(
    BuildContext context,
    MobileProductionProvider provider,
  ) async {
    final account = provider.activeAccount;
    if (account == null || !provider.capabilities.canPrepareBatch) return;
    final feeds = context.read<FeedProvider>();
    final formulas = FeedFormulaService(
      apiClient: context.read<ApiClient?>() ?? feeds.feedService.apiClient,
    );
    final readiness = context.read<ProductionOfflineProvider?>();
    final inventory = context.read<ProvisionalInventoryProvider?>();
    final result = await Navigator.of(context).push<MobileProductionBatch>(
      MaterialPageRoute(
        builder: (_) => CreateProductionBatchForm(
          production: provider,
          feeds: feeds,
          formulas: formulas,
          readiness: readiness,
          inventory: inventory,
        ),
      ),
    );
    if (result == null ||
        !context.mounted ||
        provider.activeAccount != account) {
      return;
    }
    await feedTrackResult(
      context,
      title: 'Pending batch recorded locally',
      message:
          '${result.feedName} · ${formatProductionKg(result.plannedQuantityGrams)} kg. Awaiting server confirmation.',
    );
  }

  Widget _buildHeader(MobileProductionProvider provider) {
    return Row(
      children: [
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Production Lifecycle',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.blackForest,
                ),
              ),
              SizedBox(height: 3),
              Text(
                'Locally recorded production batches',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ],
          ),
        ),

        IconButton(
          tooltip: 'Refresh local production',
          onPressed: provider.loading ? null : provider.refresh,
          icon: const Icon(Icons.refresh, color: AppTheme.darkTeal),
        ),
      ],
    );
  }

  Widget _buildOverview(MobileProductionProvider provider) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;

        final useTwoColumns = constraints.maxWidth >= 300 * scale;

        final cardWidth = useTwoColumns
            ? (constraints.maxWidth - 10) / 2
            : constraints.maxWidth;

        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            SizedBox(
              width: cardWidth,
              child: _LifecycleMetricCard(
                label: 'Pending',
                value: provider.pendingCount,
                icon: Icons.schedule_outlined,
                color: Colors.amber.shade900,
                selected:
                    provider.selectedStatus == MobileProductionStatus.pending,
                onTap: () =>
                    provider.selectStatus(MobileProductionStatus.pending),
              ),
            ),

            SizedBox(
              width: cardWidth,
              child: _LifecycleMetricCard(
                label: 'In Progress',
                value: provider.inProgressCount,
                icon: Icons.settings_outlined,
                color: Colors.blue.shade700,
                selected:
                    provider.selectedStatus ==
                    MobileProductionStatus.inProgress,
                onTap: () =>
                    provider.selectStatus(MobileProductionStatus.inProgress),
              ),
            ),

            SizedBox(
              width: cardWidth,
              child: _LifecycleMetricCard(
                label: 'Awaiting Results',
                value: provider.awaitingResultsCount,
                icon: Icons.assignment_outlined,
                color: Colors.orange.shade800,
                selected:
                    provider.selectedStatus ==
                    MobileProductionStatus.awaitingResults,
                onTap: () => provider.selectStatus(
                  MobileProductionStatus.awaitingResults,
                ),
              ),
            ),

            SizedBox(
              width: cardWidth,
              child: _LifecycleMetricCard(
                label: 'Completed',
                value: provider.completedCount,
                icon: Icons.check_circle_outline,
                color: AppTheme.blackForest,
                selected:
                    provider.selectedStatus == MobileProductionStatus.completed,
                onTap: () =>
                    provider.selectStatus(MobileProductionStatus.completed),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSynchronizationSummary(MobileProductionProvider provider) {
    final hasPending = provider.pendingOperationCount > 0;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.seaGreen.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.seaGreen.withValues(alpha: .20)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            hasPending ? Icons.cloud_upload_outlined : Icons.storage_outlined,
            color: AppTheme.darkTeal,
            size: 24,
          ),

          const SizedBox(width: 10),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Local production records',
                  style: TextStyle(
                    color: AppTheme.blackForest,
                    fontWeight: FontWeight.w700,
                  ),
                ),

                const SizedBox(height: 4),

                Text(
                  '${provider.totalCount} batches'
                  ' · ${provider.unsynchronizedCount}'
                  ' unconfirmed batches',
                ),

                const SizedBox(height: 3),

                Text(
                  '${provider.pendingOperationCount}'
                  ' unconfirmed operations',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),

                if (hasPending) ...[
                  const SizedBox(height: 6),

                  const Text(
                    'Local records are not yet '
                    'confirmed by the server.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilters(MobileProductionProvider provider) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        ChoiceChip(
          label: const Text('All'),
          selected: provider.selectedStatus == null,
          onSelected: (_) => provider.clearFilter(),
          showCheckmark: false,
        ),

        for (final status in MobileProductionStatus.values)
          ChoiceChip(
            label: Text(_statusLabel(status)),
            selected: provider.selectedStatus == status,
            onSelected: (selected) {
              provider.selectStatus(selected ? status : null);
            },
            showCheckmark: false,
          ),
      ],
    );
  }

  Widget _buildEmptyState(MobileProductionProvider provider) {
    final filtered = provider.selectedStatus != null;

    final message = provider.hasError
        ? 'The current journal could not be verified.'
        : provider.recoveryIssueCount > 0 && provider.batches.isEmpty
        ? 'Some local production records '
              'require review.'
        : filtered
        ? 'No ${_statusLabel(provider.selectedStatus!).toLowerCase()} batches.'
        : 'No local production batches yet.';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      decoration: BoxDecoration(
        color: AppTheme.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.black12),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.inventory_2_outlined,
            size: 34,
            color: Colors.black38,
          ),

          const SizedBox(height: 10),

          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),

          if (filtered) ...[
            const SizedBox(height: 6),

            TextButton(
              onPressed: provider.clearFilter,
              child: const Text('Show all batches'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildError(MobileProductionProvider provider) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.red.withValues(alpha: .06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.red.withValues(alpha: .20)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            provider.error ?? 'Unable to load production records.',
            style: TextStyle(
              color: Colors.red.shade800,
              fontWeight: FontWeight.w600,
            ),
          ),

          if (provider.hasLoaded) ...[
            const SizedBox(height: 5),
            const Text(
              'Showing previously loaded records. '
              'Their current state could not be verified.',
              style: TextStyle(fontSize: 12),
            ),
          ],

          TextButton(
            onPressed: provider.loading ? null : provider.refresh,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildRecoveryNotice(MobileProductionProvider provider) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.orange.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.orange.withValues(alpha: .25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.orange.shade900),

              const SizedBox(width: 8),

              const Expanded(
                child: Text(
                  'Production records require review',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),

          const SizedBox(height: 8),

          if (provider.recoveryIssueCount > 0)
            Text(
              '${provider.recoveryIssueCount}'
              ' local recovery issues detected.',
            ),

          if (provider.reviewBatches.isNotEmpty)
            Text(
              '${provider.reviewBatches.length}'
              ' batches require synchronization review.',
            ),

          const SizedBox(height: 5),

          const Text(
            'Affected records have been preserved.',
            style: TextStyle(fontSize: 12),
          ),

          if (provider.recoveryIssues.isNotEmpty)
            Material(
              type: MaterialType.transparency,
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: EdgeInsets.zero,
                title: const Text(
                  'Recovery details',
                  style: TextStyle(fontSize: 13),
                ),
                children: [
                  for (final issue in provider.recoveryIssues)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${_recoveryLabel(issue.reason)}\n'
                          'Reference: ${issue.recordKey}',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String _recoveryLabel(MobileProductionRecoveryReason reason) {
    return switch (reason) {
      MobileProductionRecoveryReason.malformedRecord =>
        'Unreadable local record',

      MobileProductionRecoveryReason.unsupportedVersion =>
        'Unsupported record version',

      MobileProductionRecoveryReason.sequenceConflict =>
        'Inconsistent operation sequence',
    };
  }
}

class _LifecycleMetricCard extends StatelessWidget {
  const _LifecycleMetricCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int value;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(10);

    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: AppTheme.white,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected ? AppTheme.seaGreen : Colors.black12,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, color: color, size: 21),
                ),

                const SizedBox(height: 8),

                Text(
                  value.toString(),
                  style: TextStyle(
                    fontSize: 25,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),

                const SizedBox(height: 3),

                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Colors.black54,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LifecycleBatchList extends StatefulWidget {
  const _LifecycleBatchList({
    required this.batches,
    required this.onOpen,
    super.key,
  });

  final List<MobileProductionBatch> batches;
  final ValueChanged<String> onOpen;

  @override
  State<_LifecycleBatchList> createState() => _LifecycleBatchListState();
}

class _LifecycleBatchListState extends State<_LifecycleBatchList> {
  static const _pageSize = 10;
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final count = widget.batches.length;
    final lastPage = (count - 1) ~/ _pageSize;
    final page = math.min(_page, lastPage);
    final first = page * _pageSize;
    final end = math.min(first + _pageSize, count);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (lastPage > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Text('Showing ${first + 1}–$end of $count batches'),
                ),
                OutlinedButton(
                  onPressed: page > 0
                      ? () => setState(() => _page = page - 1)
                      : null,
                  child: const Text('Previous page'),
                ),
                OutlinedButton(
                  onPressed: page < lastPage
                      ? () => setState(() => _page = page + 1)
                      : null,
                  child: const Text('Next page'),
                ),
              ],
            ),
          ),
        for (final batch in widget.batches.getRange(first, end))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _LifecycleBatchCard(
              key: ValueKey(batch.clientBatchUuid),
              batch: batch,
              onOpen: () => widget.onOpen(batch.clientBatchUuid),
            ),
          ),
      ],
    );
  }
}

class _LifecycleBatchCard extends StatelessWidget {
  const _LifecycleBatchCard({
    required this.batch,
    required this.onOpen,
    super.key,
  });

  final MobileProductionBatch batch;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final color = _statusColor(batch.localStatus);

    final pendingOperations =
        batch.lastLocalSequence - batch.lastServerAppliedSequence;

    final date = MaterialLocalizations.of(context)
        .formatMediumDate(batch.batchDate);

    final reference =
        batch.serverBatchCode ??
        'Local-${batch.clientBatchUuid.substring(0, 8)}';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.black12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: AppTheme.seaGreen.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.science_outlined,
                  color: AppTheme.blackForest,
                  size: 22,
                ),
              ),

              const SizedBox(width: 10),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      batch.feedName,
                      style: const TextStyle(
                        fontSize: 15,
                        color: AppTheme.blackForest,
                        fontWeight: FontWeight.w700,
                      ),
                    ),

                    const SizedBox(height: 4),

                    Text(
                      reference,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                    ),

                    Text(
                      date,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'View lifecycle batch details',
                onPressed: onOpen,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),

          const SizedBox(height: 10),

          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _LifecycleStatusBadge(
                label: _statusLabel(batch.localStatus),
                color: color,
              ),

              ProductionSyncStatusBadge(batch.syncStatus),
            ],
          ),

          const Divider(height: 20),

          _buildQuantity('Planned production', batch.plannedQuantityGrams),

          const SizedBox(height: 5),

          _buildQuantity('Formulated input', batch.formulatedInputGrams),

          if (batch.actualOutputGrams case final output?) ...[
            const SizedBox(height: 5),

            _buildQuantity('Actual output', output),
          ],

          const SizedBox(height: 10),

          Text(
            batch.serverStatus == null
                ? 'Server status: Not confirmed'
                : 'Server status: '
                      '${_statusLabel(batch.serverStatus!)}',
            style: const TextStyle(fontSize: 12, color: Colors.black54),
          ),

          if (pendingOperations > 0) ...[
            const SizedBox(height: 4),

            Text(
              '$pendingOperations unconfirmed '
              '${pendingOperations == 1 ? 'operation' : 'operations'}',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],

          if (batch.requiresReview) ...[
            const SizedBox(height: 8),

            Text(
              batch.conflictMessage ?? 'This batch requires review.',
              style: TextStyle(fontSize: 12, color: Colors.red.shade700),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildQuantity(String label, int grams) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 10,
      runSpacing: 3,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: Colors.black54),
        ),

        Text(
          '${formatProductionKg(grams)} kg',
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AppTheme.darkTeal,
          ),
        ),
      ],
    );
  }
}

class _LifecycleStatusBadge extends StatelessWidget {
  const _LifecycleStatusBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

String _statusLabel(MobileProductionStatus status) {
  return switch (status) {
    MobileProductionStatus.pending => 'Pending',

    MobileProductionStatus.inProgress => 'In Progress',

    MobileProductionStatus.awaitingResults => 'Awaiting Results',

    MobileProductionStatus.completed => 'Completed',

    MobileProductionStatus.cancelled => 'Cancelled',
  };
}

Color _statusColor(MobileProductionStatus status) {
  return switch (status) {
    MobileProductionStatus.pending => Colors.amber.shade900,

    MobileProductionStatus.inProgress => Colors.blue.shade700,

    MobileProductionStatus.awaitingResults => Colors.orange.shade800,

    MobileProductionStatus.completed => AppTheme.blackForest,

    MobileProductionStatus.cancelled => Colors.red.shade700,
  };
}

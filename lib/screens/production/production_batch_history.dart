import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/feedtrack_ui.dart';
import '../../app/dashboard_refresh.dart';
import '../../app/theme.dart';
import '../../models/load_status.dart';
import '../../models/production_batch.dart';
import '../../models/production_quantities.dart';
import '../../offline/offline_sync.dart';
import '../../offline/offline_widgets.dart';
import '../../providers/production_batch_provider.dart';

class ProductionBatchPreview extends StatelessWidget {
  const ProductionBatchPreview({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProductionBatchProvider>();
    final local = _unconfirmed(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Batch History',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        if (provider.historyStatus == LoadStatus.loading)
          const LinearProgressIndicator()
        else if (provider.historyStatus == LoadStatus.error)
          FeedTrackEmptyState(
            provider.historyError ?? 'Unable to load batch history.',
            retry: provider.loadHistory,
          )
        else if (provider.historyStatus == LoadStatus.empty)
          const FeedTrackEmptyState('No production batches recorded.'),
        for (final batch in provider.batches.take(4))
          Material(
            color: AppTheme.white,
            child: Column(
              children: [
                ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  title: Text(batch.reference),
                  trailing: FeedTrackStatusBadge(batch.status),
                  onTap: () => _showBatch(context, batch),
                ),
                const Divider(height: 1),
              ],
            ),
          ),
        if (provider.batches.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => ChangeNotifierProvider.value(
                    value: provider,
                    child: const ProductionBatchHistoryScreen(),
                  ),
                ),
              ),
              child: const Text('View More...'),
            ),
          ),
        if (local.isNotEmpty) ...[
          const Divider(),
          _LocalBatches(operations: local),
        ],
      ],
    );
  }
}

class ProductionBatchHistoryScreen extends StatelessWidget {
  const ProductionBatchHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProductionBatchProvider>();
    final local = _unconfirmed(context);
    return Scaffold(
      backgroundColor: AppTheme.platinum,
      appBar: AppBar(
        backgroundColor: AppTheme.platinum,
        foregroundColor: AppTheme.blackForest,
        title: const Text(
          'Production Batch History',
          style: TextStyle(fontSize: 18),
        ),
      ),
      body: SafeArea(
        top: false,
        child: DashboardRefresh(
          onRefresh: provider.loadHistory,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            children: [
              if (local.isNotEmpty) _LocalBatches(operations: local),
              if (provider.historyStatus == LoadStatus.loading)
                const LinearProgressIndicator()
              else if (provider.historyStatus == LoadStatus.error)
                FeedTrackEmptyState(
                  provider.historyError ?? 'Unable to load batch history.',
                  retry: provider.loadHistory,
                )
              else if (provider.historyStatus == LoadStatus.empty)
                const FeedTrackEmptyState('No production batches recorded.'),
              for (final batch in provider.batches)
                FeedTrackRecordCard(
                  title: batch.reference,
                  subtitle: [batch.feedName, batch.date].nonNulls.join(' · '),
                  value: batch.weightKg == null ? null : '${batch.weightKg} kg',
                  statuses: [FeedTrackStatusBadge(batch.status)],
                  onTap: () => _showBatch(context, batch),
                ),
              if (provider.hasMoreBatches)
                OutlinedButton(
                  onPressed: provider.historyStatus == LoadStatus.loading
                      ? null
                      : () => provider.loadHistory(more: true),
                  child: const Text('Load more batches'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

List<OfflineOperation> _unconfirmed(BuildContext context) =>
    context
        .watch<OfflineSync?>()
        ?.operations
        .where(
          (item) =>
              item.kind == OfflineKind.batch &&
              item.status != OfflineStatus.synced &&
              item.errorCode != 'validation',
        )
        .toList() ??
    const [];

class _LocalBatches extends StatelessWidget {
  const _LocalBatches({required this.operations});
  final List<OfflineOperation> operations;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('Local production drafts'),
      for (final item in operations)
        FeedTrackRecordCard(
          title: 'Draft ${item.id.split('-').first.toUpperCase()}',
          statuses: [
            FeedTrackStatusBadge(
              item.isQueued ? 'pending' : 'failed',
              displayText: switch (item.status) {
                OfflineStatus.requiresReview => 'Requires Review',
                OfflineStatus.failed => 'Failed',
                _ when item.lastAttempt == null => 'Pending Sync',
                _ => 'Awaiting Confirmation',
              },
            ),
          ],
          onTap: () => showLocalOperation(context, item),
        ),
    ],
  );
}

Future<void> _showBatch(
  BuildContext context,
  ProductionBatch batch,
) => showDialog<void>(
  context: context,
  builder: (context) {
    final labels = MaterialLocalizations.of(context);
    String stamp(DateTime value) {
      final time = value.toLocal();
      return '${labels.formatShortDate(time)} · ${labels.formatTimeOfDay(TimeOfDay.fromDateTime(time))}';
    }

    final movements = batch.inventoryMovements;
    return FeedTrackDetailDialog(
      title: Text(batch.reference),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (batch.feedName case final name?) Text(name),
          if (batch.category case final category?) Text(category),
          if (batch.date case final date?) Text('Production date: $date'),
          if (batch.recordedAt case final recorded?)
            Text('Recorded: ${stamp(recorded)}'),
          if (batch.producerName case final producer?)
            Text('Recorded by: $producer'),
          if (batch.voidedAt case final voided?)
            Text('Voided: ${stamp(voided)}'),
          const SizedBox(height: 8),
          Text(
            batch.weightKg == null
                ? 'Finished feed output has not been recorded.'
                : 'Finished feed: ${batch.weightKg} kg${batch.fullSacks != null && batch.remainingKg != null ? ' · ${batch.fullSacks} × 50 kg sacks + ${batch.remainingKg} kg loose' : ''}',
          ),
          const SizedBox(height: 8),
          FeedTrackStatusBadge(batch.status),
          const Divider(),
          if (batch.inputKg == null && batch.lossKg == null)
            const Text(
              'Measured input, loss and yield are unavailable for this batch.',
            )
          else ...[
            if (batch.formulaVersion case final version?)
              Text('Formulation version: $version'),
            if (batch.plannedKg case final planned?)
              FeedTrackAmountRow('Planned batch', '$planned kg'),
            if (batch.inputKg case final input?)
              FeedTrackAmountRow('Materials used', '$input kg'),
            if (batch.recoverableKg case final residue?)
              FeedTrackAmountRow('Recoverable residue', '$residue kg'),
            if (batch.weightDifferenceKg case final difference?)
              FeedTrackAmountRow('Input minus output', '$difference kg'),
            if (batch.lossKg case final loss?)
              FeedTrackAmountRow('Production loss', '$loss kg'),
            if (batch.lossRate case final rate?)
              FeedTrackAmountRow('Loss rate', '$rate%'),
            if (batch.expectedLossPercent case final expected?)
              FeedTrackAmountRow('Expected loss rate', '$expected%'),
            if (batch.yieldRate case final yield?)
              FeedTrackAmountRow('Production yield', '$yield%'),
            if (batch.lossReason case final reason?)
              Text('Loss reason: ${productionLossReasons[reason] ?? reason}'),
            if (batch.lossRemarks case final remarks?)
              Text('Loss remarks: $remarks'),
            if (batch.ingredientRemarks case final remarks?)
              Text('Batch remarks: $remarks'),
          ],
          const Divider(),
          const Text(
            'Raw materials consumed',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          if (!batch.hasMaterialSnapshot)
            const Text('Historical material usage is unavailable.')
          else if (batch.materials.isEmpty)
            const Text('No mill stock deductions recorded for this batch.')
          else
            for (final material in batch.materials)
              if (material.requiredQuantity case final required?)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(material.name ?? 'Material name unavailable'),
                      Text(
                        'Required $required ${material.unit ?? 'kg'} · Used ${material.quantity} ${material.unit ?? 'kg'}',
                      ),
                    ],
                  ),
                )
              else
                Text(
                  '${material.name ?? 'Material name unavailable'} · ${material.quantity} ${material.unit ?? ''}'
                      .trim(),
                ),
          const Divider(),
          const Text(
            'Recorded inventory movements',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          if (movements == null)
            const Text('Historical stock balances are unavailable.')
          else if (movements.isEmpty)
            const Text('No mill stock movements recorded in this snapshot.')
          else
            for (final movement in movements)
              Text(
                '${movement.material ?? 'Material name unavailable'} · ${movement.before} → ${movement.after} ${movement.unit ?? ''}'
                    .trim(),
              ),
          const Divider(),
          const Text(
            'A Super Administrator can correct or void eligible batches '
            'in the FeedTrack web application.',
          ),
        ],
      ),
    );
  },
);

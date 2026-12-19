import 'package:flutter/material.dart';

import '../../app/feedtrack_ui.dart';
import '../../app/theme.dart';
import '../../models/mobile_production_batch.dart';
import '../../models/mobile_production_requests.dart';
import '../../models/mobile_production_status.dart';
import '../../models/mobile_production_timestamp.dart';
import '../../models/production_quantities.dart';
import '../../models/provisional_inventory.dart';
import '../../providers/mobile_production_provider.dart';
import '../../providers/provisional_inventory_provider.dart';
import 'production_results_form.dart';

import 'package:provider/provider.dart';

import '../../models/mobile_production_conflict_review.dart';
import '../../services/mobile_production_conflict_review_service.dart';
import '../../providers/auth_provider.dart';
import 'widgets/production_conflict_review_panel.dart';
import 'widgets/production_lifecycle_timeline.dart';
import 'widgets/production_output_summary.dart';
import 'widgets/production_sync_status_badge.dart';

class ProductionLifecycleDetails extends StatefulWidget {
  ProductionLifecycleDetails({
    required this.production,
    required this.clientBatchUuid,
    this.inventory,
    super.key,
  }) : account = production.activeAccount;

  final MobileProductionProvider production;
  final String clientBatchUuid;
  final ProvisionalInventoryProvider? inventory;
  final ({String scope, int generation})? account;

  @override
  State<ProductionLifecycleDetails> createState() =>
      _ProductionLifecycleDetailsState();
}

class _ProductionLifecycleDetailsState
    extends State<ProductionLifecycleDetails> {
  final _scroll = ScrollController();
  late final _changes = Listenable.merge([widget.production, widget.inventory]);
  bool _acting = false;
  String? _error;
  String? _feedback;

  bool get _active =>
      widget.account != null &&
      widget.production.activeAccount == widget.account;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _showStatus() {
    if (mounted && _active && _scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _reload() async {
    setState(() => _error = null);
    await widget.production.refresh();
    _showStatus();
  }

  Future<void> _onReviewRefreshed(MobileProductionConflictReview review) async {
    if (!mounted || !_active) return;

    final service = context.read<MobileProductionConflictReviewService>();

    final owner = context.read<AuthProvider>().user;
    final inventory = widget.inventory;

    // Remove the previous in-memory projection before
    // presenting the newly recovered production evidence.
    await widget.production.refresh();

    if (!mounted || !_active) return;

    if (inventory != null) {
      await inventory.reload();
    }

    if (!mounted || !_active) return;

    if (review.hasEffectiveReceipt && inventory != null && owner != null) {
      final token = await service.authorize(owner);

      if (!mounted || !_active) return;

      if (token == null || token.isEmpty) {
        setState(() {
          _error = 'Review saved. Sign in to refresh production inventory.';
        });
        return;
      }

      final refreshed = await inventory.download(
        owner,
        token,
        priority: {widget.clientBatchUuid},
      );

      if (!mounted || !_active) return;

      if (!refreshed) {
        setState(() {
          _error =
              'Review saved, but inventory reconciliation remains pending.';
        });
        return;
      }
    }

    if (mounted && _active) {
      setState(() {
        _error = null;
        _feedback = review.hasEffectiveReceipt
            ? 'Effective application evidence recovered. '
                  'Dependent actions remain restricted.'
            : 'Management review evidence updated.';
      });
    }
  }

  Future<void> _confirmAndRecord(MobileProductionAction action) async {
    final production = widget.production;
    final id = widget.clientBatchUuid;
    if (!_active || _acting || !production.canRecordAction(id, action)) return;
    setState(() {
      _acting = true;
      _error = null;
      _feedback = null;
    });
    try {
      if (action == MobileProductionAction.cancel) {
        final reason = await showDialog<String>(
          context: context,
          builder: (_) => const _CancellationDialog(),
        );
        if (!mounted || !_active || reason == null) return;
        await production.cancelPendingBatch(id, reason);
      } else {
        final finishing = action == MobileProductionAction.finish;
        final title = finishing ? 'Finish Production' : 'Start Production';
        final confirmed = await feedTrackConfirm(
          context,
          title: title,
          message: finishing
              ? 'Confirm that production has physically finished. You will record the actual finished output in the next step.'
              : 'Record the start on this device. Stock and production status remain provisional until the server confirms them.',
          action: title,
        );
        if (!mounted || !_active || !confirmed) return;
        if (finishing) {
          await production.finishProduction(id);
        } else {
          await production.startPendingBatch(id);
        }
      }
      if (mounted && _active) {
        setState(() => _feedback = 'Production action recorded locally.');
        _showStatus();
      }
    } on MobileProductionException catch (failure) {
      if (mounted && _active) {
        setState(() => _error = failure.message);
        _showStatus();
      }
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _openResults() async {
    if (!_active || _acting) return;
    setState(() {
      _acting = true;
      _error = null;
      _feedback = null;
    });
    final form = ProductionResultsForm(
      production: widget.production,
      clientBatchUuid: widget.clientBatchUuid,
    );
    try {
      final result = await Navigator.of(context)
          .push<MobileProductionBatch>(MaterialPageRoute(builder: (_) => form));
      if (!mounted || !_active || result == null) return;
      setState(() => _feedback = 'Production action recorded locally.');
      _showStatus();
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _changes,
    builder: (context, _) {
      final production = widget.production;
      final batch = _active && production.capabilities.canBrowse
          ? production.findBatch(widget.clientBatchUuid)
          : null;
      return Scaffold(
        backgroundColor: AppTheme.platinum,
        appBar: AppBar(
          title: const Text('Production Batch Details'),
          backgroundColor: AppTheme.blackForest,
          foregroundColor: AppTheme.white,
          actions: [
            if (_active && production.capabilities.canBrowse)
              IconButton(
                tooltip: 'Refresh local batch',
                onPressed:
                    _acting || production.isRecording || production.loading
                    ? null
                    : _reload,
                icon: const Icon(Icons.refresh),
              ),
          ],
        ),
        body: SafeArea(
          child: batch == null
              ? Center(
                  child: _active && production.loading
                      ? const CircularProgressIndicator()
                      : Text(
                          _active
                              ? production.error ??
                                    'This local batch is unavailable.'
                              : 'Batch details are unavailable for this account.',
                          textAlign: TextAlign.center,
                        ),
                )
              : _buildDetails(context, batch),
        ),
      );
    },
  );

  Widget _buildDetails(BuildContext context, MobileProductionBatch batch) {
    final production = widget.production;

    final reviewService = context
        .watch<MobileProductionConflictReviewService?>();

    final reviewableOperations = production
        .operationsForBatch(batch.clientBatchUuid)
        .where(
          (operation) =>
              operation.deliveryStatus ==
                  MobileProductionOperationStatus.requiresReview &&
              operation.delivery.serverResponse != null &&
              const {
                'insufficient_raw_material_stock',
                'lifecycle_validation_failed',
                'required_record_unavailable',
              }.contains(operation.delivery.conflictCode),
        )
        .toList(growable: false);

    bool allowed(MobileProductionAction action) =>
        !_acting && production.canRecordAction(batch.clientBatchUuid, action);
    final error = _error ?? production.error;
    final server = batch.serverStatus;
    final version = batch.formulaVersionNumber;
    final unconfirmed =
        batch.lastLocalSequence - batch.lastServerAppliedSequence;
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.all(12),
      children: [
        if (production.loading || production.isRecording)
          const LinearProgressIndicator(semanticsLabel: 'Updating local batch'),
        if (error != null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (_feedback case final feedback?)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Text(feedback),
            ),
          ),
        _section(context, batch.feedName, [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              FeedTrackStatusBadge(batch.localStatus.apiValue, label: 'Local'),
              ProductionSyncStatusBadge(batch.syncStatus),
            ],
          ),
          SelectableText('Local reference ${batch.clientBatchUuid}'),
          if (batch.serverBatchCode case final code?)
            Text('Server batch $code'),
          Text('Production date ${formatProductionDate(batch.batchDate)}'),
          Text(
            server == null
                ? 'Server status is unconfirmed'
                : 'Server status ${feedTrackStatusLabel(server.apiValue)}',
          ),
          Text(
            '$unconfirmed unconfirmed ${unconfirmed == 1 ? 'operation' : 'operations'}',
          ),
          _weight('Planned production', batch.plannedQuantityGrams),
          _weight('Formulated input', batch.formulatedInputGrams),
          if (batch.requiresReview)
            Text(batch.conflictMessage ?? 'This batch requires review.'),
          if (batch.conflictCode case final code?) Text('Conflict code $code'),
          if (batch.conflictingSequence case final sequence?)
            Text('Conflicting operation $sequence'),
        ]),

        if (reviewService != null)
          for (final operation in reviewableOperations)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: ProductionConflictReviewPanel(
                key: ValueKey(
                  '${operation.accountScope}/'
                  '${widget.account?.generation}/'
                  '${operation.operationUuid}',
                ),
                operation: operation,
                service: reviewService,
                isCurrent: () => mounted && _active,
                onRefreshed: _onReviewRefreshed,
              ),
            ),
        if (reviewableOperations.any(
          (operation) => operation.hasEffectiveApplication,
        ))
          _section(context, 'Production action restrictions', [
            const Text(
              'Management has resolved the original conflict. '
              'Further production actions remain unavailable '
              'until synchronization rollout is authorized.',
            ),
          ]),

        if (production.hasUnconfirmedBatch(batch.clientBatchUuid))
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text(
              'Refresh the local batch to check whether the previous action was recorded.',
            ),
          ),
        if (batch.isPending || batch.isInProgress)
          _section(
            context,
            batch.isPending ? 'Pending actions' : 'Production in progress',
            [
              if (batch.isInProgress && widget.inventory == null)
                Text(
                  batch.lastServerAppliedSequence < 2
                      ? 'Production start is recorded locally. Central inventory effects are not yet confirmed.'
                      : 'The server has confirmed production start.',
                ),
              if (!production.capabilities.operationalCreationEnabled)
                const Text(
                  'Lifecycle recording becomes available after inventory protection and synchronization are ready.',
                ),
              if (batch.requiresReview)
                const Text(
                  'Resolve the journal issue before taking a batch action.',
                ),
              if (batch.isPending) ...[
                FilledButton.icon(
                  onPressed: allowed(MobileProductionAction.start)
                      ? () => _confirmAndRecord(MobileProductionAction.start)
                      : null,
                  icon: const Icon(Icons.play_arrow_outlined),
                  label: const Text('Start Production'),
                ),
                OutlinedButton(
                  onPressed: allowed(MobileProductionAction.cancel)
                      ? () => _confirmAndRecord(MobileProductionAction.cancel)
                      : null,
                  child: const Text('Cancel Batch'),
                ),
              ] else
                FilledButton(
                  onPressed: allowed(MobileProductionAction.finish)
                      ? () => _confirmAndRecord(MobileProductionAction.finish)
                      : null,
                  child: const Text('Finish Production'),
                ),
            ],
          ),
        if (batch.isAwaitingResults)
          _section(context, 'Awaiting results', [
            const Text('Record the actual finished output for this batch.'),
            FilledButton(
              onPressed:
                  _acting ||
                      !production.capabilities.canPrepareBatch ||
                      batch.requiresReview ||
                      reviewableOperations.any(
                        (operation) => operation.hasEffectiveApplication,
                      )
                  ? null
                  : _openResults,
              child: const Text('Record Results'),
            ),
          ]),
        if (batch.output case final output?)
          _section(context, 'Recorded output', [
            ProductionOutputSummary(output: output),
            if (widget.inventory == null)
              Text(
                batch.serverStatus == MobileProductionStatus.completed
                    ? 'The server has confirmed production completion.'
                    : 'Actual output is recorded locally. Finished feed inventory has not yet been confirmed by the server.',
              ),
          ]),
        if (batch.cancellationReason case final reason?)
          _section(context, 'Cancellation', [
            Text(reason),
            if (widget.inventory == null)
              Text(
                batch.serverStatus == MobileProductionStatus.cancelled
                    ? 'The server has confirmed cancellation.'
                    : 'Cancellation is recorded locally. Central inventory effects are not yet confirmed.',
              ),
          ]),
        if (widget.inventory != null)
          _section(context, 'Inventory effects', _inventoryEffects(batch)),
        _section(context, 'Saved formulation', [
          Text(batch.formulaName ?? 'Formulation ${batch.formulaId}'),
          if (version != null) Text('Version $version'),
          SelectableText('Revision ${batch.formulaRevision}'),
          _weight(
            'Formulation reference',
            batch.formulationSnapshot.referenceGrams,
          ),
          const Divider(),
          for (final ingredient in batch.formulationSnapshot.ingredients)
            _ingredient(context, ingredient),
        ]),
        _section(context, 'Timeline', [
          ProductionLifecycleTimeline(
            batch: batch,
            operations: production.operationsForBatch(batch.clientBatchUuid),
          ),
        ]),
        if (batch.initialRemarks != null || batch.completionRemarks != null)
          _section(context, 'Remarks', [
            if (batch.initialRemarks case final remarks?)
              Text('Creation remarks\n$remarks'),
            if (batch.completionRemarks case final remarks?)
              Text('Completion remarks\n$remarks'),
          ]),
      ],
    );
  }

  Widget _section(BuildContext context, String title, List<Widget> fields) =>
      FeedTrackSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            ...fields,
          ],
        ),
      );

  Widget _weight(String label, int grams) =>
      FeedTrackAmountRow(label, '${formatProductionKg(grams)} kg');

  List<Widget> _inventoryEffects(MobileProductionBatch batch) {
    final projection = widget.inventory?.projection;
    final operations = widget.production.operationsForBatch(
      batch.clientBatchUuid,
    );
    return [
      if (projection?.snapshot == null)
        const Text('Refresh production inventory to verify server inclusion.'),
      for (final operation in operations)
        if (operation.action != MobileProductionAction.finish)
          Text(switch (projection?.operationEvidence[operation.operationUuid]) {
            InventoryInclusion.included => switch (operation.action) {
              MobileProductionAction.create =>
                'Reservation is included in the server snapshot.',
              MobileProductionAction.start =>
                'Material deduction is included in the server snapshot.',
              MobileProductionAction.complete =>
                'Finished output is included in the server snapshot.',
              MobileProductionAction.cancel =>
                'Reservation release is included in the server snapshot.',
              MobileProductionAction.finish => '',
            },
            InventoryInclusion.notIncluded => switch (operation.action) {
              MobileProductionAction.create => 'Reservation is provisional.',
              MobileProductionAction.start =>
                'Material deduction is provisional.',
              MobileProductionAction.complete => 'Finished output is recorded locally and unavailable for sales until confirmed.',
              MobileProductionAction.cancel =>
                projection?.operationEvidence[operations.first.operationUuid] ==
                        InventoryInclusion.included
                    ? 'The projected release is held from allocation until the server confirms it.'
                    : 'The local provisional reservation has been released.',
              MobileProductionAction.finish => '',
            },
            _ => switch (operation.action) {
              MobileProductionAction.create =>
                'Reservation inclusion is unresolved.',
              MobileProductionAction.start =>
                'Material deduction inclusion is unresolved.',
              MobileProductionAction.complete =>
                'Finished output awaits inventory reconciliation.',
              MobileProductionAction.cancel =>
                'Reservation release awaits reconciliation.',
              MobileProductionAction.finish => '',
            },
          }),
    ];
  }

  Widget _ingredient(
    BuildContext context,
    MobileProductionIngredientSnapshot ingredient,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 4,
    children: [
      Text(
        ingredient.materialName,
        style: Theme.of(context).textTheme.titleSmall,
      ),
      _weight('Reference quantity', ingredient.referenceGrams),
      _weight('Required quantity', ingredient.requiredGrams),
      _weight('Available at download', ingredient.availableGrams),
    ],
  );
}

class _CancellationDialog extends StatefulWidget {
  const _CancellationDialog();

  @override
  State<_CancellationDialog> createState() => _CancellationDialogState();
}

class _CancellationDialogState extends State<_CancellationDialog> {
  String _reason = '';

  @override
  Widget build(BuildContext context) {
    final tooLong = _reason.runes.length > maxMobileProductionTextLength;
    return FeedTrackDetailDialog(
      title: const Text('Cancel Batch'),
      content: TextField(
        minLines: 2,
        maxLines: 4,
        onChanged: (value) => setState(() => _reason = value),
        decoration: InputDecoration(
          labelText: 'Cancellation reason',
          errorText: tooLong
              ? 'Use at most $maxMobileProductionTextLength characters.'
              : null,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Keep Batch'),
        ),
        FilledButton(
          onPressed: _reason.trim().isEmpty || tooLong
              ? null
              : () => Navigator.pop(context, _reason.trim()),
          child: const Text('Confirm Cancellation'),
        ),
      ],
    );
  }
}

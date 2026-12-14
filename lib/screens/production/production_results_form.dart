import 'package:flutter/material.dart';

import '../../app/feedtrack_ui.dart';
import '../../app/theme.dart';
import '../../models/mobile_production_batch.dart';
import '../../models/mobile_production_status.dart';
import '../../models/mobile_production_timestamp.dart';
import '../../models/production_quantities.dart';
import '../../providers/mobile_production_provider.dart';
import 'widgets/production_lifecycle_timeline.dart';
import 'widgets/production_output_summary.dart';
import 'widgets/production_sync_status_badge.dart';

class ProductionResultsForm extends StatefulWidget {
  ProductionResultsForm({
    required this.production,
    required this.clientBatchUuid,
    super.key,
  }) : account = production.activeAccount;

  final MobileProductionProvider production;
  final String clientBatchUuid;
  final ({String scope, int generation})? account;

  @override
  State<ProductionResultsForm> createState() => _ProductionResultsFormState();
}

class _ProductionResultsFormState extends State<ProductionResultsForm> {
  final _output = TextEditingController();
  final _remarks = TextEditingController();
  final _scroll = ScrollController();
  bool _working = false;
  bool _edited = false;
  String? _error;

  MobileProductionProvider get _production => widget.production;
  String get _id => widget.clientBatchUuid;
  bool get _active =>
      widget.account != null && _production.activeAccount == widget.account;
  bool get _remarksValid =>
      _remarks.text.runes.length <= maxMobileProductionTextLength;

  @override
  void dispose() {
    _output.dispose();
    _remarks.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String? _outputError(MobileProductionBatch batch, int? grams) {
    if (_output.text.trim().isEmpty) return 'Enter the actual finished output.';
    if (grams == null || grams > maxProductionMilliKg) {
      return 'Enter 0 to ${formatProductionKg(maxProductionMilliKg)} kg with up to three decimals.';
    }
    if (grams > batch.formulatedInputGrams) {
      return 'Actual finished output cannot exceed the formulated input of ${formatProductionKg(batch.formulatedInputGrams)} kg.';
    }
    return null;
  }

  bool get _canRecord =>
      _active &&
      _production.canRecordAction(_id, MobileProductionAction.complete);

  Future<void> _reload() async {
    setState(() => _error = null);
    await _production.refresh();
    if (mounted && _active && _scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _submit(ProductionOutput draft) async {
    if (_working || !_canRecord || !_remarksValid) return;
    final remarks = _remarks.text;
    FocusScope.of(context).unfocus();
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await _production.refresh();
      if (!mounted || !_active || _production.hasError || !_canRecord) return;
      final batch = _production.findBatch(_id)!;
      if (_outputError(batch, draft.actualGrams) != null) return;
      final confirmed = await feedTrackConfirm(
        context,
        title: 'Complete Production',
        message:
            '${batch.feedName}\nLocal batch ${batch.clientBatchUuid.substring(0, 8)}\n'
            'Formulated input ${formatProductionKg(draft.formulatedGrams)} kg\n'
            'Actual output ${formatProductionKg(draft.actualGrams)} kg\n'
            'Production difference ${formatProductionKg(draft.differenceGrams)} kg\n'
            '${draft.fullSacks} full sacks and ${formatProductionKg(draft.remainingGrams)} kg remaining. '
            'The server still needs to confirm production and inventory effects.',
        action: 'Record Completion',
      );
      if (!mounted || !_active || !confirmed) return;
      final completed = await _production.completeProduction(
        clientBatchUuid: _id,
        actualOutputGrams: draft.actualGrams,
        remarks: remarks,
      );
      if (mounted && _active) Navigator.of(context).pop(completed);
    } on MobileProductionException catch (failure) {
      if (mounted && _active) {
        setState(() => _error = failure.message);
        if (_scroll.hasClients) _scroll.jumpTo(0);
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _production,
    builder: (context, _) {
      final batch = _active ? _production.findBatch(_id) : null;
      final busy = _working || _production.isRecording;
      return Scaffold(
        backgroundColor: AppTheme.platinum,
        appBar: AppBar(
          title: const Text('Record Results'),
          backgroundColor: AppTheme.blackForest,
          foregroundColor: AppTheme.white,
          actions: [
            if (_active)
              IconButton(
                tooltip: 'Refresh local batch',
                onPressed: busy || _production.loading ? null : _reload,
                icon: const Icon(Icons.refresh),
              ),
          ],
        ),
        body: SafeArea(
          child: batch == null
              ? Center(
                  child: Text(
                    _active
                        ? _production.error ??
                              'This local batch is unavailable.'
                        : 'Batch details are unavailable for this account.',
                  ),
                )
              : _buildBatch(context, batch, busy),
        ),
      );
    },
  );

  Widget _buildBatch(
    BuildContext context,
    MobileProductionBatch batch,
    bool busy,
  ) {
    final grams = parseProductionKg(_output.text);
    final validation = _outputError(batch, grams);
    final draft = validation == null
        ? ProductionOutput(
            actualGrams: grams!,
            formulatedGrams: batch.formulatedInputGrams,
          )
        : null;
    final uncertain = _production.hasUnconfirmedBatch(_id);
    final error = _error ?? _production.error;
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.all(AppTheme.pageInset),
      children: [
        if (busy || _production.loading)
          const LinearProgressIndicator(
            semanticsLabel: 'Checking the production journal',
          ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        _section(context, batch.feedName, [
          SelectableText('Local reference ${batch.clientBatchUuid}'),
          if (batch.serverBatchCode case final code?)
            Text('Server batch $code'),
          Text('Production date ${formatProductionDate(batch.batchDate)}'),
          Text(
            '${batch.formulaName ?? 'Formulation ${batch.formulaId}'}'
            '${batch.formulaVersionNumber == null ? '' : ' · Version ${batch.formulaVersionNumber}'}',
          ),
          FeedTrackAmountRow(
            'Planned production',
            '${formatProductionKg(batch.plannedQuantityGrams)} kg',
          ),
          FeedTrackAmountRow(
            'Formulated input',
            '${formatProductionKg(batch.formulatedInputGrams)} kg',
          ),
          if (batch.localStartedAt case final started?)
            FeedTrackAmountRow(
              'Started on device',
              formatLifecycleTimestamp(context, started),
            ),
          if (batch.localFinishedAt case final finished?)
            FeedTrackAmountRow(
              'Finished on device',
              formatLifecycleTimestamp(context, finished),
            ),
        ]),
        if (batch.output case final saved?)
          _section(context, 'Recorded result', [
            Align(
              alignment: Alignment.centerLeft,
              child: ProductionSyncStatusBadge(batch.syncStatus),
            ),
            const Text('This batch already has a recorded result.'),
            ProductionOutputSummary(output: saved),
            if (batch.completionRemarks case final remarks?) Text(remarks),
          ])
        else if (batch.isAwaitingResults)
          _section(context, 'Actual output', [
            if (!_production.capabilities.operationalCreationEnabled)
              const Text(
                'Lifecycle recording becomes available after inventory protection and synchronization are ready.',
              ),
            if (batch.requiresReview)
              const Text('Resolve the journal issue before recording results.'),
            if (uncertain)
              const Text(
                'Refresh the local batch to check whether the result was recorded. Your draft is preserved.',
              ),
            TextFormField(
              controller: _output,
              enabled: !busy && !uncertain,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Actual finished output (kg)',
                errorText: _edited ? validation : null,
                errorMaxLines: 4,
              ),
              onChanged: (_) => setState(() {
                _edited = true;
                _error = null;
              }),
            ),
            TextFormField(
              controller: _remarks,
              enabled: !busy && !uncertain,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: 'Completion remarks (optional)',
                errorText: _remarksValid
                    ? null
                    : 'Use at most $maxMobileProductionTextLength characters.',
                errorMaxLines: 3,
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
            if (draft == null)
              const Text('Enter a valid quantity to preview the result.')
            else
              ProductionOutputSummary(output: draft),
            FilledButton(
              onPressed: !busy && draft != null && _remarksValid && _canRecord
                  ? () => _submit(draft)
                  : null,
              child: const Text('Complete Production'),
            ),
          ])
        else
          const Text('This batch is no longer awaiting results.'),
      ],
    );
  }

  Widget _section(BuildContext context, String title, List<Widget> children) =>
      FeedTrackSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            ...children,
          ],
        ),
      );
}

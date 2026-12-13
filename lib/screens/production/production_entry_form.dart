import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../api/api_exception.dart';
import '../../app/feedtrack_ui.dart';
import '../../app/theme.dart';
import '../../models/feed_formula.dart';
import '../../models/feed_product.dart';
import '../../models/production_quantities.dart';
import '../../models/submission_token.dart';
import '../../models/transaction_requests.dart';
import '../../offline/offline_sync.dart';
import '../../providers/production_batch_provider.dart';
import '../../services/feed_formula_service.dart';

class ProductionEntryForm extends StatefulWidget {
  const ProductionEntryForm({
    required this.feed,
    required this.category,
    required this.batches,
    required this.onRecorded,
    required this.onClose,
    super.key,
  });
  final FeedProduct feed;
  final String category;
  final ProductionBatchProvider batches;
  final Future<void> Function() onRecorded;
  final VoidCallback onClose;

  @override
  State<ProductionEntryForm> createState() => _ProductionEntryFormState();
}

class _ProductionEntryFormState extends State<ProductionEntryForm> {
  final _quantity = TextEditingController();
  final _output = TextEditingController();
  final _recoverable = TextEditingController();
  final _remarks = TextEditingController();
  final _lossRemarks = TextEditingController();
  final _ingredientControllers = <int, TextEditingController>{};
  final _editedIngredients = <int>{};
  DateTime _productionDate = DateUtils.dateOnly(DateTime.now());
  ProductionBatchUnit _unit = ProductionBatchUnit.kilograms;
  late final _formulaService = FeedFormulaService(
    apiClient: context.read<ApiClient?>(),
  );
  late Future<List<FeedFormulaOption>> _options = _loadOptions();
  Future<FeedFormula>? _formula;
  FeedFormula? _activeFormula;
  int? _formulaId;
  int? _lastLoadedFormulaId;
  int _formulaRequest = 0;
  String? _lossReason;
  ProductionBatchRequest? _submission;
  String? _inputError;
  bool _saving = false;
  bool _formulaRefreshRequired = false;

  Future<List<FeedFormulaOption>> _loadOptions() async {
    final options = await _formulaService.getOptions(widget.feed.id);
    if (mounted && options.length == 1) {
      final formula = await _loadFormula();
      if (mounted) _formula = Future.value(formula);
    }
    return options;
  }

  Future<FeedFormula> _loadFormula([int? id]) async {
    final request = ++_formulaRequest;
    _activeFormula = null;
    final formula = await _formulaService.getFormula(
      widget.feed.id,
      formulaId: id,
    );
    if (mounted && request == _formulaRequest) {
      if (formula.id == _lastLoadedFormulaId) {
        _editedIngredients.retainAll(
          formula.items.map((item) => item.rawMaterialId),
        );
      } else {
        _editedIngredients.clear();
      }
      _lastLoadedFormulaId = formula.id;
      _activeFormula = formula;
      _updateSuggestedAmounts();
    }
    return formula;
  }

  int? get _plannedKg {
    final amount = parseProductionKg(_quantity.text);
    if (amount == null || amount == 0) return null;
    final kilograms = _unit == ProductionBatchUnit.sacks ? amount * 50 : amount;
    return kilograms <= maxProductionMilliKg ? kilograms : null;
  }

  int? get _recoverableKg => _recoverable.text.trim().isEmpty
      ? 0
      : parseProductionKg(_recoverable.text);

  TextEditingController _ingredientController(FeedFormulaItem item) =>
      _ingredientControllers.putIfAbsent(
        item.rawMaterialId,
        TextEditingController.new,
      );

  Map<int, int>? _requirements(
    FeedFormula formula,
    int planned,
  ) => scaleProductionIngredients(
    {for (final item in formula.items) item.rawMaterialId: item.referenceKg},
    formula.baseQuantityKg,
    planned,
  );

  void _updateSuggestedAmounts() {
    final formula = _activeFormula;
    if (formula == null) return;
    final planned = _plannedKg;
    final requirements = planned == null
        ? null
        : _requirements(formula, planned);
    for (final item in formula.items) {
      if (_editedIngredients.contains(item.rawMaterialId)) continue;
      final required = requirements?[item.rawMaterialId];
      _ingredientController(item).text = required == null
          ? ''
          : formatProductionKg(required);
    }
  }

  void _changed() {
    setState(() {
      _inputError = null;
      _submission = null;
    });
  }

  Future<void> _chooseDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _productionDate,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100, 12, 31),
      helpText: 'Select production date',
    );
    if (!mounted || date == null || date == _productionDate) return;
    _productionDate = date;
    _changed();
  }

  Future<void> _save(FeedFormula formula) async {
    if (_saving || _formulaRefreshRequired) return;
    final planned = _plannedKg;
    final output = parseProductionKg(_output.text);
    final recoverable = _recoverableKg;
    final actuals = _actuals(formula);
    final error = _validate(formula, planned, output, recoverable, actuals);
    if (error != null) {
      setState(() => _inputError = error);
      return;
    }
    final loss =
        actuals.values.fold<int>(0, (sum, value) => sum + value!) -
        output! -
        recoverable!;
    final manager = context.read<OfflineSync?>();
    final confirmedWeight = formatProductionKg(output);
    final batchDate = MaterialLocalizations.of(context)
        .formatMediumDate(_productionDate);
    setState(() => _saving = true);
    var close = false;
    try {
      final confirmed = await feedTrackConfirm(
        context,
        title: 'Save Production',
        message:
            'Record $confirmedWeight kg of finished ${widget.feed.name} on $batchDate '
            'with ${formatProductionKg(loss)} kg of production loss? '
            'FeedTrack checks material usage and stock before updating inventory.',
        action: 'Save batch',
      );
      if (!mounted || !confirmed) return;
      if (_submission == null) {
        await _formulaService.verifyForProduction(
          widget.feed.id,
          formula,
          formulaId: _formulaId,
        );
        if (!mounted) return;
      }
      final request = _submission ??= ProductionBatchRequest.measured(
        feedId: widget.feed.id,
        batchDate: _productionDate,
        formulaId: formula.id,
        formulaVersion: formula.version!,
        plannedKg: planned!,
        outputKg: output,
        recoverableKg: recoverable,
        actualIngredientsKg: actuals.map((id, value) => MapEntry(id, value!)),
        remarks: _remarks.text,
        lossReason: loss > 0 || output == 0 ? _lossReason : null,
        lossRemarks: loss > 0 || output == 0 || recoverable > 0
            ? _lossRemarks.text
            : null,
        submissionToken: newSubmissionToken(),
      );
      final result = await manager?.submitProduction(
        request.toJson(),
        requireFormulaVersionForDraft: true,
      );
      final id = result == null
          ? await widget.batches.createBatch(request)
          : result.serverId;
      if (!mounted) return;
      if (id != null) {
        close = true;
        final dialog = feedTrackResult(
          context,
          title: 'Production Recorded Successfully',
          message: result?.serverLabel ?? 'Batch #$id · $confirmedWeight kg',
        );
        await widget.onRecorded();
        await dialog;
        return;
      }
      if (result?.errorCode == 'validation') {
        setState(
          () => _inputError = result?.error ?? 'Check the batch details.',
        );
        return;
      }
      close = true;
      if (result?.lastAttempt == null) {
        await showDialog<void>(
          context: context,
          builder: (_) => const FeedTrackDetailDialog(
            title: Text('Production Saved Offline'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FeedTrackStatusBadge('pending', displayText: 'Pending Sync'),
                SizedBox(height: 12),
                Text(
                  'Production entry saved locally. Pending server confirmation.',
                ),
              ],
            ),
          ),
        );
      } else if (result?.status == OfflineStatus.pending) {
        await showDialog<void>(
          context: context,
          builder: (_) => const FeedTrackDetailDialog(
            title: Text('Awaiting Confirmation'),
            content: Text(
              'FeedTrack may have recorded the batch. Synchronization will check the original submission using the same key.',
            ),
          ),
        );
      } else if (result?.errorCode == 'server_failure') {
        await showDialog<void>(
          context: context,
          builder: (_) => FeedTrackDetailDialog(
            title: const Text('Production Server Error'),
            content: Text(
              '${result?.error ?? 'FeedTrack could not confirm the batch.'} Retry the original submission from Sync center.',
            ),
          ),
        );
      } else {
        await feedTrackResult(
          context,
          title: result?.status == OfflineStatus.requiresReview
              ? 'Production Requires Review'
              : 'Unable to Record Production',
          message: result?.error ?? 'Review the submission in Sync center.',
          success: false,
        );
      }
    } on ApiException catch (failure) {
      if (!mounted) return;
      if (failure.code == 'formula_changed' ||
          failure.code == 'formula_refresh_required') {
        setState(() {
          _formulaRefreshRequired = true;
          _inputError = failure.message;
        });
      } else if (failure.statusCode == 400 || failure.statusCode == 422) {
        setState(() => _inputError = failure.message);
      } else {
        await feedTrackResult(
          context,
          title: 'Unable to Record Production',
          message: failure.message,
          success: false,
        );
      }
    } catch (failure) {
      if (mounted) {
        await feedTrackResult(
          context,
          title: 'Unable to Record Production',
          message: failure.toString(),
          success: false,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
        if (close) widget.onClose();
      }
    }
  }

  @override
  void dispose() {
    _quantity.dispose();
    _output.dispose();
    _recoverable.dispose();
    _remarks.dispose();
    _lossRemarks.dispose();
    for (final controller in _ingredientControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(canPop: !_saving, child: _buildFields());
  }

  Widget _buildFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.feed.name,
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(color: AppTheme.darkTeal),
        ),
        Text(widget.category),
        const SizedBox(height: 12),
        Text('Batch Details', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: _saving ? null : _chooseDate,
          child: Row(
            children: [
              const Icon(Icons.calendar_today_outlined, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Production date'),
                    Text(
                      MaterialLocalizations.of(context)
                          .formatMediumDate(_productionDate),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _quantity,
          enabled: !_saving,
          onChanged: (_) {
            _updateSuggestedAmounts();
            _changed();
          },
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Planned batch quantity',
          ),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<ProductionBatchUnit>(
          initialValue: _unit,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Unit'),
          items: const [
            DropdownMenuItem(
              value: ProductionBatchUnit.kilograms,
              child: Text('Kilograms (kg)'),
            ),
            DropdownMenuItem(
              value: ProductionBatchUnit.sacks,
              child: Text('Sacks (50 kg each)'),
            ),
          ],
          onChanged: _saving
              ? null
              : (unit) {
                  if (unit != null) {
                    _unit = unit;
                    _updateSuggestedAmounts();
                    _changed();
                  }
                },
        ),
        const SizedBox(height: 14),
        FutureBuilder<List<FeedFormulaOption>>(
          future: _options,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            final options = snapshot.data;
            if (options == null || (options.isEmpty && _formula == null)) {
              return FeedTrackEmptyState(
                snapshot.error?.toString() ??
                    'There is no approved formulation for this feed product.',
                retry: _saving ? null : _refreshFormulas,
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (options.length > 1)
                  DropdownButtonFormField<int>(
                    key: ValueKey(options),
                    initialValue: _formulaId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Approved formulation',
                    ),
                    items: [
                      for (final option in options)
                        DropdownMenuItem(
                          value: option.id,
                          child: Text(
                            option.label,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _saving ? null : _selectFormula,
                  ),
                if (_formula != null)
                  FutureBuilder<FeedFormula>(
                    future: _formula,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const LinearProgressIndicator();
                      }
                      final formula = snapshot.data;
                      if (formula == null) {
                        return FeedTrackEmptyState(
                          snapshot.error?.toString() ??
                              'Unable to load the selected formulation.',
                          retry: _saving ? null : _refreshFormulas,
                        );
                      }
                      return _measuredFields(formula);
                    },
                  ),
              ],
            );
          },
        ),
        if (_formulaRefreshRequired)
          OutlinedButton(
            onPressed: _saving ? null : _refreshFormulas,
            child: const Text('Reload current formulation'),
          ),
        TextButton(
          onPressed: _saving ? null : widget.onClose,
          child: const Text('Close form'),
        ),
      ],
    );
  }

  void _refreshFormulas() {
    setState(() {
      _formulaRefreshRequired = false;
      _inputError = null;
      _formula = null;
      _formulaId = null;
      _activeFormula = null;
      _formulaRequest++;
      _submission = null;
      _options = _loadOptions();
    });
  }

  void _selectFormula(int? id) {
    if (id == null || id == _formulaId || _formulaRefreshRequired) return;
    setState(() {
      _formulaId = id;
      _formula = _loadFormula(id);
      _inputError = null;
      _submission = null;
    });
  }

  Map<int, int?> _actuals(FeedFormula formula) => {
    for (final item in formula.items)
      item.rawMaterialId: parseProductionKg(_ingredientController(item).text),
  };

  String? _validate(
    FeedFormula formula,
    int? planned,
    int? output,
    int? recoverable,
    Map<int, int?> actuals,
  ) {
    if (formula.version == null || formula.versionNumber == null) {
      return 'Refresh the formulation to load its current revision.';
    }
    if (planned == null) {
      return 'Enter a positive planned quantity with up to three decimal places.';
    }
    final requirements = _requirements(formula, planned);
    if (requirements == null) {
      return 'Use a valid formulation and a planned amount that gives every ingredient a positive quantity within the supported range.';
    }
    if (actuals.values.any((quantity) => quantity == null)) {
      return 'Enter actual use for every ingredient with up to three decimal places.';
    }
    final input = actuals.values.fold<int>(
      0,
      (sum, quantity) => sum + quantity!,
    );
    if (input == 0) return 'Enter a positive total for actual ingredient use.';
    if (input > maxProductionMilliKg) {
      return 'Total materials used must be 99,999,999.999 kg or less.';
    }
    if (output == null) {
      return 'Enter measured finished feed output, including zero for a failed batch.';
    }
    final formulatedInput = requirements.values.fold<int>(
      0,
      (sum, weight) => sum + weight,
    );
    if (output > formulatedInput) {
      return 'Finished output exceeds the formulated input of ${formatProductionKg(formulatedInput)} kg.';
    }
    if (recoverable == null) {
      return 'Enter recoverable residue with up to three decimal places.';
    }
    if (output + recoverable > input) {
      return 'Finished output and recoverable residue exceed the materials used.';
    }
    if (_hasDeviation(requirements, actuals) && _remarks.text.trim().isEmpty) {
      return 'Explain any changes from the required ingredient quantities.';
    }
    final loss = input - output - recoverable;
    if (loss > 0 && _lossReason == null) {
      return 'Choose a production loss reason.';
    }
    if (recoverable > 0 && _lossRemarks.text.trim().isEmpty) {
      return 'Record where the recoverable residue is held in the loss and residue remarks.';
    }
    if ((output == 0 || (loss > 0 && _lossReason == 'other')) &&
        _lossRemarks.text.trim().isEmpty) {
      return 'Enter remarks explaining the production loss or failed batch.';
    }
    return null;
  }

  bool _hasDeviation(Map<int, int> requirements, Map<int, int?> actuals) =>
      requirements.entries.any((requirement) {
        final actual = actuals[requirement.key];
        return actual != null && actual != requirement.value;
      });

  Widget _measuredFields(FeedFormula formula) {
    final offline = context.watch<OfflineSync?>()?.reads.offline == true;
    final planned = _plannedKg;
    final requirements = planned == null
        ? null
        : _requirements(formula, planned);
    final requiredTotal = requirements?.values.fold<int>(
      0,
      (sum, value) => sum + value,
    );
    final allowance = planned == null || requiredTotal == null
        ? null
        : requiredTotal - planned;
    final expectedLossRate = formula.expectedLossPercent;
    final expectedRate = parseProductionKg(expectedLossRate ?? '');
    final expectedLoss = requiredTotal == null || expectedRate == null
        ? null
        : scaleIngredientKg(expectedRate, 100000, requiredTotal);
    final output = parseProductionKg(_output.text);
    final recoverable = _recoverableKg;
    final actuals = _actuals(formula);
    final input = actuals.values.contains(null)
        ? null
        : actuals.values.fold<int>(0, (sum, quantity) => sum + quantity!);
    final loss = input == null || output == null || recoverable == null
        ? null
        : input - output - recoverable;
    final showLossFields = (loss != null && loss > 0) || output == 0;
    final style = Theme.of(context).textTheme.titleMedium;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        FeedTrackSurface(
          color: AppTheme.platinum,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(formula.name ?? 'Formulation', style: style),
              if (formula.versionNumber case final version?)
                Text('Version $version'),
              if (offline)
                const Text(
                  'Offline. Formulation and stock data may be out of date.',
                ),
              FeedTrackAmountRow(
                'Reference batch',
                _displayKg(formula.baseQuantityKg),
              ),
              if (planned != null) ...[
                FeedTrackAmountRow('Planned production', _displayKg(planned)),
                FeedTrackAmountRow(
                  'Total formulated input',
                  _displayKg(requiredTotal),
                ),
                FeedTrackAmountRow(
                  'Additional allowance',
                  _displayKg(allowance),
                ),
                FeedTrackAmountRow(
                  'Expected loss rate',
                  expectedLossRate == null
                      ? 'Not configured'
                      : '$expectedLossRate%',
                ),
                if (expectedLoss != null && requiredTotal != null) ...[
                  FeedTrackAmountRow('Expected loss', _displayKg(expectedLoss)),
                  FeedTrackAmountRow(
                    'Expected finished output',
                    _displayKg(requiredTotal - expectedLoss),
                  ),
                ],
              ],
              if (formula.notes case final notes?) Text(notes),
              for (final item in formula.items)
                _ingredientFields(
                  item,
                  requirements?[item.rawMaterialId],
                  actuals[item.rawMaterialId],
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text('Measured output', style: style),
        const SizedBox(height: 8),
        _numberField(_output, 'Actual finished feed output (kg)'),
        const SizedBox(height: 10),
        _numberField(
          _recoverable,
          'Recoverable residue (kg)',
          hint: 'Optional',
        ),
        if ((recoverable ?? 0) > 0)
          Text(
            'Record where the residue is held in the loss and residue remarks.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (requirements != null && _hasDeviation(requirements, actuals)) ...[
          const SizedBox(height: 10),
          _remarksField(_remarks, 'Ingredient deviation remarks'),
        ],
        if (showLossFields) ...[
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _lossReason,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Production loss reason',
            ),
            items: [
              for (final reason in productionLossReasons.entries)
                DropdownMenuItem(value: reason.key, child: Text(reason.value)),
            ],
            onChanged: _saving
                ? null
                : (reason) {
                    _lossReason = reason;
                    _changed();
                  },
          ),
        ],
        if (showLossFields || (recoverable ?? 0) > 0) ...[
          const SizedBox(height: 10),
          _remarksField(_lossRemarks, 'Loss and residue remarks'),
        ],
        const SizedBox(height: 12),
        FeedTrackSurface(
          color: AppTheme.platinum,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Batch summary', style: style),
              FeedTrackAmountRow('Materials used', _displayKg(input)),
              FeedTrackAmountRow('Actual output', _displayKg(output)),
              if (output != null)
                Text(
                  '${output ~/ 50000} full 50 kg sacks + ${formatProductionKg(output % 50000)} kg loose',
                ),
              if (recoverable != null && recoverable > 0)
                FeedTrackAmountRow(
                  'Recoverable residue',
                  _displayKg(recoverable),
                ),
              FeedTrackAmountRow(
                'Production loss',
                _displayKg(loss != null && loss >= 0 ? loss : null),
              ),
              if (loss != null && loss >= 0 && input! > 0)
                FeedTrackAmountRow(
                  'Loss rate',
                  productionPercentage(loss, input),
                ),
              FeedTrackAmountRow(
                'Production yield',
                input != null &&
                        input > 0 &&
                        loss != null &&
                        loss >= 0 &&
                        output != null
                    ? productionPercentage(output, input)
                    : '—',
              ),
              if (loss != null && loss < 0)
                Text(
                  'Finished output and recoverable residue exceed the materials used.',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
        if (_inputError case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ),
        const SizedBox(height: 12),
        if (_saving) const LinearProgressIndicator(),
        FilledButton(
          onPressed: _saving || _formulaRefreshRequired
              ? null
              : () => _save(formula),
          child: Text(_saving ? 'Saving production…' : 'Save Production'),
        ),
      ],
    );
  }

  String _displayKg(int? value) =>
      value == null ? '—' : '${formatProductionKg(value)} kg';

  Widget _ingredientFields(FeedFormulaItem item, int? required, int? actual) {
    final available = item.reservedStockKg == null
        ? null
        : item.availableStockKg;
    final remaining = required == null || available == null
        ? null
        : available - required;
    final actualRemaining = actual == null || available == null
        ? null
        : available - actual;
    final badge = remaining == null
        ? null
        : switch (remaining) {
            < 0 => FeedTrackStatusBadge(
              'out_of_stock',
              displayText: 'Short ${_displayKg(-remaining)}',
            ),
            _ when item.reorderKg > 0 && remaining <= item.reorderKg =>
              const FeedTrackStatusBadge(
                'low_stock',
                displayText: 'Low after planned use',
              ),
            _ => const FeedTrackStatusBadge(
              'in_stock',
              displayText: 'Sufficient stock',
            ),
          };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 24),
        Text(item.materialName, style: Theme.of(context).textTheme.titleSmall),
        FeedTrackAmountRow(
          'Available stock',
          available == null ? 'Unverified' : _displayKg(available),
        ),
        if (available == null) ...[
          FeedTrackAmountRow('Physical stock', _displayKg(item.stockKg)),
          const Text('Refresh the formulation to check reservations.'),
        ],
        FeedTrackAmountRow('Required', _displayKg(required)),
        FeedTrackAmountRow(
          'Remaining after planned use',
          _displayKg(remaining),
        ),
        if (badge != null) Align(alignment: Alignment.centerLeft, child: badge),
        if (required != null) ...[
          const SizedBox(height: 8),
          _numberField(
            _ingredientController(item),
            'Actual ${item.materialName} used (kg)',
            onChanged: () => _editedIngredients.add(item.rawMaterialId),
          ),
          if (actual != null && actual != required)
            FeedTrackAmountRow(
              'Difference from required',
              _displayKg(actual - required),
            ),
          if (actualRemaining != null &&
              actualRemaining < 0 &&
              actual != required)
            Align(
              alignment: Alignment.centerLeft,
              child: FeedTrackStatusBadge(
                'out_of_stock',
                displayText:
                    'Actual use exceeds stock by ${_displayKg(-actualRemaining)}',
              ),
            ),
        ],
      ],
    );
  }

  Widget _numberField(
    TextEditingController controller,
    String label, {
    String? hint,
    VoidCallback? onChanged,
  }) => TextField(
    controller: controller,
    enabled: !_saving,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(labelText: label, hintText: hint),
    onChanged: (_) {
      onChanged?.call();
      _changed();
    },
  );

  Widget _remarksField(TextEditingController controller, String label) =>
      TextField(
        controller: controller,
        enabled: !_saving,
        maxLines: 2,
        decoration: InputDecoration(labelText: label, alignLabelWithHint: true),
        onChanged: (_) => _changed(),
      );
}

import 'dart:async';

import 'package:flutter/material.dart';

import '../../api/api_exception.dart';
import '../../app/feedtrack_ui.dart';
import '../../app/theme.dart';
import '../../models/cashier_amounts.dart';
import '../../models/feed_formula.dart';
import '../../models/feed_product.dart';
import '../../models/load_status.dart';
import '../../models/mobile_production_batch.dart';
import '../../models/mobile_production_requests.dart';
import '../../models/mobile_production_status.dart';
import '../../models/production_quantities.dart';
import '../../models/transaction_requests.dart';
import '../../offline/offline_reads.dart';
import '../../providers/feed_provider.dart';
import '../../providers/mobile_production_provider.dart';
import '../../providers/production_offline_provider.dart';
import '../../providers/provisional_inventory_provider.dart';
import '../../services/feed_formula_service.dart';
import 'production_feed_category.dart';
import 'widgets/lifecycle_ingredient_requirements.dart';
import 'widgets/lifecycle_quantity_input.dart';

class CreateProductionBatchForm extends StatefulWidget {
  const CreateProductionBatchForm({
    required this.production,
    required this.feeds,
    required this.formulas,
    this.readiness,
    this.inventory,
    this.now,
    super.key,
  });

  final MobileProductionProvider production;
  final FeedProvider feeds;
  final FeedFormulaService formulas;
  final ProductionOfflineProvider? readiness;
  final ProvisionalInventoryProvider? inventory;
  final DateTime Function()? now;

  @override
  State<CreateProductionBatchForm> createState() =>
      _CreateProductionBatchFormState();
}

class _CreateProductionBatchFormState extends State<CreateProductionBatchForm> {
  static const _stale =
      'The selected formulation has changed. Reload the current formulation before creating a new production batch.';
  static const _unverified =
      'This formulation has not been verified for offline production. Refresh production data while connected.';
  static const _noFormula = 'No usable formulation is available for this feed.';

  final _quantity = TextEditingController();
  final _remarks = TextEditingController();
  final _scroll = ScrollController();
  late final MobileProductionCreationIntent _intent;
  late final ({String scope, int generation})? _account;
  late final Listenable _changes;
  late DateTime _date;
  ProductionFeedCategory? _category;
  String _density = '';
  FeedProduct? _feed;
  List<FeedFormulaOption> _options = const [];
  int? _optionId;
  FeedFormula? _formula;
  ProductionBatchUnit _unit = ProductionBatchUnit.kilograms;
  int _request = 0;
  bool _loading = false;
  bool _verified = false;
  DateTime? _verifiedAt;
  bool _reloadRequired = false;
  bool _checking = false;
  bool _quantityEdited = false;
  String? _unitError;
  String? _formulaError;
  String? _submissionError;

  bool get _active =>
      mounted &&
      _account != null &&
      widget.production.activeAccount == _account;
  int? get _planned => LifecycleQuantityInput.grams(_quantity.text, _unit);
  bool get _validRemarks =>
      _remarks.text.runes.length <= maxMobileProductionTextLength;

  @override
  void initState() {
    super.initState();
    _account = widget.production.activeAccount;
    _intent = MobileProductionCreationIntent.allocate();
    _date = DateUtils.dateOnly(
      CashierAmounts.businessDate((widget.now ?? DateTime.now)()),
    );
    _changes = Listenable.merge([
      widget.production,
      widget.feeds,
      widget.readiness,
      widget.inventory,
    ]);
    if (widget.feeds.status == LoadStatus.initial) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_active) unawaited(widget.feeds.loadFeeds());
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _quantity.dispose();
    _remarks.dispose();
    super.dispose();
  }

  Map<int, int>? _requirements(FeedFormula? formula, int? planned) {
    if (formula == null || planned == null) return null;
    return scaleProductionIngredients(
      {for (final item in formula.items) item.rawMaterialId: item.referenceKg},
      formula.baseQuantityKg,
      planned,
    );
  }

  bool _knownChanged(FeedFormula? formula) {
    if (formula == null) return false;
    final readiness = widget.readiness?.state;
    final downloaded = readiness?.lastSuccessfulDownload;
    if (readiness?.cacheVerified != true ||
        downloaded == null ||
        _verifiedAt == null ||
        !downloaded.isAfter(_verifiedAt!)) {
      return false;
    }
    return readiness!.formulations[formula.feedId]?[formula.id] !=
        formula.version;
  }

  bool _isVerified(FeedFormula? formula) =>
      _verified && !_reloadRequired && !_knownChanged(formula);

  Future<T> _readFormulation<T>(Future<T> Function() read) =>
      widget.readiness?.canFetchLive == true
      ? OfflineReads.live(() => OfflineReads.verifyWrites(read))
      : read();

  void _clearFormula() {
    _request++;
    _options = const [];
    _optionId = null;
    _formula = null;
    _verified = false;
    _loading = false;
    _reloadRequired = false;
    _formulaError = null;
    _submissionError = null;
  }

  void _selectCategory(ProductionFeedCategory? category) {
    if (category == _category) return;
    setState(() {
      _category = category;
      _density = '';
      if (_feed == null || category?.includes(_feed!) != true) {
        _feed = null;
        _clearFormula();
      }
    });
  }

  void _selectDensity(String? density) {
    setState(() {
      _density = density ?? '';
      if (_density.isNotEmpty && _feed?.density != _density) {
        _feed = null;
        _clearFormula();
      }
    });
  }

  void _selectFeed(FeedProduct feed) {
    setState(() {
      _feed = feed;
      _clearFormula();
    });
    unawaited(_loadOptions(feed));
  }

  bool _current(int request) => _active && request == _request;

  Future<void> _loadOptions(FeedProduct feed, {int? preferred}) async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _formula = null;
      _verified = false;
      _reloadRequired = false;
      _formulaError = null;
      _submissionError = null;
      _optionId = null;
      _options = const [];
    });
    try {
      final options = await _readFormulation(
        () => widget.formulas.getOptions(feed.id),
      );
      if (!_current(request)) return;
      final matching = options
          .where((item) => item.id == preferred)
          .firstOrNull;
      final option = options.length == 1 ? options.single : matching;
      setState(() {
        _options = options;
        _loading = option != null;
        if (options.isEmpty) _formulaError = _noFormula;
      });
      if (option != null) await _loadFormula(feed, option);
    } on ApiException catch (failure) {
      if (_current(request)) _showFormulaError(failure);
    }
  }

  Future<void> _loadFormula(FeedProduct feed, FeedFormulaOption option) async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _optionId = option.id;
      _formula = null;
      _verified = false;
      _formulaError = null;
      _submissionError = null;
    });
    try {
      final formula = await _readFormulation(
        () => widget.formulas.getFormula(
          feed.id,
          formulaId: option.id,
          expectedOption: option,
        ),
      );
      if (!_current(request)) return;
      var verified = await widget.production.verifyFormulation(formula);
      if (!verified &&
          _current(request) &&
          widget.readiness?.canFetchLive == true) {
        await _readFormulation(widget.feeds.feedService.getFeeds);
        if (!_current(request)) return;
        verified = await widget.production.verifyFormulation(formula);
      }
      if (!_current(request)) return;
      setState(() {
        _formula = formula;
        _verified = verified;
        _verifiedAt = verified ? (widget.now ?? DateTime.now)() : null;
        _loading = false;
      });
    } on ApiException catch (failure) {
      if (_current(request)) _showFormulaError(failure);
    }
  }

  void _showFormulaError(ApiException failure) {
    final reload =
        failure.code == 'formula_changed' ||
        failure.code == 'formula_refresh_required';
    setState(() {
      _loading = false;
      _verified = false;
      _reloadRequired = reload;
      _formulaError = reload
          ? _stale
          : failure.statusCode == 404
          ? _noFormula
          : failure.transportFailure && widget.readiness?.canFetchLive != true
          ? _unverified
          : failure.message;
    });
  }

  void _changeUnit(ProductionBatchUnit unit) {
    if (_unit == unit) return;
    final previous = _planned;
    final converted = previous == null
        ? null
        : LifecycleQuantityInput.convert(previous, unit);
    setState(() {
      _unitError = _quantity.text.trim().isNotEmpty && converted == null
          ? 'Enter a quantity in the new unit. The previous entry could not be converted exactly.'
          : null;
      _unit = unit;
      if (converted != null || _unitError != null) {
        _quantity.text = converted ?? '';
      }
      _submissionError = null;
    });
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(1),
      lastDate: DateTime(9999, 12, 31),
    );
    if (_active && date != null) setState(() => _date = date);
  }

  bool _canSubmit(
    FeedProduct? feed,
    FeedFormula? formula,
    Map<int, int>? requirements,
  ) =>
      widget.production.canCreateProduction &&
      !_checking &&
      !_loading &&
      feed != null &&
      _feed?.id == feed.id &&
      formula != null &&
      _isVerified(formula) &&
      _validRemarks &&
      requirements != null &&
      formula.items.every((item) {
        final inventory = widget.inventory;
        final stock = inventory == null
            ? item.verifiedProductionAvailableKg
            : inventory.projection?.safeAvailable(item.rawMaterialId);
        return stock != null && stock >= requirements[item.rawMaterialId]!;
      });

  Future<void> _submit(
    FeedProduct feed,
    FeedFormula formula,
    int planned,
    Map<int, int> requirements,
  ) async {
    if (!_active || !_canSubmit(feed, formula, requirements)) return;
    final request = MobileProductionCreateRequest(
      intent: _intent,
      feed: feed,
      formula: formula,
      batchDate: _date,
      plannedQuantityGrams: planned,
      remarks: _remarks.text.isEmpty ? null : _remarks.text,
    );
    await _perform(() async {
      await _readFormulation(
        () => widget.formulas.verifyForProduction(
          feed.id,
          formula,
          formulaId: formula.id,
        ),
      );
      if (!mounted || !_active) return null;
      if (!_isVerified(formula)) {
        throw const MobileProductionException(
          'production_refresh_required',
          _unverified,
        );
      }
      final formulated = requirements.values.fold(
        0,
        (sum, value) => sum + value,
      );
      final date = MaterialLocalizations.of(context)
          .formatMediumDate(request.batchDate);
      final confirmed = await feedTrackConfirm(
        context,
        title: 'Create Production Batch',
        message:
            '${feed.name}\n${formula.name ?? 'Formulation'} · v${formula.versionNumber ?? _options.firstWhere((option) => option.id == formula.id).version}\n'
            '$date\nPlanned ${formatProductionKg(planned)} kg\nFormulated input ${formatProductionKg(formulated)} kg',
        action: 'Record Pending Batch',
      );
      if (!_active || !confirmed) return null;
      final readiness = widget.readiness;
      if (readiness?.canFetchLive == true) {
        await readiness!.refreshAllocation();
      }
      if (!_active) return null;
      if (!_isVerified(formula)) {
        throw const MobileProductionException(
          'production_refresh_required',
          _unverified,
        );
      }
      return widget.production.createProduction(request);
    });
  }

  Future<void> _perform(
    Future<MobileProductionBatch?> Function() action,
  ) async {
    if (!_active || _checking) return;
    setState(() {
      _checking = true;
      _submissionError = null;
    });
    MobileProductionBatch? result;
    try {
      result = await action();
    } on ApiException catch (failure) {
      if (_active) _showFormulaError(failure);
    } on MobileProductionException catch (failure) {
      if (_active) {
        setState(() {
          _submissionError = failure.message;
          if (failure.code == 'production_refresh_required') _verified = false;
        });
        if (widget.production.unconfirmedCreation != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_active && _scroll.hasClients) _scroll.jumpTo(0);
          });
        }
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
    if (mounted && _active && result != null) {
      Navigator.of(context).pop(result);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _changes,
    builder: (context, _) {
      final active = _active && widget.production.capabilities.canPrepareBatch;
      final frozen = widget.production.unconfirmedCreation;
      final busy = _checking || widget.production.isRecording;
      return PopScope(
        canPop: !busy,
        child: Scaffold(
          backgroundColor: AppTheme.platinum,
          appBar: AppBar(
            title: const Text('Create Production Batch'),
            backgroundColor: AppTheme.blackForest,
            foregroundColor: AppTheme.white,
          ),
          body: !active
              ? const Center(
                  child: Text(
                    'Production preparation is unavailable for this account.',
                  ),
                )
              : SafeArea(
                  child: ListView(
                    controller: _scroll,
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (!widget
                          .production
                          .capabilities
                          .operationalCreationEnabled)
                        const Text(
                          'Lifecycle production recording is not yet enabled. Inventory protection and synchronization must be completed before new batches can be recorded.',
                        ),
                      if (frozen != null) ...[
                        const SizedBox(height: 12),
                        _section('Previous recording', [
                          Text(
                            '${frozen.feed.name} · ${formatProductionKg(frozen.plannedQuantityGrams)} kg',
                          ),
                          if (_submissionError case final message?)
                            _error(context, message),
                          Text(
                            widget.production.canRetryUnconfirmed
                                ? 'The journal has no matching batch. You can retry the original request.'
                                : 'Check the local journal before retrying this request.',
                          ),
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => _perform(
                                    widget.production.recoverCreation,
                                  ),
                            child: const Text('Check Local Journal'),
                          ),
                          if (widget.production.canRetryUnconfirmed)
                            FilledButton(
                              onPressed: busy
                                  ? null
                                  : () => _perform(
                                      widget
                                          .production
                                          .retryUnconfirmedCreation,
                                    ),
                              child: const Text('Retry Original Request'),
                            ),
                        ]),
                      ],
                      _buildDraft(busy || frozen != null),
                      if (frozen == null && _submissionError != null)
                        _error(context, _submissionError!),
                    ],
                  ),
                ),
        ),
      );
    },
  );

  Widget _buildDraft(bool locked) {
    final feeds = widget.feeds.feeds
        .where((feed) => _category?.includes(feed) == true)
        .toList();
    final densities =
        feeds
            .map((feed) => feed.density)
            .nonNulls
            .where((value) => value.trim().isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    final density = densities.contains(_density) ? _density : '';
    final products = feeds
        .where((feed) => density.isEmpty || feed.density == density)
        .toList();
    final feed = products.where((item) => item.id == _feed?.id).firstOrNull;
    final formula = feed == null ? null : _formula;
    final planned = _planned;
    final requirements = _requirements(formula, planned);
    final selectedOption = _options
        .where((option) => option.id == _optionId)
        .firstOrNull;
    final reload = _reloadRequired || _knownChanged(formula);
    final verified = _isVerified(formula);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _section('Feed product', [
          _dropdown(
            'Feed category',
            _category,
            ProductionFeedCategory.values,
            (category) => category.label,
            locked ? null : _selectCategory,
          ),
          if (densities.isNotEmpty)
            _dropdown(
              'Feed density',
              density,
              ['', ...densities],
              (name) => name.isEmpty ? 'All densities' : name,
              locked ? null : _selectDensity,
            ),
          _dropdown(
            'Feed product',
            feed?.id,
            products.map((item) => item.id),
            (id) => products.firstWhere((item) => item.id == id).name,
            locked
                ? null
                : (id) {
                    if (id != null) {
                      _selectFeed(products.firstWhere((item) => item.id == id));
                    }
                  },
          ),
          if (widget.feeds.status == LoadStatus.loading)
            const LinearProgressIndicator(),
          if (widget.feeds.status == LoadStatus.error)
            FeedTrackEmptyState(
              widget.feeds.error ?? 'Unable to load feed products.',
              retry: locked ? null : widget.feeds.loadFeeds,
            ),
        ]),
        _section('Formulation', [
          if (feed == null)
            const Text('Select a feed product to see its usable formulations.'),
          if (feed != null && _options.isNotEmpty)
            _dropdown(
              'Usable formulation',
              selectedOption?.id,
              _options.map((option) => option.id),
              (id) => _options.firstWhere((option) => option.id == id).label,
              locked || reload
                  ? null
                  : (id) {
                      if (id != null) {
                        unawaited(
                          _loadFormula(
                            feed,
                            _options.firstWhere((option) => option.id == id),
                          ),
                        );
                      }
                    },
            ),
          if (_loading)
            const LinearProgressIndicator(
              semanticsLabel: 'Loading formulation',
            ),
          if (feed != null &&
              !_loading &&
              (reload ||
                  _formulaError != null ||
                  formula != null && !verified)) ...[
            _error(context, reload ? _stale : _formulaError ?? _unverified),
            TextButton(
              onPressed: locked
                  ? null
                  : () => _loadOptions(feed, preferred: _optionId),
              child: const Text('Reload Formulation'),
            ),
          ],
          if (formula != null && verified)
            const Text('Verified for offline production'),
        ]),
        _section('Production details', [
          OutlinedButton.icon(
            onPressed: locked ? null : _pickDate,
            icon: const Icon(Icons.calendar_today_outlined),
            label: Text(
              'Production date · ${MaterialLocalizations.of(context).formatMediumDate(_date)}',
            ),
          ),
          LifecycleQuantityInput(
            controller: _quantity,
            unit: _unit,
            enabled: !locked,
            error:
                _unitError ??
                (_quantityEdited && planned == null
                    ? 'Enter a positive quantity with up to three decimals (maximum 99999999.999 kg).'
                    : null),
            onUnitChanged: _changeUnit,
            onChanged: () => setState(() {
              _quantityEdited = true;
              _unitError = null;
              _submissionError = null;
            }),
          ),
          TextField(
            controller: _remarks,
            enabled: !locked,
            maxLines: 3,
            onChanged: (_) => setState(() => _submissionError = null),
            decoration: InputDecoration(
              labelText: 'Remarks (optional)',
              errorText: _validRemarks
                  ? null
                  : 'Use at most $maxMobileProductionTextLength characters.',
            ),
          ),
        ]),
        if (formula != null && planned != null && requirements == null)
          _error(context, 'The formulation cannot be scaled to this quantity.'),
        if (formula != null && planned != null && requirements != null)
          _section(null, [
            LifecycleIngredientRequirements(
              formula: formula,
              plannedGrams: planned,
              requirements: requirements,
              projection: widget.inventory?.projection,
              useAuthoritativeInventory: widget.inventory != null,
            ),
          ]),
        FilledButton(
          onPressed: !locked && _canSubmit(feed, formula, requirements)
              ? () => _submit(feed!, formula!, planned!, requirements!)
              : null,
          child: Text(
            _checking ? 'Checking batch…' : 'Create Production Batch',
          ),
        ),
      ],
    );
  }

  Widget _dropdown<T>(
    String label,
    T? selected,
    Iterable<T> values,
    String Function(T) display,
    ValueChanged<T?>? onChanged,
  ) => DropdownButtonFormField<T>(
    key: ValueKey((label, selected)),
    initialValue: selected,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final value in values)
        DropdownMenuItem<T>(
          value: value,
          child: Text(display(value), overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: onChanged,
  );

  Widget _section(String? title, List<Widget> children) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (title != null)
          Text(title, style: Theme.of(context).textTheme.titleMedium),
        ...children,
      ],
    ),
  );

  Widget _error(BuildContext context, String message) => Semantics(
    liveRegion: true,
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}

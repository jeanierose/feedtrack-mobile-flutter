import 'account_notifier.dart';

import '../api/api_exception.dart';
import '../models/load_status.dart';
import '../models/production_batch.dart';
import '../models/transaction_requests.dart';
import '../services/production_batch_service.dart';

class ProductionBatchProvider extends AccountNotifier {
  final ProductionBatchService productionBatchService;

  ProductionBatchProvider({ProductionBatchService? productionBatchService})
    : productionBatchService =
          productionBatchService ?? ProductionBatchService();

  LoadStatus status = LoadStatus.initial;
  String? error;
  int? createdBatchId;
  LoadStatus historyStatus = LoadStatus.initial;
  List<ProductionBatch> batches = const [];
  String? historyError;
  int? _nextPage;
  Future<void>? _historyFlight;
  bool _loadingMore = false;

  bool get hasMoreBatches => _nextPage != null;

  Future<void> reloadHistoryAfterAction() async {
    await _historyFlight;
    await loadHistory();
  }

  Future<void> loadHistory({bool more = false}) {
    if (_historyFlight case final active?) {
      return !more && _loadingMore ? active.then((_) => loadHistory()) : active;
    }
    final page = more ? _nextPage : 1;
    if (page == null) return Future.value();
    _loadingMore = more;
    return _historyFlight = Future<void>.microtask(
      () => _loadHistory(page, more: more),
    ).whenComplete(() => _historyFlight = null);
  }

  Future<void> _loadHistory(int page, {required bool more}) async {
    historyStatus = LoadStatus.loading;
    historyError = null;
    notifyListeners();
    try {
      final result = await productionBatchService.getBatches(page: page);
      final byId = {
        if (more)
          for (final batch in batches) batch.id: batch,
        for (final batch in result.batches) batch.id: batch,
      };
      batches = byId.values.toList(growable: false);
      _nextPage = result.nextPage;
      historyStatus = batches.isEmpty ? LoadStatus.empty : LoadStatus.success;
    } catch (exception) {
      historyStatus = LoadStatus.error;
      historyError = _messageFor(exception);
    }
    notifyListeners();
  }

  Future<int> createBatch(ProductionBatchRequest request) async {
    if (status == LoadStatus.loading) {
      throw StateError('A production batch is already being saved.');
    }
    status = LoadStatus.loading;
    error = null;
    createdBatchId = null;
    notifyListeners();

    try {
      final id = await productionBatchService.createBatch(request);
      createdBatchId = id;
      status = LoadStatus.success;
      return id;
    } catch (exception) {
      status = LoadStatus.error;
      error = _messageFor(exception);
      rethrow;
    } finally {
      notifyListeners();
    }
  }

  String _messageFor(Object exception) {
    if (exception is ApiException) {
      return exception.message;
    }

    return exception.toString().replaceFirst('Exception: ', '');
  }
}

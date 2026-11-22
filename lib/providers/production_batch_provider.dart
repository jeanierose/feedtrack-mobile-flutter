import 'package:flutter/foundation.dart';

import '../api/api_exception.dart';
import '../models/load_status.dart';
import '../models/transaction_requests.dart';
import '../services/production_batch_service.dart';

class ProductionBatchProvider extends ChangeNotifier {
  final ProductionBatchService productionBatchService;

  ProductionBatchProvider({ProductionBatchService? productionBatchService})
    : productionBatchService =
          productionBatchService ?? ProductionBatchService();

  LoadStatus status = LoadStatus.initial;
  String? error;
  int? createdBatchId;

  Future<int> createBatch(ProductionBatchRequest request) async {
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

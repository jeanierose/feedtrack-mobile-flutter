import 'account_notifier.dart';

import '../api/api_exception.dart';
import '../models/load_status.dart';
import '../models/transaction_requests.dart';
import '../services/sale_service.dart';

class SaleProvider extends AccountNotifier {
  final SaleService saleService;

  SaleProvider({SaleService? saleService})
    : saleService = saleService ?? SaleService();

  LoadStatus status = LoadStatus.initial;
  String? error;
  int? createdSaleId;

  Future<int> createWalkInSale(CreateWalkInSaleRequest request) async {
    if (status == LoadStatus.loading) {
      throw StateError('A sale is already in progress.');
    }
    status = LoadStatus.loading;
    error = null;
    createdSaleId = null;
    notifyListeners();

    try {
      final id = await saleService.createWalkInSale(request);
      createdSaleId = id;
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

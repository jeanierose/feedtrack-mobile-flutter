import 'package:flutter/foundation.dart';

import '../api/api_exception.dart';
import '../models/dashboard_summary.dart';
import '../models/load_status.dart';
import '../services/dashboard_service.dart';

class DashboardProvider extends ChangeNotifier {
  final DashboardService dashboardService;

  DashboardProvider({DashboardService? dashboardService})
    : dashboardService = dashboardService ?? DashboardService();

  LoadStatus productionStatus = LoadStatus.initial;
  LoadStatus cashierStatus = LoadStatus.initial;
  DashboardSummary? productionSummary;
  DashboardSummary? cashierSummary;
  String? productionError;
  String? cashierError;

  Future<void> loadProductionSummary() async {
    productionStatus = LoadStatus.loading;
    productionError = null;
    notifyListeners();

    try {
      productionSummary = await dashboardService.getProductionSummary();
      productionStatus = LoadStatus.success;
    } catch (exception) {
      productionSummary = null;
      productionStatus = LoadStatus.error;
      productionError = _messageFor(exception);
    } finally {
      notifyListeners();
    }
  }

  Future<void> loadCashierSummary() async {
    cashierStatus = LoadStatus.loading;
    cashierError = null;
    notifyListeners();

    try {
      cashierSummary = await dashboardService.getCashierSummary();
      cashierStatus = LoadStatus.success;
    } catch (exception) {
      cashierSummary = null;
      cashierStatus = LoadStatus.error;
      cashierError = _messageFor(exception);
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

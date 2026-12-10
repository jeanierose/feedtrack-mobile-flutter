import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/customer_service_request.dart';
import '../models/load_status.dart';
import '../services/service_request_service.dart';

class ServiceRequestProvider extends ChangeNotifier {
  ServiceRequestProvider({ServiceRequestService? service})
    : _service = service ?? ServiceRequestService();

  final ServiceRequestService _service;
  List<CustomerServiceRequest> requests = const [];
  LoadStatus historyStatus = LoadStatus.initial;
  String? historyError;
  bool submitting = false;
  bool _disposed = false;
  Future<void>? _historyFlight;

  Future<void> loadHistory() =>
      _historyFlight ??= Future<void>.microtask(_loadHistory)
          .whenComplete(() => _historyFlight = null);

  Future<void> reloadHistoryAfterAction() async {
    await _historyFlight;
    await loadHistory();
  }

  Future<void> _loadHistory() async {
    if (_disposed) return;
    historyStatus = LoadStatus.loading;
    historyError = null;
    notifyListeners();
    try {
      final saved = await _service.history();
      if (_disposed) return;
      requests = saved;
      historyStatus = saved.isEmpty ? LoadStatus.empty : LoadStatus.success;
    } catch (error) {
      if (_disposed) return;
      historyStatus = LoadStatus.error;
      historyError = error.toString();
    }
    notifyListeners();
  }

  Future<CustomerServiceRequest> submit(Map<String, Object?> data) async {
    if (submitting) {
      throw StateError('A service request is already in progress.');
    }
    submitting = true;
    notifyListeners();
    try {
      final saved = await _service.submit(data);
      if (!_disposed) {
        requests = [
          saved,
          ...requests.where((request) => request.id != saved.id),
        ];
        unawaited(reloadHistoryAfterAction());
      }
      return saved;
    } finally {
      submitting = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

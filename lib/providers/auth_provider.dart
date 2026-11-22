import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../models/user.dart';
import '../repositories/auth_repository.dart';
import '../services/auth_service.dart';
import '../services/storage_service.dart';

class AuthProvider extends ChangeNotifier {
  AuthProvider({AuthRepository? authRepository}) {
    if (authRepository != null) {
      _repository = authRepository;
      return;
    }

    final storageService = StorageService();
    _repository = AuthRepository(
      authService: AuthService(
        apiClient: ApiClient(
          storageService: storageService,
          onUnauthorized: handleUnauthorized,
        ),
        storageService: storageService,
      ),
    );
  }

  late final AuthRepository _repository;

  User? _user;
  bool _isRestoring = true;
  bool _isSubmitting = false;
  bool _isCheckingConnection = false;
  String? _error;
  String? _connectionMessage;
  bool? _isConnectionHealthy;

  User? get user => _user;
  bool get isRestoring => _isRestoring;
  bool get isSubmitting => _isSubmitting;
  bool get isCheckingConnection => _isCheckingConnection;
  String? get error => _error;
  String? get connectionMessage => _connectionMessage;
  bool? get isConnectionHealthy => _isConnectionHealthy;
  bool get isAuthenticated => _user != null;

  Future<void> restoreSession() async {
    _isRestoring = true;
    _error = null;
    notifyListeners();

    try {
      _user = await _repository.restoreSession();
    } catch (error) {
      _user = null;
      _error = _messageFor(error);
    } finally {
      _isRestoring = false;
      notifyListeners();
    }
  }

  Future<void> login(String email, String password) async {
    if (_isSubmitting) {
      return;
    }

    _isSubmitting = true;
    _error = null;
    notifyListeners();

    try {
      final session = await _repository.login(email, password);
      _user = session.user;
    } catch (error) {
      _user = null;
      _error = _messageFor(error);
      rethrow;
    } finally {
      _isSubmitting = false;
      notifyListeners();
    }
  }

  Future<void> checkServerConnection() async {
    if (_isCheckingConnection) {
      return;
    }

    _isCheckingConnection = true;
    _connectionMessage = null;
    _isConnectionHealthy = null;
    notifyListeners();

    try {
      final result = await _repository.checkServerConnection();
      _connectionMessage = result.message;
      _isConnectionHealthy = result.isConnected;
    } catch (error) {
      _connectionMessage = _messageFor(error);
      _isConnectionHealthy = false;
    } finally {
      _isCheckingConnection = false;
      notifyListeners();
    }
  }

  Future<String> registerCustomer({
    required String firstName,
    required String lastName,
    required String email,
    required String phone,
    required String address,
    required String password,
    required String passwordConfirmation,
  }) async {
    _isSubmitting = true;
    _error = null;
    notifyListeners();

    try {
      return await _repository.registerCustomer(
        firstName: firstName,
        lastName: lastName,
        email: email,
        phone: phone,
        address: address,
        password: password,
        passwordConfirmation: passwordConfirmation,
      );
    } catch (error) {
      _error = _messageFor(error);
      rethrow;
    } finally {
      _isSubmitting = false;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    await _repository.logout();
    _user = null;
    _error = null;
    notifyListeners();
  }

  void clearError() {
    if (_error == null) {
      return;
    }

    _error = null;
    notifyListeners();
  }

  void clearConnectionMessage() {
    if (_connectionMessage == null && _isConnectionHealthy == null) {
      return;
    }

    _connectionMessage = null;
    _isConnectionHealthy = null;
    notifyListeners();
  }

  void handleUnauthorized() {
    if (_user == null) {
      return;
    }

    _user = null;
    _error = 'Your session has expired. Please sign in again.';
    notifyListeners();
  }

  String _messageFor(Object error) {
    if (error is ApiException) {
      return error.message;
    }

    return error.toString().replaceFirst('Exception: ', '');
  }
}

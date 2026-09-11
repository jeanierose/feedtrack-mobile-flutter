import 'package:flutter/foundation.dart';

import '../models/user.dart';
import '../services/auth_service.dart';

class AuthProvider extends ChangeNotifier {
  final AuthService authService;

  AuthProvider({
    required this.authService,
  });

  User? _user;

  bool _isLoading = false;

  String? _error;

  User? get user => _user;

  bool get isLoading => _isLoading;

  String? get error => _error;

  bool get isAuthenticated => _user != null;

  Future<void> restoreSession() async {
    _isLoading = true;
    _error = null;

    notifyListeners();

    try {
      _user = await authService.getCurrentUser();
    } catch (e) {
      _user = null;
      _error = e.toString();
    } finally {
      _isLoading = false;

      notifyListeners();
    }
  }

  Future<void> logout() async {
    await authService.logout();

    _user = null;

    notifyListeners();
  }
}
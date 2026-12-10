import '../models/auth_session.dart';
import '../models/user.dart';
import '../services/api_health_service.dart';
import '../services/auth_service.dart';

class AuthRepository {
  final AuthService _authService;
  final ApiHealthService _apiHealthService;

  AuthRepository({AuthService? authService, ApiHealthService? apiHealthService})
    : _authService = authService ?? AuthService(),
      _apiHealthService = apiHealthService ?? ApiHealthService();

  Future<AuthSession> login(String email, String password) {
    return _authService.login(email: email, password: password);
  }

  Future<User?> restoreSession() {
    return _authService.getCurrentUser();
  }

  Future<User> updateCustomerProfile(Map<String, String> fields) =>
      _authService.updateCustomerProfile(fields);

  Future<void> logout() {
    return _authService.logout();
  }

  Future<ApiHealthResult> checkServerConnection() {
    return _apiHealthService.check();
  }

  Future<String> registerCustomer({
    required String firstName,
    required String lastName,
    required String email,
    required String phone,
    required String address,
    required String password,
    required String passwordConfirmation,
  }) {
    return _authService.registerCustomer(
      firstName: firstName,
      lastName: lastName,
      email: email,
      phone: phone,
      address: address,
      password: password,
      passwordConfirmation: passwordConfirmation,
    );
  }
}

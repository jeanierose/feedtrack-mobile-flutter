import '../models/user.dart';
import '../services/auth_service.dart';
import '../services/storage_service.dart';

class AuthRepository {
  final AuthService _authService = AuthService();
  final StorageService _storageService = StorageService();

  Future<User?> login(String email, String password) async {
    final result = await _authService.login(email: email, password: password);
    
    if (result['success'] && result['user'] != null) {
      return User.fromJson(result['user']);
    } else {
      throw Exception(result['message'] ?? 'Authentication failed');
    }
  }

  Future<void> logout() async {
    await _authService.logout();
    await _storageService.clearAll();
  }
}
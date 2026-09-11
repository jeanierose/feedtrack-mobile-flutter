import '../api/api_client.dart';
import '../models/user.dart';
import 'storage_service.dart';

class AuthService {
  final ApiClient apiClient;
  final StorageService storageService;

  AuthService({
    required this.apiClient,
    required this.storageService,
  });

  Future<User?> getCurrentUser() async {
    final token = await storageService.getToken();

    if (token == null || token.isEmpty) {
      return null;
    }

    try {
      final response = await apiClient.dio.get(
        '/mobile/auth/me',
        options: Options(
          headers: {
            'Authorization': 'Bearer $token',
          },
        ),
      );

      if (response.data is Map<String, dynamic>) {
        return User.fromJson(
          response.data['user'] ??
              response.data,
        );
      }

      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> logout() async {
    final token = await storageService.getToken();

    try {
      if (token != null && token.isNotEmpty) {
        await apiClient.dio.post(
          '/mobile/auth/logout',
          options: Options(
            headers: {
              'Authorization': 'Bearer $token',
            },
          ),
        );
      }
    } finally {
      await storageService.deleteToken();
    }
  }
}
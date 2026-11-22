import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../models/auth_session.dart';
import '../models/user.dart';
import 'storage_service.dart';

class AuthService {
  final ApiClient apiClient;
  final StorageService storageService;

  AuthService({ApiClient? apiClient, StorageService? storageService})
    : this._(storageService ?? StorageService(), apiClient);

  AuthService._(StorageService storageService, ApiClient? apiClient)
    : storageService = storageService,
      apiClient = apiClient ?? ApiClient(storageService: storageService);

  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    try {
      final response = await apiClient.dio.post<Map<String, dynamic>>(
        '/mobile/auth/login',
        data: {'email': email, 'password': password},
      );

      final data = response.data ?? <String, dynamic>{};
      final token = data['token']?.toString() ?? '';
      final userPayload = data['user'];

      if (token.isEmpty || userPayload is! Map<String, dynamic>) {
        throw const ApiException(
          'Invalid or incomplete response from FeedTrack API.',
        );
      }

      final user = User.fromJson(userPayload);
      _validateMobileUser(user);
      await storageService.saveToken(token);

      return AuthSession(token: token, user: user);
    } on DioException catch (error) {
      await storageService.clearAll();
      throw ApiException.fromDio(error);
    } on FormatException catch (error) {
      await storageService.clearAll();
      throw ApiException(error.message);
    } on ApiException {
      await storageService.clearAll();
      rethrow;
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
    try {
      final response = await apiClient.dio.post<Map<String, dynamic>>(
        '/mobile/customers/register',
        data: {
          'first_name': firstName,
          'last_name': lastName,
          'email': email,
          'phone': phone,
          'address': address,
          'password': password,
          'password_confirmation': passwordConfirmation,
        },
      );

      return response.data?['message']?.toString() ?? 'Registration submitted.';
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Future<User?> getCurrentUser() async {
    final token = await storageService.getToken();

    if (token == null || token.isEmpty) {
      return null;
    }

    try {
      final response = await apiClient.dio.get<Map<String, dynamic>>(
        '/mobile/auth/me',
      );
      final userPayload = response.data?['user'];

      if (userPayload is! Map<String, dynamic>) {
        await storageService.clearAll();
        return null;
      }

      final user = User.fromJson(userPayload);
      _validateMobileUser(user);

      return user;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        await storageService.clearAll();
        return null;
      }

      throw ApiException.fromDio(error);
    } on FormatException {
      await storageService.clearAll();
      return null;
    } on ApiException {
      await storageService.clearAll();
      return null;
    }
  }

  Future<void> logout() async {
    try {
      final token = await storageService.getToken();

      if (token != null && token.isNotEmpty) {
        await apiClient.dio.post<void>('/mobile/auth/logout');
      }
    } on DioException {
      // Local sign-out should still complete if Laravel is offline.
    } finally {
      await storageService.clearAll();
    }
  }

  void _validateMobileUser(User user) {
    if (!user.isMobileRole) {
      throw const ApiException(
        'This account is for the FeedTrack web dashboard and cannot access the mobile application.',
      );
    }

    if (!user.isApproved) {
      switch (user.status) {
        case 'pending':
          throw const ApiException(
            'Your customer account is still pending approval.',
          );
        case 'rejected':
          throw const ApiException(
            'Your customer account was rejected. Please contact the Feed Mill office.',
          );
        case 'inactive':
          throw const ApiException(
            'This account is inactive. Please contact the Feed Mill office.',
          );
        default:
          throw const ApiException(
            'This account is inactive. Please contact the Feed Mill office.',
          );
      }
    }
  }
}

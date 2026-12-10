import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../models/auth_session.dart';
import '../models/user.dart';
import '../offline/offline_reads.dart';
import 'storage_service.dart';

class AuthService {
  static const _registrationSubmitted =
      'Registration submitted successfully. Your account is pending Super Administrator approval.';

  final ApiClient apiClient;
  final StorageService storageService;
  final bool offlineProfiles;

  AuthService({
    ApiClient? apiClient,
    StorageService? storageService,
    bool offlineProfiles = false,
  }) : this._(storageService ?? StorageService(), apiClient, offlineProfiles);

  AuthService._(
    StorageService storageService,
    ApiClient? apiClient,
    this.offlineProfiles,
  ) : storageService = storageService,
      apiClient = apiClient ?? ApiClient(storageService: storageService);

  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    try {
      final response = await apiClient.dio.post<Map<String, dynamic>>(
        '/mobile/auth/login',
        data: {'email': email, 'password': password},
        options: Options(extra: {'anonymous': true}),
      );

      final data = response.data ?? <String, dynamic>{};
      final token = data['token'];
      final userPayload = data['user'];

      if (token is! String ||
          token.trim().isEmpty ||
          userPayload is! Map<String, dynamic>) {
        throw const ApiException(
          'Invalid or incomplete response from FeedTrack API.',
        );
      }

      final user = User.fromJson(userPayload);
      _validateMobileUser(user);
      if (offlineProfiles) await storageService.clearProfile();
      await storageService.saveToken(token);
      if (offlineProfiles) await _rememberProfile(user);

      return AuthSession(token: token, user: user);
    } on DioException catch (error) {
      await storageService.clearAll();
      throw ApiException.fromDio(error);
    } on FormatException {
      await storageService.clearAll();
      throw ApiException.invalidResponse;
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
        options: Options(extra: {'anonymous': true}),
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

      if (response.statusCode != 201) throw ApiException.invalidResponse;
      return _registrationSubmitted;
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Future<User> updateCustomerProfile(Map<String, String> fields) async {
    try {
      final response = await apiClient.dio.patch<Map<String, dynamic>>(
        '/mobile/auth/me',
        data: fields,
      );
      final data = response.data?['user'];
      if (data is! Map<String, dynamic>) throw ApiException.invalidResponse;
      final user = User.fromJson(data);
      _validateMobileUser(user);
      return user;
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    } on FormatException {
      throw ApiException.invalidResponse;
    }
  }

  Future<User?> getCurrentUser({bool allowOffline = true}) async {
    final token = await storageService.getToken();

    if (token == null || token.isEmpty) {
      return null;
    }

    try {
      final response = await apiClient.dio.get<Object?>(
        '/mobile/auth/me',
        options: offlineProfiles
            ? Options(receiveTimeout: const Duration(seconds: 5))
            : null,
      );
      final data = response.data;
      final userPayload = data is Map<String, dynamic> ? data['user'] : null;

      if (userPayload is! Map<String, dynamic>) {
        throw ApiException.invalidResponse;
      }

      final user = User.fromJson(userPayload);
      _validateMobileUser(user);
      if (await storageService.getToken() != token) return null;
      if (offlineProfiles) await _rememberProfile(user);

      return user;
    } on DioException catch (error) {
      if (offlineProfiles &&
          allowOffline &&
          OfflineReads.transportError(error) &&
          await storageService.getToken() == token) {
        try {
          final saved = await storageService.readProfile();
          // A customer may have lost approval while this device was offline.
          if (saved != null &&
              saved.isApproved &&
              (saved.role == User.roleProductionStaff ||
                  saved.role == User.roleCashier)) {
            return saved;
          }
        } catch (_) {
          // A corrupt or inaccessible profile cannot restore a session.
        }
      }
      if (error.response?.statusCode == 401) {
        await _clearIfCurrent(token);
        throw const ApiException(
          'Your session has expired. Please sign in again.',
          statusCode: 401,
        );
      }
      if (error.response?.statusCode == 403) {
        await _clearIfCurrent(token);
      }

      throw ApiException.fromDio(error);
    } on FormatException {
      throw ApiException.invalidResponse;
    } on ApiException {
      await _clearIfCurrent(token);
      rethrow;
    }
  }

  Future<void> _clearIfCurrent(String token) async {
    if (await storageService.getToken() == token) {
      await storageService.clearAll();
    }
  }

  Future<void> logout() async {
    try {
      final token = await storageService.getToken();

      if (token != null &&
          token.isNotEmpty &&
          ApiClient.offlineReads?.offline != true) {
        await apiClient.dio.post<void>('/mobile/auth/logout');
      }
    } on DioException {
      // Local sign-out should still complete if Laravel is offline.
    } finally {
      await storageService.clearAll();
    }
  }

  Future<void> _rememberProfile(User user) async {
    try {
      await storageService.saveProfile(user);
    } catch (_) {
      // Sign-in remains available if offline profile storage is unavailable.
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

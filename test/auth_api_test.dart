import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:feedtrack_fluttermobile/api/api_client.dart';
import 'package:feedtrack_fluttermobile/api/api_exception.dart';
import 'package:feedtrack_fluttermobile/models/user.dart';
import 'package:feedtrack_fluttermobile/services/api_health_service.dart';
import 'package:feedtrack_fluttermobile/services/auth_service.dart';
import 'package:feedtrack_fluttermobile/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeStorageService extends StorageService {
  String? token;
  int saveCalls = 0;
  int clearCalls = 0;

  @override
  Future<void> saveToken(String token) async {
    this.token = token;
    saveCalls++;
  }

  @override
  Future<String?> getToken() async => token;

  @override
  Future<void> clearAll() async {
    token = null;
    clearCalls++;
  }

  @override
  Future<void> deleteToken() async {
    token = null;
  }
}

class FakeDioAdapter implements HttpClientAdapter {
  FakeDioAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  RequestOptions? lastOptions;
  int requestCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastOptions = options;
    requestCount++;
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Map<String, dynamic> data, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(data),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

User _user({String role = User.roleCustomer, String status = 'approved'}) {
  return User(
    id: 1,
    firstName: 'Test',
    lastName: 'User',
    email: 'test@example.com',
    role: role,
    status: status,
  );
}

void main() {
  test(
    'login posts to Laravel endpoint, trims email externally, and stores token',
    () async {
      final storage = FakeStorageService();
      late final FakeDioAdapter adapter;
      final apiClient = ApiClient(storageService: storage);
      adapter = FakeDioAdapter((options) async {
        expect(options.method, 'POST');
        expect(options.path, '/mobile/auth/login');
        expect(options.data, {
          'email': 'test@example.com',
          'password': ' secret ',
        });
        return _jsonResponse({'token': 'abc123', 'user': _user().toJson()});
      });
      apiClient.dio.httpClientAdapter = adapter;
      final service = AuthService(
        apiClient: apiClient,
        storageService: storage,
      );

      final session = await service.login(
        email: 'test@example.com',
        password: ' secret ',
      );

      expect(session.token, 'abc123');
      expect(session.user.email, 'test@example.com');
      expect(storage.token, 'abc123');
      expect(storage.saveCalls, 1);
      expect(adapter.requestCount, 1);
    },
  );

  test(
    'failed login does not store token and exposes Laravel 422 message',
    () async {
      final storage = FakeStorageService();
      final apiClient = ApiClient(storageService: storage);
      apiClient.dio.httpClientAdapter = FakeDioAdapter((options) async {
        return _jsonResponse({
          'message': 'Invalid mobile credentials.',
        }, statusCode: 422);
      });
      final service = AuthService(
        apiClient: apiClient,
        storageService: storage,
      );

      await expectLater(
        service.login(email: 'bad@example.com', password: 'wrong'),
        throwsA(
          isA<ApiException>().having(
            (error) => error.message,
            'message',
            'Invalid mobile credentials.',
          ),
        ),
      );
      expect(storage.token, isNull);
      expect(storage.saveCalls, 0);
    },
  );

  test('rejects web-only roles with mobile-specific message', () async {
    final storage = FakeStorageService();
    final apiClient = ApiClient(storageService: storage);
    apiClient.dio.httpClientAdapter = FakeDioAdapter((options) async {
      return _jsonResponse({
        'token': 'abc123',
        'user': _user(role: 'admin').toJson(),
      });
    });
    final service = AuthService(apiClient: apiClient, storageService: storage);

    await expectLater(
      service.login(email: 'admin@example.com', password: 'password'),
      throwsA(
        isA<ApiException>().having(
          (error) => error.message,
          'message',
          'This account is for the FeedTrack web dashboard and cannot access the mobile application.',
        ),
      ),
    );
    expect(storage.token, isNull);
  });

  test(
    'rejects pending or inactive users with status-specific message',
    () async {
      final storage = FakeStorageService();
      final apiClient = ApiClient(storageService: storage);
      apiClient.dio.httpClientAdapter = FakeDioAdapter((options) async {
        return _jsonResponse({
          'token': 'abc123',
          'user': _user(status: 'pending').toJson(),
        });
      });
      final service = AuthService(
        apiClient: apiClient,
        storageService: storage,
      );

      await expectLater(
        service.login(email: 'pending@example.com', password: 'password'),
        throwsA(
          isA<ApiException>().having(
            (error) => error.message,
            'message',
            'Your customer account is still pending approval.',
          ),
        ),
      );
    },
  );

  test(
    'malformed success response is rejected and token is not stored',
    () async {
      final storage = FakeStorageService();
      final apiClient = ApiClient(storageService: storage);
      apiClient.dio.httpClientAdapter = FakeDioAdapter((options) async {
        return _jsonResponse({'token': '', 'user': {}});
      });
      final service = AuthService(
        apiClient: apiClient,
        storageService: storage,
      );

      await expectLater(
        service.login(email: 'test@example.com', password: 'password'),
        throwsA(isA<ApiException>()),
      );
      expect(storage.token, isNull);
    },
  );

  test(
    'ApiException extracts validation errors and maps connection failures',
    () {
      final requestOptions = RequestOptions(path: '/mobile/auth/login');
      final validation = ApiException.fromDio(
        DioException(
          requestOptions: requestOptions,
          response: Response(
            requestOptions: requestOptions,
            statusCode: 422,
            data: {
              'message': 'The email field is required.',
              'errors': {
                'email': ['The email field is required.'],
              },
            },
          ),
          type: DioExceptionType.badResponse,
        ),
      );
      final connection = ApiException.fromDio(
        DioException(
          requestOptions: requestOptions,
          type: DioExceptionType.connectionError,
        ),
      );

      expect(validation.message, 'The email field is required.');
      expect(connection.message, contains('Cannot reach the FeedTrack API'));
    },
  );

  test(
    'health check verifies the unauthenticated Laravel API test response',
    () async {
      final storage = FakeStorageService();
      final apiClient = ApiClient(storageService: storage);
      late final FakeDioAdapter adapter;
      adapter = FakeDioAdapter((options) async {
        expect(options.method, 'GET');
        expect(options.path, '/test');
        return _jsonResponse({'message': 'FeedTrack API connected'});
      });
      apiClient.dio.httpClientAdapter = adapter;
      final service = ApiHealthService(apiClient: apiClient);

      final result = await service.check();

      expect(result.isConnected, isTrue);
      expect(result.message, 'Connected to FeedTrack API.');
      expect(adapter.requestCount, 1);
    },
  );

  test('health check reports invalid API responses separately', () async {
    final storage = FakeStorageService();
    final apiClient = ApiClient(storageService: storage);
    apiClient.dio.httpClientAdapter = FakeDioAdapter((options) async {
      return _jsonResponse({'message': 'wrong service'});
    });
    final service = ApiHealthService(apiClient: apiClient);

    final result = await service.check();

    expect(result.isConnected, isFalse);
    expect(
      result.message,
      'The server responded, but the API response was invalid.',
    );
  });
}

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:feedtrack_fluttermobile/api/api_client.dart';
import 'package:feedtrack_fluttermobile/api/api_exception.dart';
import 'package:feedtrack_fluttermobile/models/user.dart';
import 'package:feedtrack_fluttermobile/models/load_status.dart';
import 'package:feedtrack_fluttermobile/offline/offline_reads.dart';
import 'package:feedtrack_fluttermobile/offline/offline_store.dart';
import 'package:feedtrack_fluttermobile/providers/feed_provider.dart';
import 'package:feedtrack_fluttermobile/providers/order_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:feedtrack_fluttermobile/services/api_health_service.dart';
import 'package:feedtrack_fluttermobile/services/auth_service.dart';
import 'package:feedtrack_fluttermobile/services/feed_service.dart';
import 'package:feedtrack_fluttermobile/services/order_service.dart';
import 'package:feedtrack_fluttermobile/services/sale_service.dart';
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

class DelayedSnapshotStorage extends BrowserOfflineStorage {
  final started = Completer<void>();
  final pending = Completer<Json?>();

  @override
  Future<Json?> read(OfflineTable table, String scope, String key) {
    if (table != OfflineTable.snapshots) return super.read(table, scope, key);
    if (!started.isCompleted) started.complete();
    return pending.future;
  }
}

class CachedProfileStorage extends FakeStorageService {
  CachedProfileStorage({this.role = User.roleCustomer});

  final String role;

  @override
  Future<User?> readProfile() async => _user(role: role);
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

class _StalledStorage extends FakeStorageService {
  @override
  Future<String?> getToken() => Completer<String?>().future;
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
  TestWidgetsFlutterBinding.ensureInitialized();

  test('catalog distinguishes malformed payloads from an empty catalog', () async {
    final client = ApiClient(storageService: FakeStorageService());
    final provider = FeedProvider(feedService: FeedService(apiClient: client));
    addTearDown(provider.dispose);
    Object? data = const [];
    client.dio.httpClientAdapter = FakeDioAdapter(
      (_) async => _jsonResponse({'success': true, 'data': data}),
    );

    await provider.loadFeeds();
    expect(provider.status, LoadStatus.empty);
    for (final invalid in [
      null,
      {'unexpected': true},
      [null],
      [
        {'id': 'bad'},
      ],
      [
        {'id': 1, 'stock_quantity': 'Infinity'},
      ],
    ]) {
      data = invalid;
      await provider.loadFeeds();
      expect(provider.status, LoadStatus.error, reason: 'payload: $invalid');
      expect(
        provider.error,
        'The FeedTrack server returned an invalid response. Please try again.',
      );
    }
  });

  test('concurrent catalog refreshes share one request', () async {
    final client = ApiClient(storageService: FakeStorageService());
    final pending = Completer<void>();
    final adapter = FakeDioAdapter((_) async {
      await pending.future;
      // Each request receives a fresh response stream.
      return _jsonResponse({'success': true, 'data': []});
    });
    client.dio.httpClientAdapter = adapter;
    final provider = FeedProvider(feedService: FeedService(apiClient: client));
    addTearDown(provider.dispose);

    final first = provider.loadFeeds();
    final second = provider.loadFeeds();
    pending.complete();
    await Future.wait([first, second]);

    expect(adapter.requestCount, 1);
    expect(provider.status, LoadStatus.empty);

    await provider.reloadFeedsAfterAction();
    expect(adapter.requestCount, 2);
    expect(provider.status, LoadStatus.empty);
  });

  test('health check rejects a base URL missing the API prefix', () async {
    final client = ApiClient(storageService: FakeStorageService());
    client.dio.options.baseUrl = 'http://localhost:8000';
    final adapter = FakeDioAdapter(
      (_) async => _jsonResponse({'message': 'FeedTrack API connected'}),
    );
    client.dio.httpClientAdapter = adapter;

    final result = await ApiHealthService(apiClient: client).check();
    expect(result.isConnected, isFalse);
    expect(result.message, contains('API address is invalid'));
    expect(adapter.requestCount, 0);
  });

  test(
    'maps conflict, throttling, and invalid JSON to actionable messages',
    () {
      final options = RequestOptions(path: '/test');
      ApiException failure(int status) => ApiException.fromDio(
        DioException.badResponse(
          statusCode: status,
          requestOptions: options,
          response: Response(requestOptions: options, statusCode: status),
        ),
      );
      expect(failure(409).message, contains('changed'));
      expect(failure(429).message, contains('Too many requests'));
      final malformed = ApiException.fromDio(
        DioException(
          requestOptions: options,
          error: const FormatException('unexpected raw response'),
        ),
      );
      expect(malformed.message, contains('invalid response'));
      expect(malformed.transportFailure, isFalse);
    },
  );

  test(
    'a malformed catalog cannot overwrite the validated offline snapshot',
    () async {
      SharedPreferences.setMockInitialValues({});
      final reads = OfflineReads(OfflineStore(BrowserOfflineStorage()))
        ..select(_user());
      ApiClient.offlineReads = reads;
      addTearDown(() => ApiClient.offlineReads = null);
      final client = ApiClient(
        storageService: FakeStorageService()..token = 'session',
      );
      var bad = false;
      client.dio.httpClientAdapter = FakeDioAdapter(
        (_) async => _jsonResponse({
          'success': true,
          'data': [
            {
              'id': 7,
              'feed_name': 'Saved feed',
              'price': bad ? 'not a decimal' : '78.25',
            },
          ],
        }),
      );
      final feeds = FeedService(apiClient: client);
      expect((await feeds.getFeeds()).single.price, 78.25);
      bad = true;
      await expectLater(feeds.getFeeds(), throwsA(isA<ApiException>()));
      reads.offline = true;
      expect((await feeds.getFeeds()).single.price, 78.25);
      expect(reads.lastCachedRead, isNotNull);
    },
  );

  test('offline order refresh uses the last validated order list', () async {
    SharedPreferences.setMockInitialValues({});
    final reads = OfflineReads(OfflineStore(BrowserOfflineStorage()))
      ..select(_user(role: User.roleProductionStaff));
    ApiClient.offlineReads = reads;
    addTearDown(() => ApiClient.offlineReads = null);
    final client = ApiClient(
      storageService: FakeStorageService()..token = 'session',
    );
    final adapter = FakeDioAdapter(
      (_) async => _jsonResponse({
        'success': true,
        'data': [
          {
            'id': 7,
            'order_number': 'ORD-7',
            'order_status': 'approved',
            'payment_status': 'pending',
            'total_amount': '150.00',
          },
        ],
      }),
    );
    client.dio.httpClientAdapter = adapter;
    final provider = OrderProvider(
      orderService: OrderService(apiClient: client),
    );
    addTearDown(provider.dispose);
    await provider.loadOrders();
    reads.offline = true;
    await provider.loadOrders();
    expect(adapter.requestCount, 1);
    expect(reads.lastCachedRead, isNotNull);
    expect(provider.orders.single.orderNumber, 'ORD-7');
    expect(provider.orders.single.orderStatus, 'approved');
  });

  test('a cached receipt is scoped to its owner and cannot override a server denial', () async {
    SharedPreferences.setMockInitialValues({});
    final reads = OfflineReads(OfflineStore(BrowserOfflineStorage()))
      ..select(_user());
    ApiClient.offlineReads = reads;
    addTearDown(() => ApiClient.offlineReads = null);
    final storage = FakeStorageService()..token = 'cashier-session';
    var denied = false;
    var disconnected = false;
    const receipt = {
      'id': 7,
      'receipt_number': 'SALE-7',
      'total_amount': '10.00',
      'payment_amount': '20.00',
      'change_amount': '10.00',
      'items': <Object>[],
    };
    final adapter = FakeDioAdapter((request) async {
      if (disconnected) {
        throw DioException.connectionError(
          requestOptions: request,
          reason: 'Disconnected',
        );
      }
      if (denied) {
        return _jsonResponse({'message': 'Forbidden'}, statusCode: 403);
      }
      return _jsonResponse({
        'success': true,
        'data': [receipt],
      });
    });
    final client = ApiClient(storageService: storage);
    client.dio.httpClientAdapter = adapter;

    await SaleService(apiClient: client).getSales();
    reads.offline = true;
    final cached = await client.dio.get<Object?>('/sales/7');
    expect(cached.data, {'success': true, 'data': receipt});
    expect(adapter.requestCount, 1);

    reads.select(
      const User(
        id: 2,
        firstName: '',
        lastName: '',
        email: 'other@example.com',
        role: User.roleCashier,
        status: User.statusApproved,
      ),
    );
    disconnected = true;
    await expectLater(
      client.dio.get<Object?>('/sales/7'),
      throwsA(isA<DioException>()),
    );
    expect(adapter.requestCount, 2);

    disconnected = false;
    reads.select(_user());
    reads.offline = false;
    denied = true;
    await expectLater(
      client.dio.get<Object?>('/sales/7'),
      throwsA(
        isA<DioException>().having(
          (e) => e.response?.statusCode,
          'status',
          403,
        ),
      ),
    );
  });

  test('a cache miss does not block a read when the connection returns during lookup', () async {
    SharedPreferences.setMockInitialValues({});
    final backend = DelayedSnapshotStorage();
    final reads = OfflineReads(OfflineStore(backend))..select(_user());
    reads.offline = true;
    ApiClient.offlineReads = reads;
    addTearDown(() => ApiClient.offlineReads = null);
    final client = ApiClient(
      storageService: FakeStorageService()..token = 'test-session',
    );
    final adapter = FakeDioAdapter(
      (_) async => _jsonResponse({'success': true, 'data': []}),
    );
    client.dio.httpClientAdapter = adapter;
    final response = client.dio.get<Object?>('/feeds');
    await backend.started.future;
    reads.offline = false;
    backend.pending.complete(null);
    expect((await response).statusCode, 200);
    expect(adapter.requestCount, 1);
  });

  test(
    'a saved approved staff profile restores only on transport failure',
    () async {
      final storage = CachedProfileStorage(role: User.roleProductionStaff)
        ..token = 'saved-session';
      final client = ApiClient(storageService: storage);
      var unavailable = true;
      client.dio.httpClientAdapter = FakeDioAdapter((options) async {
        if (unavailable) {
          throw DioException.connectionError(
            requestOptions: options,
            reason: 'Disconnected',
          );
        }
        return _jsonResponse({'message': 'Account inactive'}, statusCode: 403);
      });
      final auth = AuthService(
        apiClient: client,
        storageService: storage,
        offlineProfiles: true,
      );
      expect((await auth.getCurrentUser())?.id, _user().id);
      await expectLater(
        auth.getCurrentUser(allowOffline: false),
        throwsA(isA<ApiException>()),
      );
      unavailable = false;
      await expectLater(
        auth.getCurrentUser(),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 403)),
      );
      expect(storage.token, isNull);
    },
  );

  test(
    'customer restoration requires Laravel and keeps the token on timeout',
    () async {
      final storage = CachedProfileStorage()..token = 'saved-session';
      final client = ApiClient(storageService: storage);
      client.dio.httpClientAdapter = FakeDioAdapter((options) async {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.receiveTimeout,
        );
      });
      final auth = AuthService(
        apiClient: client,
        storageService: storage,
        offlineProfiles: true,
      );

      await expectLater(
        auth.getCurrentUser(),
        throwsA(
          isA<ApiException>().having(
            (e) => e.transportFailure,
            'transport failure',
            isTrue,
          ),
        ),
      );
      expect(storage.token, 'saved-session');
    },
  );

  test(
    'account denial clears the active token while a role denial preserves it',
    () async {
      final storage = FakeStorageService()..token = 'active-token';
      final client = ApiClient(storageService: storage);
      var accountDenied = false;
      client.dio.httpClientAdapter = FakeDioAdapter(
        (_) async => _jsonResponse({
          'message': 'Access denied.',
          if (accountDenied) 'code': 'account_ineligible',
        }, statusCode: 403),
      );

      await expectLater(
        client.dio.get<Object?>('/orders'),
        throwsA(isA<DioException>()),
      );
      expect(storage.token, 'active-token');
      accountDenied = true;
      await expectLater(
        client.dio.get<Object?>('/orders'),
        throwsA(isA<DioException>()),
      );
      expect(storage.token, isNull);
    },
  );

  test(
    'an expired saved token produces sign-in feedback and clears storage',
    () async {
      final storage = FakeStorageService()..token = 'expired-token';
      final client = ApiClient(storageService: storage);
      client.dio.httpClientAdapter = FakeDioAdapter(
        (_) async =>
            _jsonResponse({'message': 'Unauthenticated.'}, statusCode: 401),
      );
      final auth = AuthService(apiClient: client, storageService: storage);

      await expectLater(
        auth.getCurrentUser(),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            contains('session has expired'),
          ),
        ),
      );
      expect(storage.token, isNull);
    },
  );
  test('API requests report a stalled browser session read', () async {
    final adapter = FakeDioAdapter((_) async => _jsonResponse({}));
    final client = ApiClient(
      storageService: _StalledStorage(),
      sessionStorageTimeout: const Duration(milliseconds: 10),
    );
    client.dio.httpClientAdapter = adapter;
    final error = await client.dio
        .get<Object?>('/orders')
        .then<DioException>(
          (_) => throw StateError('Expected the session read to time out'),
          onError: (Object error) => error as DioException,
        );
    expect(ApiException.fromDio(error).message, contains('saved session'));
    expect(adapter.requestCount, 0);
  });

  test(
    'login posts to Laravel endpoint, trims email externally, and stores token',
    () async {
      final storage = FakeStorageService();
      late final FakeDioAdapter adapter;
      final apiClient = ApiClient(storageService: storage);
      adapter = FakeDioAdapter((options) async {
        expect(options.method, 'POST');
        expect(options.path, '/mobile/auth/login');
        expect(options.uri.path, '/api/mobile/auth/login');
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

  test('session restoration clears a forbidden token and preserves the account message', () async {
    final storage = FakeStorageService()..token = 'previous-token';
    final apiClient = ApiClient(storageService: storage);
    const message =
        'This account is inactive. Please contact the Feed Mill office.';
    apiClient.dio.httpClientAdapter = FakeDioAdapter((options) async {
      expect(options.uri.path, '/api/mobile/auth/me');
      expect(options.headers['Authorization'], 'Bearer previous-token');
      return _jsonResponse({'message': message}, statusCode: 403);
    });
    final service = AuthService(apiClient: apiClient, storageService: storage);

    await expectLater(
      service.getCurrentUser(),
      throwsA(
        isA<ApiException>().having(
          (error) => error.message,
          'message',
          message,
        ),
      ),
    );
    expect(storage.token, isNull);
  });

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
        expect(options.uri.path, '/api/test');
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

  test('only a failed connection marks the API unreachable', () async {
    final apiClient = ApiClient(storageService: FakeStorageService());
    var failure = DioExceptionType.receiveTimeout;
    apiClient.dio.httpClientAdapter = FakeDioAdapter((options) async {
      throw DioException(requestOptions: options, type: failure);
    });
    final service = ApiHealthService(apiClient: apiClient);

    final timeout = await service.check();
    expect(timeout.isUnreachable, isFalse);
    expect(timeout.message, contains('availability check in time'));

    failure = DioExceptionType.connectionError;
    final unavailable = await service.check();
    expect(unavailable.isUnreachable, isTrue);
  });

  test(
    'health distinguishes a known offline device from a server timeout',
    () async {
      final reads = OfflineReads(OfflineStore(BrowserOfflineStorage()));
      ApiClient.offlineReads = reads;
      addTearDown(() => ApiClient.offlineReads = null);
      final client = ApiClient(storageService: FakeStorageService());
      client.dio.httpClientAdapter = FakeDioAdapter((options) async {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionTimeout,
        );
      });
      final service = ApiHealthService(apiClient: client);

      reads.networkAvailable = true;
      final timeout = await service.check();
      expect(timeout.isUnreachable, isFalse);
      expect(timeout.message, contains('in time'));

      reads.networkAvailable = false;
      final offline = await service.check();
      expect(offline.isUnreachable, isTrue);
      expect(offline.message, contains('No network connection'));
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

  test(
    'health check reports HTML instead of JSON as an invalid response',
    () async {
      final apiClient = ApiClient(storageService: FakeStorageService());
      apiClient.dio.httpClientAdapter = FakeDioAdapter((options) async {
        return ResponseBody.fromString(
          '<html>Wrong server</html>',
          200,
          headers: {
            Headers.contentTypeHeader: ['text/html'],
          },
        );
      });

      final result = await ApiHealthService(apiClient: apiClient).check();

      expect(result.isConnected, isFalse);
      expect(
        result.message,
        'The server responded, but the API response was invalid.',
      );
    },
  );
}

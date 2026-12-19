import 'package:dio/dio.dart';

import '../config/app_config.dart';
import '../offline/offline_reads.dart';
import '../services/storage_service.dart';
import 'api_exception.dart';

class ApiClient {
  late final Dio dio;
  static OfflineReads? offlineReads;
  static void Function(String? message)? sessionExpired;

  Future<T> getValidated<T>(
    String endpoint,
    T Function(Object?) parse, {
    Map<String, dynamic>? queryParameters,
  }) async {
    final response = await dio.get<Object?>(
      endpoint,
      queryParameters: queryParameters,
    );
    final result = parse(response.data);
    final options = response.requestOptions;
    final reads = offlineReads;
    final owner = options.extra['cacheScope'] as String?;
    final key = options.extra['cacheKey'] as String?;
    var persisted = false;
    if (reads != null &&
        owner != null &&
        key != null &&
        response.extra['fromOfflineCache'] != true &&
        reads.generation == options.extra['accountGeneration'] &&
        reads.scope == owner) {
      persisted = await reads.remember(owner, key, response.data);
      if (reads.generation != options.extra['accountGeneration']) {
        throw _sessionChanged(options);
      }
    }
    if (OfflineReads.requireVerifiedWrite && !persisted) {
      throw const ApiException(
        'Production data could not be verified in local storage.',
        code: 'cache_write_failed',
      );
    }
    return result;
  }

  DioException _sessionChanged(RequestOptions options) => DioException(
    requestOptions: options,
    error: const ApiException(
      'The active FeedTrack account changed.',
      statusCode: 401,
    ),
  );

  ApiClient({
    StorageService? storageService,
    void Function(String? message)? onUnauthorized,
    Duration sessionStorageTimeout = const Duration(seconds: 5),
    Duration requestTimeout = const Duration(seconds: 15),
  }) {
    final tokenStorage = storageService ?? StorageService();
    final url = AppConfig.requestBaseUrl;

    dio = Dio(
      BaseOptions(
        baseUrl: AppConfig.isValidApiBaseUrl(url) ? url : '',

        connectTimeout: requestTimeout,
        receiveTimeout: requestTimeout,
        sendTimeout: requestTimeout,

        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
      ),
    );

    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (!AppConfig.isValidApiBaseUrl(options.baseUrl)) {
            handler.reject(
              DioException(
                requestOptions: options,
                error: const ApiException(
                  'The FeedTrack API address is invalid. Configure a server URL ending in /api.',
                ),
              ),
            );
            return;
          }

          if (options.extra['anonymous'] == true) {
            options.headers.remove('Authorization');
            if (options.method == 'GET' || options.method == 'HEAD') {
              options.headers.remove(Headers.contentTypeHeader);
            }
            handler.next(options);
            return;
          }
          final reads = offlineReads;
          final generation = reads?.generation;
          options.extra['accountGeneration'] = generation;
          options.extra['liveOnly'] = OfflineReads.liveOnly;
          final scope = reads?.scope;
          final key = reads?.cacheKey(options);
          final String? token;
          try {
            token = await tokenStorage.getToken().timeout(
              sessionStorageTimeout,
            );
          } catch (_) {
            handler.reject(
              DioException(
                requestOptions: options,
                error: const ApiException(
                  'Unable to read your saved session. Refresh and sign in again.',
                ),
              ),
            );
            return;
          }

          final pinned = OfflineReads.pinnedToken;
          if (reads?.generation != generation ||
              (pinned != null && pinned != token)) {
            handler.reject(_sessionChanged(options));
            return;
          }
          options.extra['sessionToken'] = token;
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          if (reads != null &&
              scope != null &&
              key != null &&
              token?.isNotEmpty == true) {
            options.extra['cacheScope'] = scope;
            options.extra['cacheKey'] = key;
            if (reads.offline && !OfflineReads.liveOnly) {
              final cached = await reads.cached(options, key, scope);
              if (reads.generation != generation) {
                handler.reject(_sessionChanged(options));
                return;
              }
              if (cached != null && reads.offline) {
                handler.resolve(cached);
                return;
              }
              if (reads.offline) {
                // A fresh read can succeed before the next connectivity event.
                const deadline = Duration(seconds: 5);
                options.connectTimeout = deadline;
                options.sendTimeout = deadline;
                options.receiveTimeout = deadline;
                options.extra['offlineCacheMiss'] = true;
              }
            }
          }

          handler.next(options);
        },
        onResponse: (response, handler) {
          final reads = offlineReads;
          final extra = response.requestOptions.extra;
          if (extra['anonymous'] == true) {
            handler.next(response);
            return;
          }
          if (reads != null && reads.generation != extra['accountGeneration']) {
            handler.reject(_sessionChanged(response.requestOptions));
            return;
          }
          handler.next(response);
        },
        onError: (error, handler) async {
          final reads = offlineReads;
          final extra = error.requestOptions.extra;
          if (error.response == null &&
              OfflineReads.transportError(error) &&
              reads?.networkAvailable == false) {
            extra['deviceOffline'] = true;
          }
          if (extra['anonymous'] == true) {
            handler.next(error);
            return;
          }
          if (reads != null && reads.generation != extra['accountGeneration']) {
            handler.next(_sessionChanged(error.requestOptions));
            return;
          }
          final status = error.response?.statusCode;
          final rejectedAccount =
              status == 403 &&
              ApiException.fromDio(error).code == 'account_ineligible';
          if (status == 401 || rejectedAccount) {
            try {
              final current = await tokenStorage.getToken().timeout(
                sessionStorageTimeout,
              );
              if (current != null && current == extra['sessionToken']) {
                final message = rejectedAccount
                    ? ApiException.fromDio(error).message
                    : null;
                try {
                  await tokenStorage.clearAll().timeout(sessionStorageTimeout);
                } finally {
                  onUnauthorized?.call(message);
                  sessionExpired?.call(message);
                }
              }
            } catch (_) {
              // The service still receives the authorization failure.
            }
          } else if (reads != null &&
              OfflineReads.transportError(error) &&
              extra['liveOnly'] != true) {
            if (error.response == null) reads.onTransportFailure?.call();
            final owner = extra['cacheScope'] as String?;
            final key = extra['cacheKey'] as String?;
            if (owner != null && key != null) {
              final cached = await reads.cached(
                error.requestOptions,
                key,
                owner,
              );
              if (cached != null &&
                  reads.generation == extra['accountGeneration']) {
                handler.resolve(cached);
                return;
              }
              if (extra['offlineCacheMiss'] == true) {
                handler.next(
                  DioException(
                    requestOptions: error.requestOptions,
                    response: error.response,
                    error: const ApiException(
                      'Offline. No saved copy is available on this device.',
                      transportFailure: true,
                    ),
                  ),
                );
                return;
              }
            }
          }
          handler.next(error);
        },
      ),
    );
  }
}

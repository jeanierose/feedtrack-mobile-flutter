import 'dart:async';

import 'package:dio/dio.dart';

import '../config/app_config.dart';
import '../models/user.dart';
import 'offline_store.dart';

class OfflineReads {
  OfflineReads(this.store);

  final OfflineStore store;
  String? scope;
  int generation = 0;
  bool offline = false;
  bool? networkAvailable;
  DateTime? lastCachedRead;
  DateTime? lastValidatedSnapshot;
  bool cacheWriteFailed = false;
  void Function()? onTransportFailure;
  void Function()? onCacheRead;

  static const _liveKey = #feedtrackLive;
  static const _sessionKey = #feedtrackPinnedToken;

  static bool get liveOnly => Zone.current[_liveKey] == true;
  static String? get pinnedToken => Zone.current[_sessionKey] as String?;

  static Future<T> live<T>(Future<T> Function() action, {String? token}) =>
      runZoned(action, zoneValues: {_liveKey: true, _sessionKey: ?token});

  static String scopeFor(User user) =>
      '${AppConfig.apiBaseUrl}/${user.role}/${user.id}';

  void select(User? user) {
    final selected = user == null ? null : scopeFor(user);
    if (scope == selected) return;
    scope = selected;
    lastCachedRead = null;
    lastValidatedSnapshot = null;
    cacheWriteFailed = false;
    generation++;
  }

  String? cacheKey(RequestOptions request) {
    if (request.method != 'GET' || scope == null) return null;
    final endpoint = request.path;
    if (!RegExp(
      r'^/(feeds|feed-products|customer/catalog|inventory|alerts/critical-inventory|orders(/\d+)?|production-batches|sales(/\d+)?|service-requests|feed-formulas/\d+(/options)?|dashboard/(cashier-summary|production-summary))$',
    ).hasMatch(endpoint)) {
      return null;
    }
    return request.uri.toString();
  }

  Future<Response<dynamic>?> cached(
    RequestOptions request,
    String key,
    String owner,
  ) async {
    try {
      final cached =
          await store.snapshot(owner, key) ??
          await _cachedReceipt(owner, request);
      if (cached == null || scope != owner) return null;
      lastCachedRead = cached.cachedAt;
      onCacheRead?.call();
      return Response<dynamic>(
        requestOptions: request,
        data: cached.data,
        statusCode: 200,
        extra: {'fromOfflineCache': true},
      );
    } catch (_) {
      return null;
    }
  }

  Future<CachedResponse?> _cachedReceipt(
    String owner,
    RequestOptions request,
  ) async {
    final saleId = RegExp(r'^/sales/(\d+)$').firstMatch(request.path)?.group(1);
    if (saleId == null) return null;
    final list = await store.snapshot(
      owner,
      request.uri
          .replace(
            path: request.uri.path.substring(
              0,
              request.uri.path.lastIndexOf('/'),
            ),
          )
          .toString(),
    );
    final body = list?.data;
    if (body is! Map || body['data'] is! List) return null;
    for (final receipt in (body['data'] as List).whereType<Map>()) {
      if (receipt['id'].toString() == saleId) {
        return (
          data: {'success': true, 'data': receipt},
          cachedAt: list!.cachedAt,
        );
      }
    }
    return null;
  }

  Future<void> remember(String owner, String key, Object? data) async {
    final savingGeneration = generation;
    try {
      await store.cache(owner, key, data);
      if (generation == savingGeneration && scope == owner) {
        lastValidatedSnapshot = DateTime.now();
        cacheWriteFailed = false;
      }
    } catch (_) {
      // A cache write must not hide a successful server response.
      if (generation == savingGeneration && scope == owner) {
        cacheWriteFailed = true;
      }
    }
    if (generation == savingGeneration && scope == owner) onCacheRead?.call();
  }

  static bool transportError(DioException error) {
    final status = error.response?.statusCode;
    if (status != null) return status >= 500 || status == 408;
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.connectionError => true,
      _ => false,
    };
  }
}

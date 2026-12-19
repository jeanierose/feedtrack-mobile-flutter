import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../api/api_response.dart';
import '../config/app_config.dart';
import '../models/feed_formula.dart';
import '../models/feed_product.dart';
import '../models/user.dart';
import 'offline_store.dart';

class OfflineReads {
  OfflineReads(this.store);

  final OfflineStore store;
  String? scope;
  int generation = 0;
  bool offline = false;
  bool backendReachable = false;
  bool? networkAvailable;
  DateTime? lastCachedRead;
  DateTime? lastValidatedSnapshot;
  bool cacheWriteFailed = false;
  void Function()? onTransportFailure;
  void Function()? onCacheRead;
  void Function(String scope, bool saved)? onProductionCacheChange;
  Future<bool> Function(int feedId, int formulaId, String revision)?
  verifyOfflineProduction;
  Future<bool> Function(int feedId, int formulaId, String revision)?
  verifySelectedProduction;

  Future<bool> verifySavedFormulation(
    int feedId,
    int formulaId,
    String revision,
  ) async {
    final owner = scope;
    final current = generation;
    if (owner == null) return false;
    final catalog = RequestOptions(
      baseUrl: AppConfig.requestBaseUrl,
      path: '/feeds',
    );
    final details = RequestOptions(
      baseUrl: AppConfig.requestBaseUrl,
      path: '/feed-formulas/$feedId',
      queryParameters: {'formula_id': formulaId},
    );
    final feeds = await cached(
      catalog,
      catalog.uri.toString(),
      owner,
      announce: false,
    );
    final formula = await cached(
      details,
      details.uri.toString(),
      owner,
      announce: false,
    );
    if (scope != owner ||
        generation != current ||
        feeds == null ||
        formula == null) {
      return false;
    }
    try {
      return ApiResponse.decodeList(
            feeds.data,
            FeedProduct.fromJson,
          ).any((product) => product.id == feedId) &&
          FeedFormula.fromJson(ApiResponse.readDataObject(formula.data))
                  .version ==
              revision;
    } catch (_) {
      return false;
    }
  }

  final _formulationAuthority = <String, Object?>{};

  static const _liveKey = #feedtrackLive;
  static const _sessionKey = #feedtrackPinnedToken;
  static const _verifiedWritesKey = #feedtrackVerifyProductionCache;
  static final _formulaPath = RegExp(r'^/feed-formulas/(\d+)(/options)?$');
  static final _formulaOptionsPath = RegExp(r'/feed-formulas/\d+/options$');

  static bool get liveOnly => Zone.current[_liveKey] == true;
  static String? get pinnedToken => Zone.current[_sessionKey] as String?;
  static bool get requireVerifiedWrite =>
      Zone.current[_verifiedWritesKey] == true;

  static Future<T> live<T>(Future<T> Function() action, {String? token}) =>
      runZoned(action, zoneValues: {_liveKey: true, _sessionKey: ?token});

  static Future<T> verifyWrites<T>(Future<T> Function() action) =>
      runZoned(action, zoneValues: {_verifiedWritesKey: true});

  static String scopeFor(User user) =>
      '${AppConfig.apiBaseUrl}/${user.role}/${user.id}';

  void select(User? user) {
    final selected = user == null ? null : scopeFor(user);
    if (scope == selected) return;
    scope = selected;
    lastCachedRead = null;
    lastValidatedSnapshot = null;
    cacheWriteFailed = false;
    _formulationAuthority.clear();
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
    String owner, {
    bool announce = true,
  }) async {
    final readingGeneration = generation;
    try {
      final cached =
          await store.snapshot(owner, key) ??
          await _cachedReceipt(owner, request);
      if (cached == null || scope != owner || generation != readingGeneration) {
        return null;
      }
      if (!announce &&
          request.path == '/feeds' &&
          jsonEncode(await _authority(owner, request.uri)) !=
              jsonEncode(cached.data)) {
        return null;
      }
      if (!await _validateCachedFormulation(request, owner, cached) ||
          scope != owner ||
          generation != readingGeneration) {
        return null;
      }
      if (announce) {
        lastCachedRead = cached.cachedAt;
        onCacheRead?.call();
      }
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

  Uri _relatedUri(RequestOptions request, String endpoint) {
    final uri = request.uri;
    final prefix = uri.path.substring(0, uri.path.length - request.path.length);
    return Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: '$prefix$endpoint',
    );
  }

  Future<Object?> _authority(String owner, Uri uri) async {
    final key = uri.toString();
    // A newly validated server response remains authoritative during this
    // session even if local storage failed to save it.
    final current = _formulationAuthority[key];
    if (current != null) return current;
    final evidence = await store.readProductionAuthority(owner, key);
    return evidence?['data'] ?? (await store.snapshot(owner, key))?.data;
  }

  Future<bool> _validateCachedFormulation(
    RequestOptions request,
    String owner,
    CachedResponse cached,
  ) async {
    final match = _formulaPath.firstMatch(request.path);
    if (match == null) return true;
    final feedId = int.parse(match[1]!);
    final catalog = await _authority(owner, _relatedUri(request, '/feeds'));
    if (catalog != null &&
        !ApiResponse.decodeList(
          catalog,
          FeedProduct.fromJson,
        ).any((feed) => feed.id == feedId)) {
      return false;
    }
    final optionsUri = _relatedUri(request, '/feed-formulas/$feedId/options');
    final authority = await _authority(owner, optionsUri);
    if (authority == null) return false;
    final savedOptions = match[2] != null
        ? cached
        : await store.snapshot(owner, optionsUri.toString());
    if (savedOptions == null ||
        jsonEncode(savedOptions.data) != jsonEncode(authority)) {
      return false;
    }
    final options = ApiResponse.decodeList(
      authority,
      FeedFormulaOption.fromJson,
    );
    if (options.any((option) => option.id <= 0 || option.baseQuantityKg <= 0) ||
        options.map((option) => option.id).toSet().length != options.length) {
      return false;
    }

    if (match[2] != null) {
      return true;
    }
    final formula = FeedFormula.fromJson(
      ApiResponse.readDataObject(cached.data),
    );
    final requestedId = request.queryParameters['formula_id'];
    if (formula.feedId != feedId ||
        formula.id <= 0 ||
        formula.version == null ||
        (requestedId != null &&
            int.tryParse(requestedId.toString()) != formula.id) ||
        formula.items.isEmpty ||
        formula.items.any(
          (item) => item.rawMaterialId <= 0 || item.referenceKg <= 0,
        ) ||
        formula.items.map((item) => item.rawMaterialId).toSet().length !=
            formula.items.length) {
      return false;
    }
    return options.any(formula.matchesOption);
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

  Future<bool> remember(String owner, String key, Object? data) async {
    final savingGeneration = generation;
    final path = Uri.tryParse(key)?.path ?? '';
    final authoritative =
        path.endsWith('/feeds') || _formulaOptionsPath.hasMatch(path);
    final production =
        authoritative ||
        path.endsWith('/inventory') ||
        RegExp(r'/feed-formulas/\d+$').hasMatch(path);
    if (scope == owner && authoritative) {
      _formulationAuthority[key] = data;
    }
    var saved = false;
    try {
      await store.cache(owner, key, data);
      saved =
          (!requireVerifiedWrite && !authoritative) ||
          jsonEncode((await store.snapshot(owner, key))?.data) ==
              jsonEncode(data);
      if (saved &&
          authoritative &&
          await store.readProductionAuthority(owner, key) != null) {
        await store.clearProductionAuthority(owner, key);
      }
    } catch (_) {
      saved = false;
    }
    if (!saved &&
        authoritative &&
        generation == savingGeneration &&
        scope == owner) {
      onProductionCacheChange?.call(owner, false);
      try {
        await store.saveProductionAuthority(owner, key, data);
      } catch (_) {
        // The active session still holds the validated evidence.
      }
    }
    if (generation == savingGeneration && scope == owner) {
      if (saved) lastValidatedSnapshot = DateTime.now();
      cacheWriteFailed = !saved;
      if (production && (saved || !authoritative)) {
        onProductionCacheChange?.call(owner, saved);
      }
      onCacheRead?.call();
    }
    return saved && generation == savingGeneration && scope == owner;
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

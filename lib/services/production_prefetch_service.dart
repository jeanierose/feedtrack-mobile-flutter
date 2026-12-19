import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../api/api_response.dart';
import '../models/feed_formula.dart';
import '../models/feed_product.dart';
import '../models/inventory_item.dart';
import '../models/production_offline_readiness.dart';
import '../models/user.dart';
import '../offline/offline_reads.dart';
import 'feed_formula_service.dart';
import 'feed_service.dart';
import 'inventory_service.dart';

enum ProductionPrefetchStage {
  catalog,
  inventory,
  options,
  details,
  verifying,
  finished,
}

typedef ProductionPrefetchProgress = ({
  ProductionPrefetchStage stage,
  int totalFeeds,
  int processedFeeds,
  int usableFeeds,
  int verifiedFormulations,
});

class ProductionPrefetchResult {
  const ProductionPrefetchResult({
    required this.totalFeeds,
    required this.usableFeeds,
    required this.downloadedFormulations,
    required this.unavailableFeedIds,
    required this.failedFeedIds,
    required this.inventoryDownloaded,
    required this.cacheWriteFailed,
    required this.finishedAt,
    required this.formulations,
  });

  final int totalFeeds;
  final int usableFeeds;
  final int downloadedFormulations;

  final List<int> unavailableFeedIds;
  final List<int> failedFeedIds;

  final bool inventoryDownloaded;
  final bool cacheWriteFailed;

  final DateTime finishedAt;
  final Map<int, Map<int, String>> formulations;

  bool get isComplete =>
      failedFeedIds.isEmpty && inventoryDownloaded && !cacheWriteFailed;

  bool get isReady => isComplete && downloadedFormulations > 0;

  int get unavailableFeeds => unavailableFeedIds.length;

  int get failedFeeds => failedFeedIds.length;
}

class ProductionPrefetchService {
  ProductionPrefetchService({required ApiClient apiClient, required this.reads})
    : _apiClient = apiClient,
      _feeds = FeedService(apiClient: apiClient),
      _formulas = FeedFormulaService(apiClient: apiClient),
      _inventory = InventoryService(apiClient: apiClient);

  final OfflineReads reads;
  final ApiClient _apiClient;

  final FeedService _feeds;
  final FeedFormulaService _formulas;
  final InventoryService _inventory;

  static const _accountChanged = ApiException(
    'The active FeedTrack account changed.',
    statusCode: 401,
  );

  Future<ProductionPrefetchResult> download({
    required User owner,
    required String token,
    void Function(ProductionPrefetchProgress)? onProgress,
  }) async {
    if (owner.role != User.roleProductionStaff || !owner.isApproved) {
      throw const ApiException(
        'This account cannot download production formulations.',
        statusCode: 403,
      );
    }

    if (token.trim().isEmpty) {
      throw const ApiException(
        'Sign in again before downloading production data.',
        statusCode: 401,
      );
    }

    final scope = OfflineReads.scopeFor(owner);
    final generation = reads.generation;

    _ensureAccount(scope, generation);

    return OfflineReads.live(
      () => OfflineReads.verifyWrites(
        () => _downloadSnapshots(
          scope: scope,
          generation: generation,
          onProgress: onProgress,
        ),
      ),
      token: token,
    );
  }

  Future<ProductionPrefetchResult> _downloadSnapshots({
    required String scope,
    required int generation,
    required void Function(ProductionPrefetchProgress)? onProgress,
  }) async {
    _ensureAccount(scope, generation);

    var cacheWriteFailed = false;

    var inventoryDownloaded = false;
    var usableFeeds = 0;
    var downloadedFormulations = 0;
    var processedFeeds = 0;
    var totalFeeds = 0;
    final formulations = <int, Map<int, String>>{};

    void report(ProductionPrefetchStage stage) => onProgress?.call((
      stage: stage,
      totalFeeds: totalFeeds,
      processedFeeds: processedFeeds,
      usableFeeds: usableFeeds,
      verifiedFormulations: downloadedFormulations,
    ));

    report(ProductionPrefetchStage.catalog);
    final feeds = await _feeds.getFeeds();
    _ensureAccount(scope, generation);
    totalFeeds = feeds.length;
    report(ProductionPrefetchStage.inventory);

    final unavailableFeedIds = <int>[];
    final failedFeedIds = <int>[];

    // Retrieve physical inventory and reservation data.
    try {
      await _inventory.getInventory();

      _ensureAccount(scope, generation);

      inventoryDownloaded = true;
    } on ApiException catch (error) {
      _ensureAccount(scope, generation);
      cacheWriteFailed = error.code == 'cache_write_failed';
      _rethrowBlockingError(error);
    }

    // Download one feed at a time to avoid overloading
    // the mobile device or Laravel server.
    for (final feed in feeds) {
      _ensureAccount(scope, generation);
      report(ProductionPrefetchStage.options);

      try {
        // Download all usable formulation options.
        final options = await _formulas.getOptions(feed.id);

        _ensureAccount(scope, generation);
        final saved = <int, String>{};
        formulations[feed.id] = saved;

        if (options.isEmpty) {
          unavailableFeedIds.add(feed.id);
          continue;
        }

        report(ProductionPrefetchStage.details);

        // Cache the default formulation because existing
        // production screens can request it without an ID.
        if (options.length == 1) {
          await _formulas.getFormula(feed.id, expectedOption: options.single);
          _ensureAccount(scope, generation);
        }

        // Cache explicit formulation ID requests as well.
        // They have different cache keys from the default.
        for (final option in options) {
          _ensureAccount(scope, generation);

          await _formulas.getFormula(
            feed.id,
            formulaId: option.id,
            expectedOption: option,
          );

          _ensureAccount(scope, generation);

          if (saved.isEmpty) usableFeeds++;
          saved[option.id] = option.revision;
          downloadedFormulations++;
        }
      } on ApiException catch (error) {
        _ensureAccount(scope, generation);
        cacheWriteFailed =
            cacheWriteFailed || error.code == 'cache_write_failed';
        _rethrowBlockingError(error);

        failedFeedIds.add(feed.id);
      } on FormatException {
        _ensureAccount(scope, generation);

        failedFeedIds.add(feed.id);
      } finally {
        processedFeeds++;
      }
    }

    _ensureAccount(scope, generation);
    report(ProductionPrefetchStage.verifying);

    return ProductionPrefetchResult(
      totalFeeds: feeds.length,
      usableFeeds: usableFeeds,
      downloadedFormulations: downloadedFormulations,
      unavailableFeedIds: List.unmodifiable(unavailableFeedIds),
      failedFeedIds: List.unmodifiable(failedFeedIds),
      inventoryDownloaded: inventoryDownloaded,
      cacheWriteFailed: cacheWriteFailed,
      finishedAt: DateTime.now().toUtc(),
      formulations: Map.unmodifiable(formulations),
    );
  }

  Future<bool> verifySnapshots(ProductionOfflineReadiness readiness) async {
    final scope = readiness.scope;
    final generation = reads.generation;
    try {
      _ensureAccount(scope, generation);
      for (final identifier in readiness.requiredSnapshots) {
        final endpoint = Uri.parse(identifier);
        final request = RequestOptions(
          baseUrl: _apiClient.dio.options.baseUrl,
          path: endpoint.path,
          queryParameters: endpoint.queryParameters,
        );
        final cached = await reads.cached(
          request,
          request.uri.toString(),
          scope,
          announce: false,
        );
        _ensureAccount(scope, generation);
        if (cached == null) return false;
        switch (endpoint.path) {
          case '/feeds':
            final feeds = ApiResponse.decodeList(
              cached.data,
              FeedProduct.fromJson,
            );
            if (feeds.length != readiness.formulations.length ||
                feeds.map((feed) => feed.id).toSet().length != feeds.length ||
                feeds.any(
                  (feed) => !readiness.formulations.containsKey(feed.id),
                )) {
              return false;
            }
          case '/inventory':
            ApiResponse.decodeList(cached.data, InventoryItem.fromJson);
          case final path when path.endsWith('/options'):
            final feedId = int.parse(endpoint.pathSegments[1]);
            final expected = readiness.formulations[feedId]!;
            final actual = ApiResponse.decodeList(
              cached.data,
              FeedFormulaOption.fromJson,
            );
            if (actual.length != expected.length ||
                actual.any(
                  (option) => expected[option.id] != option.revision,
                )) {
              return false;
            }
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  void _ensureAccount(String scope, int generation) {
    if (reads.scope != scope || reads.generation != generation) {
      throw _accountChanged;
    }
  }

  void _rethrowBlockingError(ApiException error) {
    final status = error.statusCode;

    // Stop downloading if the server is unreachable,
    // the account is unauthorized, or the server
    // requests that the client retry later.
    if (error.transportFailure ||
        status == 401 ||
        status == 403 ||
        status == 408 ||
        status == 429 ||
        (status != null && status >= 500)) {
      throw error;
    }
  }
}

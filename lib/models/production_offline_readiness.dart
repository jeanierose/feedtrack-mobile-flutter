enum ProductionOfflineReadinessStatus {
  notDownloaded,
  downloading,
  ready,
  partial,
  stale,
  failed,
  unavailable,
}

class ProductionOfflineReadiness {
  ProductionOfflineReadiness({
    required this.scope,
    this.status = ProductionOfflineReadinessStatus.notDownloaded,
    this.totalFeeds = 0,
    this.usableFeeds = 0,
    this.downloadedFormulations = 0,
    Iterable<int> unavailableFeedIds = const [],
    Iterable<int> failedFeedIds = const [],
    this.inventoryDownloaded = false,
    this.cacheVerified = false,
    this.lastSuccessfulDownload,
    this.lastAttemptedDownload,
    this.failure,
    Map<int, Map<int, String>> formulations = const {},
  }) : unavailableFeedIds = List.unmodifiable(unavailableFeedIds),
       failedFeedIds = List.unmodifiable(failedFeedIds),
       formulations = Map.unmodifiable({
         for (final feed in formulations.entries)
           feed.key: Map<int, String>.unmodifiable(feed.value),
       });

  static const version = 1;
  static final _revision = RegExp(r'^[a-f0-9]{64}$');

  final String scope;
  final ProductionOfflineReadinessStatus status;
  final int totalFeeds;
  final int usableFeeds;
  final int downloadedFormulations;
  final List<int> unavailableFeedIds;
  final List<int> failedFeedIds;
  final bool inventoryDownloaded;
  final bool cacheVerified;
  final DateTime? lastSuccessfulDownload;
  final DateTime? lastAttemptedDownload;
  final String? failure;
  final Map<int, Map<int, String>> formulations;

  bool get isReady =>
      status == ProductionOfflineReadinessStatus.ready &&
      cacheVerified &&
      inventoryDownloaded &&
      downloadedFormulations > 0;

  Iterable<String> get requiredSnapshots sync* {
    yield '/feeds';
    yield '/inventory';
    for (final feed in formulations.entries) {
      final path = '/feed-formulas/${feed.key}';
      yield '$path/options';
      if (feed.value.length == 1) yield path;
      for (final id in feed.value.keys) {
        yield '$path?formula_id=$id';
      }
    }
  }

  ProductionOfflineReadiness copyWith({
    ProductionOfflineReadinessStatus? status,
    bool? cacheVerified,
    DateTime? lastSuccessfulDownload,
    DateTime? lastAttemptedDownload,
    String? failure,
  }) => ProductionOfflineReadiness(
    scope: scope,
    status: status ?? this.status,
    totalFeeds: totalFeeds,
    usableFeeds: usableFeeds,
    downloadedFormulations: downloadedFormulations,
    unavailableFeedIds: unavailableFeedIds,
    failedFeedIds: failedFeedIds,
    inventoryDownloaded: inventoryDownloaded,
    cacheVerified: cacheVerified ?? this.cacheVerified,
    lastSuccessfulDownload:
        lastSuccessfulDownload ?? this.lastSuccessfulDownload,
    lastAttemptedDownload: lastAttemptedDownload ?? this.lastAttemptedDownload,
    failure: failure,
    formulations: formulations,
  );

  Map<String, Object?> toJson() => {
    'version': version,
    'scope': scope,
    'status':
        (status == ProductionOfflineReadinessStatus.downloading
                ? ProductionOfflineReadinessStatus.stale
                : status)
            .name,
    'total_feeds': totalFeeds,
    'usable_feeds': usableFeeds,
    'downloaded_formulations': downloadedFormulations,
    'unavailable_feed_ids': unavailableFeedIds,
    'failed_feed_ids': failedFeedIds,
    'inventory_downloaded': inventoryDownloaded,
    'cache_verified':
        status != ProductionOfflineReadinessStatus.downloading && cacheVerified,
    'last_success': lastSuccessfulDownload?.toUtc().toIso8601String(),
    'last_attempt': lastAttemptedDownload?.toUtc().toIso8601String(),
    'failure': failure,
    'formulations': {
      for (final feed in formulations.entries)
        '${feed.key}': {
          for (final formula in feed.value.entries)
            '${formula.key}': formula.value,
        },
    },
  };

  static ProductionOfflineReadiness? fromJson(Map<String, Object?> json) {
    try {
      if (json['version'] != version) return null;
      final scope = json['scope'] as String;
      if (scope.isEmpty) return null;
      final storedStatus = ProductionOfflineReadinessStatus.values.byName(
        json['status'] as String,
      );
      final status =
          storedStatus == ProductionOfflineReadinessStatus.downloading
          ? ProductionOfflineReadinessStatus.stale
          : storedStatus;
      final total = json['total_feeds'] as int;
      final usable = json['usable_feeds'] as int;
      final downloaded = json['downloaded_formulations'] as int;
      final unavailable = List<int>.from(json['unavailable_feed_ids'] as List);
      final failed = List<int>.from(json['failed_feed_ids'] as List);
      final inventory = json['inventory_downloaded'] as bool;
      final verified = json['cache_verified'] as bool;
      final formulas = <int, Map<int, String>>{};
      for (final feed in (json['formulations'] as Map).entries) {
        final feedId = int.parse(feed.key as String);
        if (feedId <= 0 || formulas.containsKey(feedId)) return null;
        final revisions = <int, String>{};
        for (final formula in (feed.value as Map).entries) {
          final id = int.parse(formula.key as String);
          final revision = formula.value as String;
          if (id <= 0 ||
              !_revision.hasMatch(revision) ||
              revisions.containsKey(id)) {
            return null;
          }
          revisions[id] = revision;
        }
        formulas[feedId] = revisions;
      }
      final knownUsable = formulas.values
          .where((items) => items.isNotEmpty)
          .length;
      final knownFormulas = formulas.values.fold(
        0,
        (sum, items) => sum + items.length,
      );
      if (total < 0 ||
          usable < 0 ||
          usable > total ||
          downloaded < 0 ||
          formulas.length > total ||
          unavailable.any((id) => id <= 0) ||
          failed.any((id) => id <= 0)) {
        return null;
      }
      final success = _date(json['last_success']);
      final attempt = _date(json['last_attempt']);
      final complete =
          status == ProductionOfflineReadinessStatus.ready ||
          status == ProductionOfflineReadinessStatus.unavailable;
      if (complete &&
          (!inventory ||
              !verified ||
              (downloaded > 0) !=
                  (status == ProductionOfflineReadinessStatus.ready) ||
              failed.isNotEmpty ||
              usable != knownUsable ||
              total != formulas.length ||
              downloaded != knownFormulas ||
              success == null ||
              attempt == null ||
              unavailable.length != total - knownUsable ||
              unavailable.toSet().length != unavailable.length ||
              unavailable.any((id) => formulas[id]?.isEmpty != true))) {
        return null;
      }
      return ProductionOfflineReadiness(
        scope: scope,
        status: status,
        totalFeeds: total,
        usableFeeds: usable,
        downloadedFormulations: downloaded,
        unavailableFeedIds: unavailable,
        failedFeedIds: failed,
        inventoryDownloaded: inventory,
        cacheVerified: complete && verified,
        lastSuccessfulDownload: success,
        lastAttemptedDownload: attempt,
        failure: json['failure'] as String?,
        formulations: formulas,
      );
    } on TypeError {
      return null;
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  static DateTime? _date(Object? value) =>
      value == null ? null : DateTime.parse(value as String).toUtc();
}

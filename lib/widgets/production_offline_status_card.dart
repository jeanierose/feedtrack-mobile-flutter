import 'package:flutter/material.dart';

import '../app/feedtrack_ui.dart';
import '../models/production_offline_readiness.dart';
import '../providers/production_offline_provider.dart';
import '../services/production_prefetch_service.dart';

class ProductionOfflineStatusCard extends StatelessWidget {
  const ProductionOfflineStatusCard({
    required this.provider,
    required this.offline,
    this.scope,
    super.key,
  });

  final ProductionOfflineProvider provider;
  final bool offline;
  final String? scope;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: provider,
    builder: (context, _) {
      final state = provider.state;
      if (state == null || (scope != null && state.scope != scope)) {
        return const SizedBox.shrink();
      }
      final progress = provider.progress;
      final downloading =
          state.status == ProductionOfflineReadinessStatus.downloading;
      final (badge, label) = switch (state.status) {
        ProductionOfflineReadinessStatus.notDownloaded => (
          'pending',
          'Not downloaded',
        ),
        ProductionOfflineReadinessStatus.downloading => (
          'processing',
          'Downloading production data',
        ),
        ProductionOfflineReadinessStatus.ready => (
          'completed',
          'Ready for offline production',
        ),
        ProductionOfflineReadinessStatus.partial => (
          'review',
          'Partially downloaded',
        ),
        ProductionOfflineReadinessStatus.stale => (
          'review',
          'Refresh required',
        ),
        ProductionOfflineReadinessStatus.failed => (
          'failed',
          'Download failed',
        ),
        ProductionOfflineReadinessStatus.unavailable => (
          'pending',
          'No usable formulations',
        ),
      };
      final localizations = MaterialLocalizations.of(context);
      final refreshed = state.lastSuccessfulDownload?.toLocal();
      final total = progress?.totalFeeds ?? state.totalFeeds;
      final count =
          progress?.verifiedFormulations ?? state.downloadedFormulations;
      final usable = progress?.usableFeeds ?? state.usableFeeds;
      final unavailable = state.unavailableFeedIds.length;
      final countsAvailable =
          total > 0 ||
          state.lastSuccessfulDownload != null ||
          state.status == ProductionOfflineReadinessStatus.unavailable;
      final stage = switch (progress?.stage) {
        ProductionPrefetchStage.catalog => 'Loading the feed catalog…',
        ProductionPrefetchStage.inventory => 'Downloading inventory…',
        ProductionPrefetchStage.options || ProductionPrefetchStage.details =>
          'Checking formulations (${progress!.processedFeeds} of $total feeds processed)…',
        ProductionPrefetchStage.verifying ||
        ProductionPrefetchStage.finished => 'Verifying saved snapshots…',
        null => 'Connecting to FeedTrack…',
      };
      return FeedTrackRecordCard(
        title: 'Production Offline Data',
        subtitle: [
          if (downloading) stage,
          if (countsAvailable)
            '$count formulations downloaded · $usable of $total feed products have usable formulations'
          else if (!downloading)
            'Feed and formulation counts are unavailable.',
          if (!downloading && countsAvailable)
            '$unavailable feed ${unavailable == 1 ? 'product' : 'products'} without usable formulations',
          if (state.failedFeedIds.isNotEmpty && !downloading)
            '${state.failedFeedIds.length} feed downloads failed',
          if (!downloading)
            switch (state.status) {
              ProductionOfflineReadinessStatus.stale =>
                'Inventory snapshot requires verification',
              _ when state.inventoryDownloaded =>
                'Inventory snapshot downloaded',
              _ => 'Inventory snapshot unavailable',
            },
          if (refreshed != null)
            'Last successful refresh ${localizations.formatShortDate(refreshed)} ${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(refreshed))}',
          if (!downloading && state.failure != null) state.failure!,
          if (offline) 'Production data is based on the last downloaded snapshot. Current stock availability will be verified during synchronization.',
        ].join('\n'),
        statuses: [FeedTrackStatusBadge(badge, displayText: label)],
        actions: [
          TextButton.icon(
            onPressed: downloading ? null : provider.refresh,
            icon: const Icon(Icons.refresh),
            label: const Text('Refresh production data'),
          ),
        ],
      );
    },
  );
}

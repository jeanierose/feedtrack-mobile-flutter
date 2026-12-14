import 'package:flutter/material.dart';

import '../../../app/feedtrack_ui.dart';
import '../../../models/mobile_production_status.dart';

class ProductionSyncStatusBadge extends StatelessWidget {
  const ProductionSyncStatusBadge(this.status, {super.key});

  final MobileProductionSyncStatus status;

  @override
  Widget build(BuildContext context) {
    final (tone, label) = switch (status) {
      MobileProductionSyncStatus.pending => ('local_only', 'Local Only'),
      MobileProductionSyncStatus.synchronizing => (
        'processing',
        'Synchronizing',
      ),
      MobileProductionSyncStatus.partiallyApplied => (
        'awaiting_confirmation',
        'Partially Synced',
      ),
      MobileProductionSyncStatus.applied => ('completed', 'Server Confirmed'),
      MobileProductionSyncStatus.requiresReview => (
        'review',
        'Requires Review',
      ),
      MobileProductionSyncStatus.failed => ('failed', 'Sync Failed'),
    };
    return FeedTrackStatusBadge(tone, displayText: label);
  }
}

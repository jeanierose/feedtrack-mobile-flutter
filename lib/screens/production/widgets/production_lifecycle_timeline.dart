import 'package:flutter/material.dart';

import '../../../app/feedtrack_ui.dart';
import '../../../models/cashier_amounts.dart';
import '../../../models/mobile_production_batch.dart';
import '../../../models/mobile_production_operation.dart';
import '../../../models/mobile_production_status.dart';

String formatLifecycleTimestamp(BuildContext context, DateTime value) {
  final philippineTime = CashierAmounts.businessDate(value);
  final formats = MaterialLocalizations.of(context);
  final time = formats.formatTimeOfDay(TimeOfDay.fromDateTime(philippineTime));
  return '${formats.formatShortDate(philippineTime)} $time PHT';
}

class ProductionLifecycleTimeline extends StatelessWidget {
  const ProductionLifecycleTimeline({
    required this.batch,
    required this.operations,
    super.key,
  });

  final MobileProductionBatch batch;
  final List<MobileProductionOperation> operations;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (operations.isEmpty)
        const Text('Refresh the local batch to load its saved timeline.'),
      for (final operation in operations) ...[
        if (operation.sequenceNumber > 1) const Divider(height: 24),
        _event(context, operation),
      ],
    ],
  );

  Widget _event(BuildContext context, MobileProductionOperation operation) {
    final (stage, localLabel, serverTime) = switch (operation.action) {
      MobileProductionAction.create => (
        'Created · Pending',
        'Created on device',
        null,
      ),
      MobileProductionAction.start => (
        'Started · In Progress',
        'Started on device',
        batch.serverStartedAt,
      ),
      MobileProductionAction.finish => (
        'Finished · Awaiting Results',
        'Finished on device',
        batch.serverFinishedAt,
      ),
      MobileProductionAction.complete => (
        'Actual Output Recorded · Completed',
        'Completed on device',
        batch.serverCompletedAt,
      ),
      MobileProductionAction.cancel => (
        'Cancelled',
        'Cancelled on device',
        batch.serverCancelledAt,
      ),
    };
    final (deliveryLabel, confirmed) = switch (operation.syncStatus) {
      MobileProductionOperationStatus.applied => ('Confirmed by server', true),
      MobileProductionOperationStatus.requiresReview => (
        'Requires review',
        false,
      ),
      MobileProductionOperationStatus.failed => (
        'Synchronization failed',
        false,
      ),
      MobileProductionOperationStatus.synchronizing => (
        'Delivery confirmation pending',
        false,
      ),
      MobileProductionOperationStatus.pending
          when operation.delivery.nextAttempt != null =>
        ('Retry scheduled', false),
      MobileProductionOperationStatus.pending
          when operation.delivery.outcomeUncertain =>
        ('Outcome unconfirmed', false),
      MobileProductionOperationStatus.pending => (
        'Awaiting synchronization',
        false,
      ),
    };
    final timestamp = serverTime ?? operation.delivery.serverAppliedAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Icon(
                confirmed ? Icons.check_circle_outline : Icons.history,
                size: 18,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(stage, style: Theme.of(context).textTheme.titleSmall),
            ),
          ],
        ),
        FeedTrackAmountRow(
          localLabel,
          formatLifecycleTimestamp(context, operation.deviceRecordedAt),
        ),
        Text(deliveryLabel),
        if (operation.delivery.errorMessage case final reason?) Text(reason),
        if (confirmed && timestamp != null)
          FeedTrackAmountRow(
            serverTime == null ? 'Server acknowledgment' : 'Server timestamp',
            formatLifecycleTimestamp(context, timestamp),
          ),
      ],
    );
  }
}

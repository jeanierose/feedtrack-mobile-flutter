import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../app/feedtrack_ui.dart';
import '../../../providers/provisional_inventory_provider.dart';

class ProductionAllocationStatus extends StatelessWidget {
  const ProductionAllocationStatus({super.key});

  @override
  Widget build(BuildContext context) {
    final inventory = context.watch<ProvisionalInventoryProvider?>();
    if (inventory == null) return const SizedBox.shrink();
    final projection = inventory.projection;
    final unresolved =
        projection?.materials.values
            .where((material) => material.unresolved)
            .length ??
        0;
    final effects =
        projection?.materials.values
            .where(
              (material) =>
                  material.reservationDelta != 0 || material.physicalDelta != 0,
            )
            .length ??
        0;
    final finished = projection?.provisionalFinishedByFeed.length ?? 0;
    return FeedTrackSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Text(
            'Production stock allocation',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          Text(switch (projection) {
            _ when inventory.loading =>
              'Checking inventory and local production records.',
            null =>
              'Inventory availability is unverified. Refresh production data.',
            final value when value.snapshot == null =>
              'Inventory availability is unverified. Refresh production data.',
            final value when value.globallyBlocked =>
              'Allocation is blocked until stock evidence can be reconciled.',
            _ when unresolved > 0 =>
              '$unresolved materials need reconciliation.',
            _ => 'Saved inventory is available for allocation checks.',
          }),
          if (effects > 0) Text('$effects materials with local stock effects'),
          if (finished > 0)
            Text('$finished feed products with provisional output'),
          if (inventory.error case final message?) Text(message),
        ],
      ),
    );
  }
}

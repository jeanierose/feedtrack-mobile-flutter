import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../models/feed_formula.dart';
import '../../../models/production_quantities.dart';
import '../../../models/provisional_inventory.dart';

class LifecycleIngredientRequirements extends StatelessWidget {
  const LifecycleIngredientRequirements({
    required this.formula,
    required this.plannedGrams,
    required this.requirements,
    this.projection,
    this.useAuthoritativeInventory = false,
    super.key,
  });

  final FeedFormula formula;
  final int plannedGrams;
  final Map<int, int> requirements;
  final ProvisionalInventoryProjection? projection;
  final bool useAuthoritativeInventory;

  @override
  Widget build(BuildContext context) {
    final formulated = requirements.values.fold(0, (sum, value) => sum + value);
    final reference = formula.items.fold(
      0,
      (sum, item) => sum + item.referenceKg,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Ingredient requirements',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        _weight('Planned production', plannedGrams),
        _weight('Formulation reference', formula.baseQuantityKg),
        _weight('Reference ingredient total', reference),
        _weight('Formulated input', formulated),
        if (formulated > plannedGrams)
          _weight('Additional allowance', formulated - plannedGrams),
        Text('${formula.items.length} ingredients'),
        const SizedBox(height: 8),
        Text(
          useAuthoritativeInventory
              ? 'Allocation uses verified server stock and this account’s local production records.'
              : 'Downloaded stock snapshot. The server verifies final material availability.',
        ),
        for (final item in formula.items)
          _ingredient(context, item, requirements[item.rawMaterialId]!),
      ],
    );
  }

  Widget _ingredient(
    BuildContext context,
    FeedFormulaItem item,
    int requiredGrams,
  ) {
    final material = projection?.materials[item.rawMaterialId];
    final available = useAuthoritativeInventory
        ? projection?.safeAvailable(item.rawMaterialId)
        : item.verifiedProductionAvailableKg;
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              item.materialName,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            _weight('Reference', item.referenceKg),
            _weight('Required', requiredGrams),
            if (useAuthoritativeInventory) ...[
              _weight('Safe allocatable stock', available),
              if (material?.authoritative?.supportsKg == true)
                ExpansionTile(
                  title: const Text('Stock details'),
                  tilePadding: EdgeInsets.zero,
                  expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _weight(
                      'Server physical stock',
                      material!.authoritative!.physical,
                    ),
                    _weight(
                      'Server reserved stock',
                      material.authoritative!.reserved,
                    ),
                    _weight(
                      'Server available stock',
                      material.authoritative!.available,
                    ),
                    _weight(
                      'Local reservation change',
                      material.reservationDelta,
                    ),
                    _weight('Local physical change', material.physicalDelta),
                    _weight(
                      'Projected availability',
                      material.projectedAvailable,
                    ),
                    if (material.heldRelease > 0)
                      _weight(
                        'Release awaiting confirmation',
                        material.heldRelease,
                      ),
                  ],
                ),
            ] else ...[
              _weight('Physical stock', item.stockKg),
              _weight('Reserved', item.reservedStockKg),
              _weight('Available', available),
            ],
            if (available == null)
              Text(
                useAuthoritativeInventory
                    ? 'Availability cannot be verified. Refresh production inventory or review unresolved stock effects.'
                    : 'Stock snapshot unverified',
              )
            else if (requiredGrams > available)
              Text(
                'Shortage ${formatProductionKg(requiredGrams - available)} kg',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    );
  }

  Widget _weight(String label, int? grams) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    spacing: 8,
    children: [
      Text(label),
      Text(
        grams == null ? 'Unverified' : '${formatProductionKg(grams)} kg',
        style: const TextStyle(color: AppTheme.darkTeal),
      ),
    ],
  );
}

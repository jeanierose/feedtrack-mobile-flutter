import 'package:flutter/material.dart';

import '../../../app/feedtrack_ui.dart';
import '../../../models/production_quantities.dart';

class ProductionOutputSummary extends StatelessWidget {
  const ProductionOutputSummary({required this.output, super.key});

  final ProductionOutput output;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      _weight('Formulated input', output.formulatedGrams),
      _weight('Actual finished output', output.actualGrams),
      _weight('Production difference', output.differenceGrams),
      FeedTrackAmountRow('Yield', output.formattedYield),
      FeedTrackAmountRow('Full 50 kg sacks', '${output.fullSacks}'),
      _weight('Remaining output', output.remainingGrams),
    ],
  );

  Widget _weight(String label, int grams) =>
      FeedTrackAmountRow(label, '${formatProductionKg(grams)} kg');
}

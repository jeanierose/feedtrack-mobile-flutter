import 'package:feedtrack_fluttermobile/models/production_quantities.dart';
import 'package:feedtrack_fluttermobile/models/transaction_requests.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('scales and rounds ingredients to thousandths of a kilogram', () {
    expect(scaleIngredientKg(96000, 800000, 400000), 48000);
    expect(scaleIngredientKg(1, 800000, 400000), 1);
    expect(scaleIngredientKg(1, 800000, 399999), 0);
    expect(parseProductionKg('0.125'), 125);
    expect(parseProductionKg('0.1251'), isNull);
    expect(parseProductionKg('0.1250'), isNull);
    expect(parseProductionKg('-1'), isNull);
    expect(formatProductionKg(12500), '12.500');
  });

  test('measured submission preserves precision and a zero output', () {
    final request = ProductionBatchRequest.measured(
      feedId: 7,
      batchDate: DateTime(2026, 12, 9),
      formulaId: 3,
      formulaVersion: 'recipe-hash',
      submissionToken: 'submission-hash',
      plannedKg: 400000,
      outputKg: 0,
      recoverableKg: 125,
      actualIngredientsKg: {2: 48000, 5: 12500},
      lossReason: 'other',
      lossRemarks: 'Equipment failure',
    );
    expect(request.toJson(), {
      'feed_id': 7,
      'batch_date': '2026-12-09',
      'formula_version': 'recipe-hash',
      'submission_token': 'submission-hash',
      'formula_id': 3,
      'target_quantity': '400.000',
      'actual_output_kg': '0.000',
      'recoverable_kg': '0.125',
      'ingredients': [
        {'raw_material_id': 2, 'actual_quantity_kg': '48.000'},
        {'raw_material_id': 5, 'actual_quantity_kg': '12.500'},
      ],
      'loss_reason': 'other',
      'loss_remarks': 'Equipment failure',
    });
  });
}

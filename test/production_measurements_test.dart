import 'package:feedtrack_fluttermobile/models/production_quantities.dart';
import 'package:feedtrack_fluttermobile/models/feed_formula.dart';
import 'package:feedtrack_fluttermobile/models/transaction_requests.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('shared formulation scaling fixtures', () {
    test('A: exact formulation', () {
      final allocations = scaleProductionIngredients(
        {1: 50000, 2: 30000, 3: 20000},
        100000,
        1000000,
      )!;
      expect(allocations, {1: 500000, 2: 300000, 3: 200000});
      expect(allocations.values.reduce((a, b) => a + b), 1000000);
    });

    test('B: additional allowance', () {
      final allocations = scaleProductionIngredients(
        {1: 250000, 2: 150000, 3: 105000},
        500000,
        1000000,
      )!;
      expect(allocations, {1: 500000, 2: 300000, 3: 210000});
      expect(allocations.values.reduce((a, b) => a + b), 1010000);
    });

    test('C: cumulative rounding', () {
      expect(
        scaleProductionIngredients({1: 1000, 2: 1000, 3: 1000}, 3000, 1000),
        {1: 334, 2: 333, 3: 333},
      );
    });

    test('D: shuffled ingredients use the same material ID tie-breaker', () {
      expect(
        scaleProductionIngredients({3: 1000, 1: 1000, 2: 1000}, 3000, 1000),
        {1: 334, 2: 333, 3: 333},
      );
    });

    test('E: incomplete formulation is rejected', () {
      expect(
        scaleProductionIngredients(
          {1: 14000, 2: 14000, 3: 10000},
          150000,
          500000,
        ),
        isNull,
      );
    });

    test('F: zero allocation is rejected', () {
      expect(
        scaleProductionIngredients({1: 1, 2: 99999}, 100000, 1000),
        isNull,
      );
    });

    test(
      'G: reservations reduce usable stock and expose the signed shortage',
      () {
        final ingredient = FeedFormulaItem.fromJson({
          'id': 1,
          'raw_material_id': 1,
          'quantity_kg': '200.000',
          'current_stock': '500.000',
          'reserved_stock': '350.000',
          'reorder_level': '0.000',
        });
        expect(ingredient.stockKg, 500000);
        expect(ingredient.reservedStockKg, 350000);
        expect(ingredient.availableStockKg, 150000);
        final remaining = ingredient.availableStockKg! - ingredient.referenceKg;
        expect(remaining, -50000);
        expect(remaining < 0, isTrue);
      },
    );

    test('H: allowance that pushes the input over the maximum is rejected', () {
      expect(
        scaleProductionIngredients(
          {1: 60000, 2: 50000},
          100000,
          maxProductionMilliKg,
        ),
        isNull,
      );
    });
  });

  test(
    'matches the API allocation and rejects unusable planned quantities',
    () {
      expect(scaleProductionIngredients({30: 334, 20: 333, 10: 333}, 1000, 5), {
        10: 2,
        20: 1,
        30: 2,
      });
      expect(scaleProductionIngredients({10: 1000, 20: 1}, 1000, 2500), {
        10: 2500,
        20: 3,
      });
      expect(scaleProductionIngredients({10: 1000, 20: 1}, 1000, 1), isNull);
      expect(scaleProductionIngredients({10: 999}, 1000, 1000), isNull);
      expect(
        scaleProductionIngredients({10: 1001}, 1000, maxProductionMilliKg),
        isNull,
      );
    },
  );

  test('preserves signed available stock and marks legacy stock unknown', () {
    final json = <String, dynamic>{
      'id': 3,
      'raw_material_id': 4,
      'quantity_kg': '0.333',
      'current_stock': '1.000',
      'reorder_level': '0.000',
    };
    final legacy = FeedFormulaItem.fromJson(json);
    expect(legacy.stockKg, 1000);
    expect(legacy.reservedStockKg, isNull);
    expect(legacy.availableStockKg, isNull);
    final reserved = FeedFormulaItem.fromJson({
      ...json,
      'reserved_stock': '1.001',
      'available_stock': '-0.001',
    });
    expect(reserved.stockKg, 1000);
    expect(reserved.reservedStockKg, 1001);
    expect(reserved.availableStockKg, -1);
  });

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

import 'package:dio/dio.dart';
import 'package:feedtrack_fluttermobile/api/api_client.dart';
import 'package:feedtrack_fluttermobile/models/dashboard_summary.dart';
import 'package:feedtrack_fluttermobile/providers/production_batch_provider.dart';
import 'package:feedtrack_fluttermobile/services/production_batch_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('production summary reads persisted material totals by unit', () {
    final summary = DashboardSummary.fromJson({
      'feed_produced': '75.00',
      'production_batches': 1,
      'raw_material_usage': [
        {'material_name': 'Corn', 'total_used': '75.00', 'unit': 'kg'},
      ],
      'missing_material_snapshots': 1,
    });
    expect(summary.rawMaterialUsage!.single.name, 'Corn');
    expect(summary.rawMaterialUsage!.single.quantity, '75.00');
    expect(summary.rawMaterialUsage!.single.unit, 'kg');
    expect(summary.missingMaterialSnapshots, 1);
  });

  test('history reads saved batch conversion and material usage', () async {
    final client = ApiClient();
    client.dio.interceptors.clear();
    client.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          expect(options.method, 'GET');
          expect(options.path, '/production-batches');
          handler.resolve(
            Response(
              requestOptions: options,
              data: {
                'data': [
                  {
                    'id': 12,
                    'batch_code': 'FT-12',
                    'batch_date': '2026-11-25',
                    'feed_name': 'Hog Starter',
                    'category': 'Hog',
                    'total_weight': '75.00',
                    'full_sacks': 1,
                    'remaining_kg': '25.00',
                    'status': 'completed',
                    'target_quantity': '76.000',
                    'actual_input_kg': '75.250',
                    'recoverable_kg': '0.125',
                    'weight_difference_kg': '0.250',
                    'production_loss_kg': '0.125',
                    'loss_rate': '0.17',
                    'yield_rate': '99.67',
                    'expected_loss_percent': '0.200',
                    'loss_reason': 'handling',
                    'formula_version_number': 2,
                    'raw_materials': [
                      {
                        'material_name': 'Corn',
                        'required_quantity': '76.000',
                        'deducted_quantity': '75.250',
                        'unit': 'kg',
                      },
                    ],
                  },
                ],
                'next_page': null,
              },
            ),
          );
        },
      ),
    );
    final provider = ProductionBatchProvider(
      productionBatchService: ProductionBatchService(apiClient: client),
    );
    addTearDown(provider.dispose);
    await provider.loadHistory();
    final batch = provider.batches.single;
    expect(batch.fullSacks, 1);
    expect(batch.remainingKg, '25.00');
    expect(batch.materials.single.name, 'Corn');
    expect(batch.materials.single.quantity, '75.250');
    expect(batch.materials.single.requiredQuantity, '76.000');
    expect(batch.plannedKg, '76.000');
    expect(batch.inputKg, '75.250');
    expect(batch.recoverableKg, '0.125');
    expect(batch.weightDifferenceKg, '0.250');
    expect(batch.lossKg, '0.125');
    expect(batch.yieldRate, '99.67');
    expect(batch.expectedLossPercent, '0.200');
    expect(batch.formulaVersion, '2');
  });
}

import 'package:flutter/material.dart';

import '../../../models/mobile_production_batch.dart';
import '../../../models/production_quantities.dart';
import '../../../models/transaction_requests.dart';

class LifecycleQuantityInput extends StatelessWidget {
  const LifecycleQuantityInput({
    required this.controller,
    required this.unit,
    required this.enabled,
    required this.onChanged,
    required this.onUnitChanged,
    this.error,
    super.key,
  });

  final TextEditingController controller;
  final ProductionBatchUnit unit;
  final bool enabled;
  final VoidCallback onChanged;
  final ValueChanged<ProductionBatchUnit> onUnitChanged;
  final String? error;

  static const _kgPerSack = MobileProductionBatch.sackWeightGrams ~/ 1000;

  static int? grams(String text, ProductionBatchUnit unit) {
    final amount = parseProductionKg(text);
    if (amount == null || amount <= 0) return null;
    final grams = unit == ProductionBatchUnit.sacks
        ? amount * _kgPerSack
        : amount;
    return grams <= maxProductionMilliKg ? grams : null;
  }

  static String? convert(int grams, ProductionBatchUnit unit) {
    if (unit == ProductionBatchUnit.kilograms) return formatProductionKg(grams);
    return grams % _kgPerSack == 0
        ? formatProductionKg(grams ~/ _kgPerSack)
        : null;
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextField(
        controller: controller,
        enabled: enabled,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (_) => onChanged(),
        decoration: InputDecoration(
          labelText: 'Planned production quantity',
          errorText: error,
        ),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<ProductionBatchUnit>(
        initialValue: unit,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Quantity unit'),
        items: const [
          DropdownMenuItem(
            value: ProductionBatchUnit.kilograms,
            child: Text('Kilograms'),
          ),
          DropdownMenuItem(
            value: ProductionBatchUnit.sacks,
            child: Text('Sacks (50 kg)'),
          ),
        ],
        onChanged: enabled
            ? (value) {
                if (value != null) onUnitChanged(value);
              }
            : null,
      ),
    ],
  );
}

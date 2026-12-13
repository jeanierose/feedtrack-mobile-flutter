import 'feed_formula.dart';
import 'feed_product.dart';
import 'mobile_production_status.dart';
import 'production_quantities.dart';
import 'submission_token.dart';

/// A form creates one intent and retains it until recording is confirmed.
class MobileProductionCreationIntent {
  const MobileProductionCreationIntent({
    required this.clientBatchUuid,
    required this.operationUuid,
  });

  factory MobileProductionCreationIntent.allocate() =>
      MobileProductionCreationIntent(
        clientBatchUuid: newSubmissionToken(),
        operationUuid: newSubmissionToken(),
      );

  final String clientBatchUuid;
  final String operationUuid;
}

class MobileProductionCreateRequest {
  const MobileProductionCreateRequest({
    required this.intent,
    required this.feed,
    required this.formula,
    required this.batchDate,
    required this.plannedQuantityGrams,
    this.remarks,
  });

  final MobileProductionCreationIntent intent;
  final FeedProduct feed;
  final FeedFormula formula;
  final DateTime batchDate;
  final int plannedQuantityGrams;
  final String? remarks;
}

class MobileProductionIngredientSnapshot {
  MobileProductionIngredientSnapshot({
    required this.formulaItemId,
    required this.materialId,
    required this.materialName,
    required this.referenceGrams,
    required this.requiredGrams,
    required this.stockGrams,
    required this.reservedGrams,
    required this.availableGrams,
  }) {
    if (formulaItemId <= 0 ||
        materialId <= 0 ||
        materialName.trim().isEmpty ||
        referenceGrams <= 0 ||
        referenceGrams > maxProductionMilliKg ||
        requiredGrams <= 0 ||
        requiredGrams > maxProductionMilliKg ||
        stockGrams < 0 ||
        stockGrams > maxProductionMilliKg ||
        reservedGrams < 0 ||
        reservedGrams > maxProductionMilliKg ||
        availableGrams != stockGrams - reservedGrams) {
      throw const FormatException('Invalid ingredient or stock evidence.');
    }
  }

  final int formulaItemId;
  final int materialId;
  final String materialName;
  final int referenceGrams;
  final int requiredGrams;
  final int stockGrams;
  final int reservedGrams;
  final int availableGrams;

  factory MobileProductionIngredientSnapshot.fromJson(
    Map<String, Object?> json,
  ) => MobileProductionIngredientSnapshot(
    formulaItemId: json['formula_item_id'] as int,
    materialId: json['material_id'] as int,
    materialName: json['material_name'] as String,
    referenceGrams: json['reference_grams'] as int,
    requiredGrams: json['required_grams'] as int,
    stockGrams: json['stock_grams'] as int,
    reservedGrams: json['reserved_grams'] as int,
    availableGrams: json['available_grams'] as int,
  );

  Map<String, Object?> toJson() => {
    'formula_item_id': formulaItemId,
    'material_id': materialId,
    'material_name': materialName,
    'reference_grams': referenceGrams,
    'required_grams': requiredGrams,
    'stock_grams': stockGrams,
    'reserved_grams': reservedGrams,
    'available_grams': availableGrams,
  };
}

class MobileProductionFormulationSnapshot {
  MobileProductionFormulationSnapshot({
    required this.feedId,
    required this.feedName,
    required this.formulaId,
    required this.formulaRevision,
    this.formulaName,
    this.formulaVersionNumber,
    required this.referenceGrams,
    required this.baseUnit,
    required Iterable<MobileProductionIngredientSnapshot> ingredients,
  }) : ingredients = List.unmodifiable(ingredients) {
    if (feedId <= 0 ||
        feedName.trim().isEmpty ||
        formulaId <= 0 ||
        !isMobileProductionRevision(formulaRevision) ||
        (formulaVersionNumber != null && formulaVersionNumber! <= 0) ||
        referenceGrams <= 0 ||
        referenceGrams > maxProductionMilliKg ||
        baseUnit != 'kg' ||
        this.ingredients.isEmpty ||
        this.ingredients
                .map((ingredient) => ingredient.materialId)
                .toSet()
                .length !=
            this.ingredients.length ||
        this.ingredients
                .map((ingredient) => ingredient.formulaItemId)
                .toSet()
                .length !=
            this.ingredients.length ||
        formulatedInputGrams > maxProductionMilliKg) {
      throw const FormatException('Invalid formulation evidence.');
    }
  }

  final int feedId;
  final String feedName;
  final int formulaId;
  final String formulaRevision;
  final String? formulaName;
  final int? formulaVersionNumber;
  final int referenceGrams;
  final String baseUnit;
  final List<MobileProductionIngredientSnapshot> ingredients;

  int get formulatedInputGrams =>
      ingredients.fold(0, (sum, ingredient) => sum + ingredient.requiredGrams);

  Map<int, int> get requirements => Map.unmodifiable({
    for (final ingredient in ingredients)
      ingredient.materialId: ingredient.requiredGrams,
  });

  bool matchesPlan(int plannedGrams) {
    final calculated = scaleProductionIngredients(
      {
        for (final ingredient in ingredients)
          ingredient.materialId: ingredient.referenceGrams,
      },
      referenceGrams,
      plannedGrams,
    );
    return calculated != null &&
        ingredients.every(
          (ingredient) =>
              calculated[ingredient.materialId] == ingredient.requiredGrams,
        );
  }

  factory MobileProductionFormulationSnapshot.fromJson(
    Map<String, Object?> json,
  ) {
    final snapshot = MobileProductionFormulationSnapshot(
      feedId: json['feed_id'] as int,
      feedName: json['feed_name'] as String,
      formulaId: json['formula_id'] as int,
      formulaRevision: json['formula_revision'] as String,
      formulaName: json['formula_name'] as String?,
      formulaVersionNumber: json['formula_version_number'] as int?,
      referenceGrams: json['reference_grams'] as int,
      baseUnit: json['base_unit'] as String,
      ingredients: (json['ingredients'] as List).map(
        (row) => MobileProductionIngredientSnapshot.fromJson(
          row as Map<String, Object?>,
        ),
      ),
    );
    if (json['formulated_input_grams'] != snapshot.formulatedInputGrams) {
      throw const FormatException('Invalid formulated input.');
    }
    return snapshot;
  }

  Map<String, Object?> toJson() => {
    'feed_id': feedId,
    'feed_name': feedName,
    'formula_id': formulaId,
    'formula_revision': formulaRevision,
    'formula_name': formulaName,
    'formula_version_number': formulaVersionNumber,
    'reference_grams': referenceGrams,
    'base_unit': baseUnit,
    'formulated_input_grams': formulatedInputGrams,
    'ingredients': ingredients
        .map((ingredient) => ingredient.toJson())
        .toList(),
  };
}

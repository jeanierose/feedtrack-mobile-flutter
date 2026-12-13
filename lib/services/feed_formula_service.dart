import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../api/api_response.dart';
import '../models/feed_formula.dart';

class FeedFormulaService {
  final ApiClient apiClient;

  FeedFormulaService({ApiClient? apiClient})
    : apiClient = apiClient ?? ApiClient();

  Future<List<FeedFormulaOption>> getOptions(int feedId) async {
    try {
      return await apiClient.getValidated('/feed-formulas/$feedId/options', (
        data,
      ) {
        final options = ApiResponse.decodeList(
          data,
          FeedFormulaOption.fromJson,
        );
        if (options.any(
              (option) => option.id <= 0 || option.baseQuantityKg <= 0,
            ) ||
            options.map((option) => option.id).toSet().length !=
                options.length) {
          throw ApiException.invalidResponse;
        }
        return options;
      });
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Future<void> verifyForProduction(
    int feedId,
    FeedFormula formula, {
    int? formulaId,
  }) async {
    List<FeedFormulaOption> options;
    try {
      options = await getOptions(feedId);
    } on ApiException catch (error) {
      if (error.statusCode == 404) {
        options = const [];
      } else if (error.transportFailure && error.statusCode == null) {
        throw const ApiException(
          'This formulation has not been verified for offline production. Connect to FeedTrack and refresh the production data.',
          code: 'formula_refresh_required',
        );
      } else {
        rethrow;
      }
    }
    if (options.isEmpty) {
      throw const ApiException(
        'No usable formulation is available for this feed.',
        code: 'formula_refresh_required',
      );
    }
    if (formula.feedId != feedId ||
        (formulaId != null && formula.id != formulaId) ||
        !options.any(formula.matchesOption)) {
      throw const ApiException(
        'The selected formulation has changed. Reload the current formulation before creating a new production batch.',
        code: 'formula_refresh_required',
      );
    }
  }

  Future<FeedFormula> getFormula(
    int feedId, {
    int? formulaId,
    FeedFormulaOption? expectedOption,
  }) async {
    try {
      return await apiClient.getValidated('/feed-formulas/$feedId', (data) {
        final formula = FeedFormula.fromJson(ApiResponse.readDataObject(data));
        if (formula.feedId != feedId ||
            formula.id <= 0 ||
            (expectedOption != null && formula.version == null) ||
            (formulaId != null && formula.id != formulaId) ||
            formula.items.isEmpty ||
            formula.items.any(
              (item) => item.rawMaterialId <= 0 || item.referenceKg <= 0,
            ) ||
            formula.items.map((item) => item.rawMaterialId).toSet().length !=
                formula.items.length) {
          throw ApiException.invalidResponse;
        }
        if (expectedOption != null && !formula.matchesOption(expectedOption)) {
          throw const ApiException(
            'A formulation changed during download. Refresh the production data again.',
            code: 'formula_changed',
          );
        }
        return formula;
      }, queryParameters: formulaId == null ? null : {'formula_id': formulaId});
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    } on FormatException {
      throw const ApiException(
        'The server returned an invalid feed formulation response.',
      );
    }
  }
}

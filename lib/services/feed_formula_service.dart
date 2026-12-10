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
        if (options.map((option) => option.id).toSet().length !=
            options.length) {
          throw ApiException.invalidResponse;
        }
        return options;
      });
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Future<FeedFormula> getFormula(int feedId, {int? formulaId}) async {
    try {
      return await apiClient.getValidated('/feed-formulas/$feedId', (data) {
        final formula = FeedFormula.fromJson(ApiResponse.readDataObject(data));
        if (formula.feedId != feedId ||
            (formulaId != null && formula.id != formulaId) ||
            formula.items.isEmpty ||
            formula.items.map((item) => item.rawMaterialId).toSet().length !=
                formula.items.length) {
          throw ApiException.invalidResponse;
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

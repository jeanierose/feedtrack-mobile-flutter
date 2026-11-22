import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../api/api_response.dart';
import '../models/feed_formula.dart';

class FeedFormulaService {
  final ApiClient apiClient;

  FeedFormulaService({ApiClient? apiClient})
    : apiClient = apiClient ?? ApiClient();

  Future<FeedFormula> getFormula(int feedId) async {
    try {
      final response = await apiClient.dio.get<Object?>(
        '/feed-formulas/$feedId',
      );
      return FeedFormula.fromJson(ApiResponse.readDataObject(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    } on FormatException {
      throw const ApiException(
        'The server returned an invalid feed formulation response.',
      );
    }
  }
}

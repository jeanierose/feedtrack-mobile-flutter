import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../api/api_response.dart';
import '../models/feed_product.dart';

class FeedService {
  final ApiClient apiClient;

  FeedService({ApiClient? apiClient}) : apiClient = apiClient ?? ApiClient();

  Future<List<FeedProduct>> getFeeds() async {
    try {
      final response = await apiClient.dio.get<Object?>('/feeds');
      return ApiResponse.readDataList(response.data)
          .map(FeedProduct.fromJson)
          .toList(growable: false);
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }
}

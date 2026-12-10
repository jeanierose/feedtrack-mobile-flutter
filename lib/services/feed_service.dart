import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../api/api_response.dart';
import '../models/feed_product.dart';
import '../models/sale_catalog_material.dart';
import '../offline/offline_reads.dart';

class FeedService {
  final ApiClient apiClient;

  FeedService({ApiClient? apiClient}) : apiClient = apiClient ?? ApiClient();

  Future<List<FeedProduct>> getFeeds() async {
    try {
      return await apiClient.getValidated(
        '/feeds',
        (data) => ApiResponse.decodeList(data, FeedProduct.fromJson),
      );
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Future<({List<FeedProduct> feeds, List<SaleCatalogMaterial> materials})>
  getCustomerCatalog() async {
    try {
      return await apiClient.getValidated('/customer/catalog', (data) {
        final catalog = ApiResponse.readDataObject(data);
        return (
          feeds: ApiResponse.decodeList(catalog['feeds'], FeedProduct.fromJson),
          materials: ApiResponse.decodeList(
            catalog['raw_materials'],
            SaleCatalogMaterial.fromJson,
          ),
        );
      });
    } on DioException catch (error) {
      final failure = ApiException.fromDio(error);
      if (!OfflineReads.liveOnly &&
          (failure.statusCode == 404 || failure.transportFailure)) {
        // An older server or pre-upgrade offline cache may only have feeds.
        return (feeds: await getFeeds(), materials: <SaleCatalogMaterial>[]);
      }
      throw failure;
    }
  }
}

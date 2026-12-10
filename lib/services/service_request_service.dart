import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../api/api_response.dart';
import '../models/customer_service_request.dart';

class ServiceRequestService {
  ServiceRequestService({ApiClient? apiClient})
    : apiClient = apiClient ?? ApiClient();

  final ApiClient apiClient;

  Future<List<CustomerServiceRequest>> history() async {
    try {
      return await apiClient.getValidated(
        '/service-requests',
        (data) => ApiResponse.decodeList(data, CustomerServiceRequest.fromJson),
      );
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Future<CustomerServiceRequest> submit(Map<String, Object?> data) async {
    try {
      final response = await apiClient.dio.post<Object?>(
        '/service-requests',
        data: data,
      );
      return ApiResponse.decode<CustomerServiceRequest>(
        () => CustomerServiceRequest.fromJson(
          ApiResponse.readDataObject(response.data),
        ),
      );
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }
}

import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../api/api_response.dart';
import '../models/sale_receipt.dart';
import '../models/sale_catalog_material.dart';
import '../models/transaction_requests.dart';

class SaleService {
  final ApiClient apiClient;

  SaleService({ApiClient? apiClient}) : apiClient = apiClient ?? ApiClient();

  Future<List<SaleReceipt>> getSales() async {
    try {
      return await apiClient.getValidated(
        '/sales',
        (data) => ApiResponse.decodeList(data, SaleReceipt.fromJson),
      );
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Future<SaleReceipt> getReceipt(int saleId) async {
    try {
      return await apiClient.getValidated('/sales/$saleId', (data) {
        final receipt = ApiResponse.decode(
          () => SaleReceipt.fromJson(ApiResponse.readDataObject(data)),
        );
        if (receipt.id != saleId) {
          throw const ApiException(
            'The receipt does not match the requested sale.',
          );
        }
        return receipt;
      });
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Future<int> createWalkInSale(CreateWalkInSaleRequest request) =>
      createWalkInSalePayload(request.toJson());

  Future<List<SaleCatalogMaterial>> getRawMaterialCatalog() async {
    try {
      return await apiClient.getValidated('/sales/catalog', (data) {
        final rows = ApiResponse.readDataObject(data)['raw_materials'];
        return ApiResponse.decodeList(rows, SaleCatalogMaterial.fromJson);
      });
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Future<SaleReceipt> getOrderReceipt(int orderId) async {
    try {
      final response = await apiClient.dio.get<Object?>(
        '/orders/$orderId/receipt',
      );
      final receipt = ApiResponse.decode(
        () => SaleReceipt.fromJson(ApiResponse.readDataObject(response.data)),
      );
      if (receipt.orderId != orderId || !receipt.receiptAvailable) {
        throw ApiException.invalidResponse;
      }
      return receipt;
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Future<Uint8List> downloadReceipt(int saleId) =>
      _downloadPdf('/sales/$saleId/receipt.pdf');

  Future<Uint8List> downloadOrderReceipt(int orderId) =>
      _downloadPdf('/orders/$orderId/receipt.pdf');

  Future<Uint8List> _downloadPdf(String path) async {
    try {
      final response = await apiClient.dio.get<List<int>>(
        path,
        options: Options(
          responseType: ResponseType.bytes,
          headers: {'Accept': 'application/pdf, application/json'},
        ),
      );
      final bytes = response.data;
      if (bytes == null ||
          response.headers.value('content-type')?.split(';').first !=
              'application/pdf' ||
          String.fromCharCodes(bytes.take(5)) != '%PDF-') {
        throw ApiException.invalidResponse;
      }
      return Uint8List.fromList(bytes);
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Future<int> createWalkInSalePayload(Map<String, Object?> payload) async {
    try {
      final response = await apiClient.dio.post<Object?>(
        '/sales',
        data: payload,
      );
      final data = ApiResponse.readDataObject(response.data);
      return _readInt(data['sale_id']);
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  int _readInt(Object? value) {
    if (value is int) {
      return value;
    }

    final parsed = int.tryParse(value?.toString() ?? '');
    if (parsed == null) {
      throw ApiException.invalidResponse;
    }

    return parsed;
  }
}

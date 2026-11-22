import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../config/app_config.dart';
import '../services/storage_service.dart';

class ApiClient {
  late final Dio dio;

  ApiClient({StorageService? storageService, VoidCallback? onUnauthorized}) {
    final tokenStorage = storageService ?? StorageService();

    dio = Dio(
      BaseOptions(
        baseUrl: AppConfig.apiBaseUrl,

        connectTimeout: const Duration(seconds: 15),

        receiveTimeout: const Duration(seconds: 15),

        sendTimeout: const Duration(seconds: 15),

        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
      ),
    );

    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final token = await tokenStorage.getToken();

          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }

          handler.next(options);
        },
        onError: (error, handler) async {
          if (error.response?.statusCode == 401) {
            await tokenStorage.clearAll();
            onUnauthorized?.call();
          }

          handler.next(error);
        },
      ),
    );
  }
}

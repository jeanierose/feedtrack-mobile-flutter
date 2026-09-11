import 'package:dio/dio.dart';

class ApiClient {
  static const String baseUrl = 'http://YOUR-LARAVEL-IP/api';

  late final Dio dio;

  ApiClient() {
    dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,

        connectTimeout: const Duration(
          seconds: 15,
        ),

        receiveTimeout: const Duration(
          seconds: 15,
        ),

        sendTimeout: const Duration(
          seconds: 15,
        ),

        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
      ),
    );
  }
}
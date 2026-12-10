import 'api_exception.dart';

class ApiResponse {
  static List<Map<String, dynamic>> readDataList(Object? payload) {
    if (payload is Map && payload['success'] == false) {
      throw ApiException.invalidResponse;
    }
    final rows = switch (payload) {
      List() => payload,
      Map() => payload['data'],
      _ => null,
    };

    if (rows is! List || rows.any((row) => row is! Map<String, dynamic>)) {
      throw ApiException.invalidResponse;
    }

    return rows.cast<Map<String, dynamic>>().toList(growable: false);
  }

  static Map<String, dynamic> readDataObject(Object? payload) {
    if (payload is Map<String, dynamic> && payload['success'] != false) {
      final data = payload.containsKey('data') ? payload['data'] : payload;
      if (data is Map<String, dynamic>) return data;
    }

    throw ApiException.invalidResponse;
  }

  static List<T> decodeList<T>(
    Object? payload,
    T Function(Map<String, dynamic>) parse,
  ) => decode(() => readDataList(payload).map(parse).toList(growable: false));

  static T decode<T>(T Function() parse) {
    try {
      return parse();
    } on FormatException {
      throw ApiException.invalidResponse;
    } on TypeError {
      throw ApiException.invalidResponse;
    }
  }
}

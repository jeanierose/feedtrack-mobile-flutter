class ApiResponse {
  static List<Map<String, dynamic>> readDataList(Object? payload) {
    final rows = switch (payload) {
      List() => payload,
      Map() => payload['data'],
      _ => null,
    };

    if (rows is! List) {
      return const [];
    }

    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  static Map<String, dynamic> readDataObject(Object? payload) {
    if (payload is Map && payload['data'] is Map) {
      return Map<String, dynamic>.from(payload['data'] as Map);
    }

    if (payload is Map) {
      return Map<String, dynamic>.from(payload);
    }

    return const {};
  }
}

class FeedProduct {
  final int id;
  final String name;
  final String? category;
  final String? density;
  final String? description;
  final double? price;
  final double? pricePerKg;
  final double? pricePerSack;
  final String? unit;
  final double? stockQuantity;

  const FeedProduct({
    required this.id,
    required this.name,
    this.category,
    this.density,
    this.description,
    this.price,
    this.pricePerKg,
    this.pricePerSack,
    this.unit,
    this.stockQuantity,
  });

  // A product is available only when its stock is verified
  // and greater than zero.
  bool get isAvailable => stockQuantity != null && stockQuantity! > 0;

  String? get saleUnit => switch (unit?.trim().toLowerCase()) {
    'kg' || 'kilogram' || 'kilograms' => 'kg',
    'sack' || 'sacks' => 'sack',
    _ => null,
  };

  factory FeedProduct.fromJson(Map<String, dynamic> json) {
    return FeedProduct(
      id: _readInt(json['id']),
      name:
          json['feed_name']?.toString() ??
          json['name']?.toString() ??
          'Feed product',
      category: json['category']?.toString(),
      density: json['density']?.toString(),
      description: json['description']?.toString(),
      price: _readDouble(json['price']),
      pricePerKg: _readDouble(json['price_per_kg']),
      pricePerSack: _readDouble(json['price_per_sack']),
      unit: json['unit']?.toString(),
      stockQuantity: _readDouble(
        json['stock_quantity'] ??
            json['available_stock'] ??
            json['available_quantity'],
      ),
    );
  }

  static int _readInt(Object? value) {
    if (value is int) return value;

    final parsed = int.tryParse(value?.toString() ?? '');

    if (parsed == null) {
      throw const FormatException('Invalid feed product ID.');
    }

    return parsed;
  }

  static double? _readDouble(Object? value) {
    if (value == null) return null;

    final parsed = double.tryParse(value.toString());
    if (parsed == null || !parsed.isFinite) {
      throw const FormatException('Invalid feed product decimal.');
    }
    return parsed;
  }
}

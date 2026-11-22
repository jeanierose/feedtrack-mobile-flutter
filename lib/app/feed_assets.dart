class FeedAssets {
  const FeedAssets._();

  static const String swineSack = 'assets/images/pigsack1.png';
  static const String chickenSack = 'assets/images/chickensack1.png';
  static const String cowsAndGoatsSack = 'assets/images/cowandgoatsack1.png';

  static const String swineAnimal = 'assets/images/pig.png';
  static const String chickenAnimal = 'assets/images/chicken.png';
  static const String cowsAndGoatsAnimal = 'assets/images/cowandgoat1.png';

  static String sackForCategory(Object? category) {
    return _forCategory(
      category,
      swine: swineSack,
      chicken: chickenSack,
      cowsAndGoats: cowsAndGoatsSack,
    );
  }

  static String animalForCategory(Object? category) {
    return _forCategory(
      category,
      swine: swineAnimal,
      chicken: chickenAnimal,
      cowsAndGoats: cowsAndGoatsAnimal,
    );
  }

  static String _forCategory(
    Object? category, {
    required String swine,
    required String chicken,
    required String cowsAndGoats,
  }) {
    final normalized = category?.toString().toLowerCase() ?? '';

    if (normalized.contains('swine') ||
        normalized.contains('hog') ||
        normalized.contains('pig')) {
      return swine;
    }

    if (normalized.contains('chicken') || normalized.contains('poultry')) {
      return chicken;
    }

    if (normalized.contains('cow') ||
        normalized.contains('goat') ||
        normalized.contains('cattle')) {
      return cowsAndGoats;
    }

    return chicken;
  }
}

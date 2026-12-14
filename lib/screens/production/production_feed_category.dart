import '../../app/feed_assets.dart';
import '../../models/feed_product.dart';

enum ProductionFeedCategory {
  chicken('Chicken', FeedAssets.chickenAnimal, FeedAssets.chickenSack),
  pig('Pig', FeedAssets.swineAnimal, FeedAssets.swineSack),
  cowGoats(
    'Cow & Goats',
    FeedAssets.cowsAndGoatsAnimal,
    FeedAssets.cowsAndGoatsSack,
  );

  const ProductionFeedCategory(this.label, this.animal, this.feed);
  final String label;
  final String animal;
  final String feed;

  bool includes(FeedProduct product) {
    final name = product.category?.toLowerCase() ?? '';
    return switch (this) {
      chicken => RegExp(r'chicken|poultry').hasMatch(name),
      pig => RegExp(r'pig|hog|swine').hasMatch(name),
      cowGoats => RegExp(r'cow|goat|cattle|ruminant').hasMatch(name),
    };
  }
}

import 'account_notifier.dart';

import '../api/api_exception.dart';
import '../models/feed_product.dart';
import '../models/load_status.dart';
import '../models/sale_catalog_material.dart';
import '../services/feed_service.dart';

class FeedProvider extends AccountNotifier {
  final FeedService feedService;
  final bool customerCatalog;

  FeedProvider({FeedService? feedService, this.customerCatalog = false})
    : feedService = feedService ?? FeedService();

  LoadStatus status = LoadStatus.initial;
  List<FeedProduct> feeds = [];
  List<SaleCatalogMaterial> rawMaterials = [];
  String? error;
  Future<void>? _loadFlight;

  Future<void> loadFeeds() =>
      _loadFlight ??= Future<void>.microtask(_loadFeeds)
          .whenComplete(() => _loadFlight = null);

  Future<void> reloadFeedsAfterAction() async {
    await _loadFlight;
    await loadFeeds();
  }

  Future<void> _loadFeeds() async {
    status = LoadStatus.loading;
    error = null;
    notifyListeners();

    try {
      if (customerCatalog) {
        final catalog = await feedService.getCustomerCatalog();
        feeds = catalog.feeds;
        rawMaterials = catalog.materials;
      } else {
        feeds = await feedService.getFeeds();
      }
      status = feeds.isEmpty && rawMaterials.isEmpty
          ? LoadStatus.empty
          : LoadStatus.success;
    } catch (exception) {
      feeds = [];
      rawMaterials = [];
      status = LoadStatus.error;
      error = _messageFor(exception);
    }

    notifyListeners();
  }

  String _messageFor(Object exception) {
    if (exception is ApiException) {
      return exception.message;
    }

    return exception.toString().replaceFirst('Exception: ', '');
  }
}

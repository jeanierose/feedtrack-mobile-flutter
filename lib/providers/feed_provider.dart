
import 'package:flutter/foundation.dart';

import '../api/api_exception.dart';
import '../models/feed_product.dart';
import '../models/load_status.dart';
import '../services/feed_service.dart';

class FeedProvider extends ChangeNotifier {
  final FeedService feedService;

  FeedProvider({FeedService? feedService})
      : feedService = feedService ?? FeedService();

  LoadStatus status = LoadStatus.initial;
  List<FeedProduct> feeds = [];
  String? error;

  Future<void> loadFeeds() async {
    status = LoadStatus.loading;
    error = null;
    notifyListeners();

    try {
      final result = await feedService.getFeeds();

      feeds = result;
      status = result.isEmpty
          ? LoadStatus.empty
          : LoadStatus.success;
    } catch (exception) {
      feeds = [];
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

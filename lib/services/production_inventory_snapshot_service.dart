import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../models/production_inventory_snapshot.dart';
import '../offline/offline_lock.dart'
    if (dart.library.js_interop) '../offline/offline_lock_web.dart';
import '../offline/offline_reads.dart';
import '../offline/production_inventory_snapshot_store.dart';

class ProductionInventorySnapshotService {
  ProductionInventorySnapshotService({required this.api, required this.store});

  final ApiClient api;
  final ProductionInventorySnapshotStore store;

  Future<void> download(
    ProductionInventoryAccount account, {
    required String token,
    required Iterable<String> batchIds,
    Iterable<String> legacyReceipts = const [],
  }) => withOfflineLock(
    '${account.scope}/production-inventory-download',
    () async {
      store.ensureCurrent(account);
      final requested = batchIds
          .toSet()
          .take(maxInventorySnapshotBatches)
          .toSet();
      try {
        final snapshot = await OfflineReads.live(
          () => api.getValidated(
            '/production-lifecycle/inventory-snapshot',
            (body) => ProductionInventorySnapshot.fromServer(
              body,
              scope: account.scope,
              userId: account.userId,
              downloadedAt: DateTime.now().toUtc(),
              legacyReceipts: legacyReceipts,
            ),
            queryParameters: {
              if (requested.isNotEmpty) 'batch_ids[]': requested.toList(),
            },
          ),
          token: token,
        );
        store.ensureCurrent(account);
        if (!setEquals(requested, snapshot.coveredBatches)) {
          throw const FormatException(
            'The inventory response covered a different set of batches.',
          );
        }
        await store.replace(account, snapshot);
      } on FormatException {
        await store.invalidate(account);
        throw ApiException.invalidResponse;
      } on DioException catch (failure) {
        final error = ApiException.fromDio(failure);
        if (identical(error, ApiException.invalidResponse)) {
          await store.invalidate(account);
        }
        throw error;
      }
    },
  );
}

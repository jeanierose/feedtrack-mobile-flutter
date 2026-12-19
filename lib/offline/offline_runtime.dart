import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/production_lifecycle_capabilities.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../models/user.dart';
import '../models/mobile_production_batch.dart';
import '../models/mobile_production_status.dart';
import '../models/provisional_inventory.dart';
import '../providers/auth_provider.dart';
import '../providers/mobile_production_provider.dart';
import '../providers/production_offline_provider.dart';
import '../providers/provisional_inventory_provider.dart';
import '../services/api_health_service.dart';
import '../services/auth_service.dart';
import '../services/mobile_production_lifecycle_service.dart';
import '../services/mobile_production_api_service.dart';
import '../services/mobile_production_conflict_review_service.dart';
import '../services/production_prefetch_service.dart';
import '../services/production_inventory_snapshot_service.dart';
import '../services/provisional_inventory_service.dart';
import 'offline_gateway.dart';
import 'mobile_production_store.dart';
import 'mobile_production_sync.dart';
import 'offline_reads.dart';
import 'offline_store.dart';
import 'offline_sync.dart';
import 'production_inventory_snapshot_store.dart';

class OfflineRuntime extends StatefulWidget {
  const OfflineRuntime({
    required this.child,
    required this.authService,
    required this.healthService,
    super.key,
  });

  final Widget child;
  final AuthService authService;
  final ApiHealthService healthService;

  @override
  State<OfflineRuntime> createState() => _OfflineRuntimeState();
}

class _OfflineRuntimeState extends State<OfflineRuntime>
    with WidgetsBindingObserver {
  late final AuthProvider _auth;
  late final OfflineSync _sync;
  late final OfflineGateway _backend;

  late final ProductionPrefetchService _productionPrefetch;
  late final ProductionOfflineProvider _productionOffline;
  late final MobileProductionProvider _mobileProduction;
  late final ProvisionalInventoryProvider _provisionalInventory;
  late final MobileProductionSync _lifecycleSync;
  late final MobileProductionApiService _lifecycleApi;
  late final MobileProductionConflictReviewService _conflictReview;
  List<MobileProductionBatch> _previousBatches = const [];
  List<OfflineOperation> _previousQueue = const [];

  late final StreamSubscription<List<ConnectivityResult>> _connectivity;

  final _network = Connectivity();

  @override
  void initState() {
    super.initState();

    _auth = context.read<AuthProvider>();

    final profile = widget.authService;
    final storage = profile.storageService;
    final health = widget.healthService;

    _backend = OfflineGateway(profile.apiClient);

    final reads = OfflineReads(OfflineStore.platform());
    final journal = MobileProductionStore(
      reads: reads,
      currentUser: () => _auth.user,
    );
    final snapshots = ProductionInventorySnapshotStore(reads);
    final provisional = ProvisionalInventoryService(
      journal: journal,
      snapshots: snapshots,
    );
    _provisionalInventory = ProvisionalInventoryProvider(
      inventory: provisional,
      snapshots: ProductionInventorySnapshotService(
        api: profile.apiClient,
        store: snapshots,
      ),
    );
    final productionLifecycle = MobileProductionLifecycleService(
      store: journal,
      provisionalInventory: provisional,
    );
    _mobileProduction = MobileProductionProvider(
      capabilities: ProductionLifecycleCapabilities.rollout,
      lifecycle: productionLifecycle,
      onRecorded: () => unawaited(_checkNewLifecycleRecord()),
    );
    _lifecycleApi = MobileProductionApiService(api: profile.apiClient);
    _conflictReview = MobileProductionConflictReviewService(
      store: journal,
      api: _lifecycleApi,
      authorize: (owner) => _sync.authorize(owner),
      online: () => mounted && _sync.connection == OfflineConnection.online,
    );
    _lifecycleSync = MobileProductionSync(
      journal: journal,
      api: _lifecycleApi,
      authorize: (owner) => _sync.authorize(owner),
      online: () => mounted && _sync.connection == OfflineConnection.online,
      refresh: _mobileProduction.refresh,
      reconcile: (owner, token, batches) =>
          _provisionalInventory.download(owner, token, priority: batches),
      needsReconciliation: () async {
        final account = snapshots.accountFor(_auth.user);
        if (account == null) return false;
        final operations = await journal.allOperations();
        if (!operations.any(
          (op) => op.syncStatus == MobileProductionOperationStatus.applied,
        )) {
          return false;
        }
        final projection = await provisional.recover(account);
        return operations.any(
          (op) =>
              op.syncStatus == MobileProductionOperationStatus.applied &&
              projection.operationEvidence[op.operationUuid] !=
                  InventoryInclusion.included,
        );
      },
    );

    _productionPrefetch = ProductionPrefetchService(
      apiClient: profile.apiClient,
      reads: reads,
    );

    _sync = OfflineSync(
      reads: reads,

      requireQueuedPreconditions: true,
      allowNewLegacyProduction:
          !ProductionLifecycleCapabilities.controlledRollout,

      productionHealth: health.check,

      currentToken: storage.getToken,

      reachable: () async {
        final result = await health.check();

        if (!result.isConnected && !result.isUnreachable) {
          throw ApiException(result.message);
        }

        return result.isConnected;
      },

      authorize: (owner) async {
        final token = await storage.getToken();

        if (token == null) {
          _auth.handleUnauthorized();
          return null;
        }

        try {
          final saved = await OfflineReads.live(
            () => profile.getCurrentUser(allowOffline: false),
            token: token,
          );

          if (saved?.id != owner.id || saved?.role != owner.role) {
            if (_auth.user == owner) {
              _auth.handleUnauthorized();
            }

            return null;
          }

          return token;
        } on ApiException catch (error) {
          if (error.statusCode == 403 && _auth.user == owner) {
            _auth.handleUnauthorized(error.message);
          }

          rethrow;
        }
      },

      send: _backend.send,

      refresh: _backend.refresh,

      onProductionRefresh: _requestProductionPrefetch,
      lifecycle: _lifecycleSync,
    );

    _productionOffline = ProductionOfflineProvider(
      prefetch: _productionPrefetch,
      authorize: _sync.authorize,
      onInventoryRefresh: (owner, token) async {
        if (!await _provisionalInventory.download(owner, token)) {
          throw const ApiException(
            'FeedTrack could not verify production inventory. Refresh and try again.',
          );
        }
      },
      onInventoryCleared: () => unawaited(_provisionalInventory.reload()),
    );

    ApiClient.offlineReads = reads;

    ApiClient.sessionExpired = _auth.handleUnauthorized;

    _auth.addListener(_accountChanged);
    _mobileProduction.addListener(_inventoryEvidenceChanged);
    _sync.addListener(_inventoryEvidenceChanged);
    _accountChanged();

    WidgetsBinding.instance.addObserver(this);

    _connectivity = _network.onConnectivityChanged.listen(
      (results) => unawaited(
        _sync.networkChanged(!results.contains(ConnectivityResult.none)),
      ),
      onError: (_) => unawaited(_sync.check()),
    );

    unawaited(_initialConnectivity());
  }

  Future<void> _initialConnectivity() async {
    try {
      final result = await _network.checkConnectivity();

      if (mounted) {
        await _sync.networkChanged(!result.contains(ConnectivityResult.none));
      }
    } catch (_) {
      if (mounted) {
        await _sync.check();
      }
    }
  }

  void _requestProductionPrefetch(User owner, bool force) {
    if (mounted && _sync.connection == OfflineConnection.online) {
      unawaited(_productionOffline.requestAutomatic(owner, force));
    }
  }

  Future<void> _checkNewLifecycleRecord() async {
    final generation = _sync.reads.generation;
    if (_sync.busy) await _sync.check();
    if (mounted && _sync.reads.generation == generation) await _sync.check();
  }

  void _accountChanged() {
    final owner = _auth.user;

    final scope = owner?.isApproved == true && owner?.isMobileRole == true
        ? OfflineReads.scopeFor(owner!)
        : null;

    if (scope == _sync.reads.scope) {
      return;
    }

    final selection = _sync.select(owner);

    final restoration = _productionOffline.select(owner);

    final productionSelection = _mobileProduction.select(owner);
    final inventorySelection = _provisionalInventory.select(owner);

    unawaited(
      Future.wait([
        selection,
        restoration,
        productionSelection,
        inventorySelection,
      ]).then((_) async {
        if (owner != null && mounted && _auth.user == owner) {
          await _sync.check();
        }
      }),
    );
  }

  void _inventoryEvidenceChanged() {
    final batches = _mobileProduction.batches;
    final queue = _sync.operations;
    if (identical(batches, _previousBatches) &&
        identical(queue, _previousQueue)) {
      return;
    }
    _previousBatches = batches;
    _previousQueue = queue;
    unawaited(_provisionalInventory.reload());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_initialConnectivity());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);

    _auth.removeListener(_accountChanged);
    _mobileProduction.removeListener(_inventoryEvidenceChanged);
    _sync.removeListener(_inventoryEvidenceChanged);

    unawaited(_connectivity.cancel());

    // Invalidate the selected account so that any
    // remaining download cannot continue normally.
    _sync.reads.select(null);

    ApiClient.offlineReads = null;

    ApiClient.sessionExpired = null;

    _mobileProduction.dispose();
    _lifecycleSync.dispose();
    _provisionalInventory.dispose();
    _productionOffline.dispose();
    _sync.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      Provider<OfflineGateway>.value(value: _backend),

      Provider<ProductionPrefetchService>.value(value: _productionPrefetch),
      Provider<MobileProductionApiService>.value(value: _lifecycleApi),

      Provider<MobileProductionConflictReviewService>.value(
        value: _conflictReview,
      ),

      ChangeNotifierProvider<OfflineSync>.value(value: _sync),
      ChangeNotifierProvider<ProductionOfflineProvider>.value(
        value: _productionOffline,
      ),
      ChangeNotifierProvider<MobileProductionProvider>.value(
        value: _mobileProduction,
      ),
      ChangeNotifierProvider<ProvisionalInventoryProvider>.value(
        value: _provisionalInventory,
      ),
    ],

    child: widget.child,
  );
}

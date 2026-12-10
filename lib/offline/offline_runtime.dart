import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../providers/auth_provider.dart';
import '../services/api_health_service.dart';
import '../services/auth_service.dart';
import 'offline_gateway.dart';
import 'offline_reads.dart';
import 'offline_store.dart';
import 'offline_sync.dart';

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
    _sync = OfflineSync(
      reads: reads,
      requireQueuedPreconditions: true,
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
            if (_auth.user == owner) _auth.handleUnauthorized();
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
    );
    ApiClient.offlineReads = reads;
    ApiClient.sessionExpired = _auth.handleUnauthorized;
    _auth.addListener(_accountChanged);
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
      if (mounted) await _sync.check();
    }
  }

  void _accountChanged() {
    final user = _auth.user;
    if (user != null && OfflineReads.scopeFor(user) == _sync.reads.scope) {
      return;
    }
    unawaited(
      _sync.select(user).then((_) {
        if (user != null && mounted && _auth.user == user) return _sync.check();
      }),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_initialConnectivity());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _auth.removeListener(_accountChanged);
    unawaited(_connectivity.cancel());
    ApiClient.offlineReads = null;
    ApiClient.sessionExpired = null;
    _sync.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      Provider<OfflineGateway>.value(value: _backend),
      ChangeNotifierProvider<OfflineSync>.value(value: _sync),
    ],
    child: widget.child,
  );
}

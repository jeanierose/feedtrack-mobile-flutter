import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:feedtrack_fluttermobile/api/api_client.dart';
import 'package:feedtrack_fluttermobile/api/api_exception.dart';
import 'package:feedtrack_fluttermobile/models/production_offline_readiness.dart';
import 'package:feedtrack_fluttermobile/models/user.dart';
import 'package:feedtrack_fluttermobile/offline/offline_reads.dart';
import 'package:feedtrack_fluttermobile/offline/offline_store.dart';
import 'package:feedtrack_fluttermobile/offline/offline_sync.dart';
import 'package:feedtrack_fluttermobile/offline/offline_widgets.dart';
import 'package:feedtrack_fluttermobile/providers/production_offline_provider.dart';
import 'package:feedtrack_fluttermobile/services/feed_formula_service.dart';
import 'package:feedtrack_fluttermobile/services/production_prefetch_service.dart';
import 'package:feedtrack_fluttermobile/widgets/production_offline_status_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'production_formulation_cache_test.dart'
    show
        FixtureProductionApi,
        FixtureProductionSession,
        MemoryOfflineStorage,
        productionStaff,
        replacement,
        revision,
        token;

const secondStaff = User(
  id: 2,
  firstName: 'Other',
  lastName: 'Staff',
  email: 'other@example.test',
  role: User.roleProductionStaff,
  status: User.statusApproved,
);
const cashier = User(
  id: 3,
  firstName: 'Fixture',
  lastName: 'Cashier',
  email: 'cashier@example.test',
  role: User.roleCashier,
  status: User.statusApproved,
);

void main() {
  late MemoryOfflineStorage storage;
  late OfflineReads reads;
  late ApiClient client;
  late FixtureProductionApi server;
  late ProductionOfflineProvider provider;
  late DateTime clock;
  final scope = OfflineReads.scopeFor(productionStaff);

  String key(String path, {Map<String, dynamic>? query}) => RequestOptions(
    baseUrl: client.dio.options.baseUrl,
    path: path,
    queryParameters: query,
  ).uri.toString();

  Future<void> select(User? user) {
    reads.select(user);
    return provider.select(user);
  }

  void bind() {
    reads = OfflineReads(OfflineStore(storage));
    ApiClient.offlineReads = reads;
    provider = ProductionOfflineProvider(
      prefetch: ProductionPrefetchService(apiClient: client, reads: reads),
      authorize: (_) async => token,
      now: () => clock,
    );
  }

  Future<void> restart() async {
    provider.dispose();
    bind();
    await select(productionStaff);
  }

  setUp(() async {
    clock = DateTime.utc(2026, 12, 13);
    storage = MemoryOfflineStorage();
    client = ApiClient(storageService: FixtureProductionSession());
    server = FixtureProductionApi();
    client.dio.httpClientAdapter = server;
    bind();
    await select(productionStaff);
  });

  tearDown(() {
    provider.dispose();
    ApiClient.offlineReads = null;
    client.dio.close();
  });

  test('readiness round-trips the complete verified manifest', () async {
    server.additionalUnavailableFeeds.add(23);
    await provider.refresh();
    final ready = provider.state!;
    final restored = ProductionOfflineReadiness.fromJson(
      (jsonDecode(jsonEncode(ready.toJson())) as Map).cast<String, Object?>(),
    )!;
    expect(restored.isReady, isTrue);
    expect(restored.toJson(), ready.toJson());
    expect(restored.formulations, {
      22: {7: revision},
      23: <int, String>{},
    });
    expect(restored.requiredSnapshots, [
      '/feeds',
      '/inventory',
      '/feed-formulas/22/options',
      '/feed-formulas/22',
      '/feed-formulas/22?formula_id=7',
      '/feed-formulas/23/options',
    ]);
    expect(
      () => restored.formulations[22]![7] = replacement,
      throwsUnsupportedError,
    );
    expect(restored.usableFeeds, 1);
    expect(restored.unavailableFeedIds, [23]);
    expect(restored.failedFeedIds, isEmpty);
    expect(restored.downloadedFormulations, 1);
  });

  test(
    'malformed and unsupported metadata restore as requiring refresh',
    () async {
      await provider.refresh();
      final good = provider.state!.toJson();
      for (final value in [
        {...good, 'version': 2},
        {...good, 'downloaded_formulations': '1'},
        {
          ...good,
          'formulations': {
            '22': {'7': 'obsolete'},
          },
        },
      ]) {
        expect(ProductionOfflineReadiness.fromJson(value), isNull);
        await reads.store.saveProductionReadiness(scope, value);
        await restart();
        expect(provider.state!.status, ProductionOfflineReadinessStatus.stale);
      }
    },
  );

  test(
    'ready metadata restores after recreation and remains account scoped',
    () async {
      await provider.refresh();
      final downloadedAt = provider.state!.lastSuccessfulDownload;
      expect(downloadedAt, isNotNull);
      final requests = server.requested.length;
      await restart();
      expect(provider.state!.isReady, isTrue);
      expect(provider.state!.lastSuccessfulDownload, downloadedAt);
      expect(server.requested, hasLength(requests));
      await reads.store.saveProductionReadiness(
        OfflineReads.scopeFor(secondStaff),
        provider.state!.toJson(),
      );
      await select(secondStaff);
      expect(provider.state!.isReady, isFalse);
      expect(provider.state!.lastSuccessfulDownload, isNull);
      await select(null);
      expect(provider.state, isNull);
    },
  );

  for (final path in [
    '/feeds',
    '/inventory',
    '/feed-formulas/22/options',
    '/feed-formulas/22',
  ]) {
    test('missing $path invalidates persisted ready state', () async {
      await provider.refresh();
      expect(provider.state!.isReady, isTrue);
      await storage.remove(OfflineTable.snapshots, scope, key(path));
      await restart();
      expect(provider.state!.status, ProductionOfflineReadinessStatus.stale);
      expect(await provider.verifyOfflineProduction(), isFalse);
    });
  }

  test(
    'a changed option with an unreadable replacement blocks restored readiness',
    () async {
      await provider.refresh();
      server.optionsRevision = replacement;
      server.unreachablePath = '/feed-formulas/22';
      await provider.refresh();
      expect(provider.state!.status, ProductionOfflineReadinessStatus.stale);
      await restart();
      expect(await provider.verifyOfflineProduction(), isFalse);
      final options = await FeedFormulaService(apiClient: client)
          .getOptions(22);
      expect(options.single.revision, replacement);
    },
  );

  test('failed option write leaves durable evidence that blocks old details after recreation', () async {
    await provider.refresh();
    final path = key('/feed-formulas/22/options');
    storage.droppedSnapshot = path;
    server.optionsRevision = replacement;
    final options = await FeedFormulaService(apiClient: client).getOptions(22);
    expect(options.single.revision, replacement);
    expect(provider.state!.isReady, isFalse);
    expect(await reads.store.readProductionAuthority(scope, path), isNotNull);
    await restart();
    reads.offline = true;
    server.unreachablePath = '/feed-formulas/22';
    await expectLater(
      FeedFormulaService(apiClient: client).getFormula(22, formulaId: 7),
      throwsA(isA<ApiException>()),
    );
    expect(await provider.verifyOfflineProduction(), isFalse);
    storage.droppedSnapshot = null;
    server.unreachablePath = null;
    server.detailRevision = replacement;
    await provider.refresh();
    expect(provider.state!.isReady, isTrue);
    expect(await reads.store.readProductionAuthority(scope, path), isNull);
  });

  test(
    'interrupted downloads persist a stale marker before the first request',
    () async {
      await provider.refresh();
      final began = Completer<void>();
      final release = Completer<void>();
      server.beforeFetch = (request) async {
        if (request.path == '/feeds') {
          began.complete();
          await release.future;
        }
      };
      final original = provider.refresh();
      await began.future;
      expect(
        provider.state!.status,
        ProductionOfflineReadinessStatus.downloading,
      );
      final marker = ProductionOfflineReadiness.fromJson(
        (await reads.store.readProductionReadiness(scope))!,
      );
      expect(marker!.status, ProductionOfflineReadinessStatus.stale);
      expect(marker.cacheVerified, isFalse);
      await restart();
      expect(provider.state!.status, ProductionOfflineReadinessStatus.stale);
      release.complete();
      await original;
      expect(provider.state!.isReady, isFalse);
    },
  );

  test(
    'inventory rejection and a failed formula write remain partial',
    () async {
      storage.droppedSnapshot = key(
        '/feed-formulas/22',
        query: {'formula_id': 7},
      );
      await provider.refresh();
      expect(provider.state!.status, ProductionOfflineReadinessStatus.partial);
      expect(provider.state!.failedFeedIds, [22]);
      expect(provider.state!.cacheVerified, isFalse);
      storage.droppedSnapshot = null;
      server.statusByPath['/inventory'] = 422;
      await provider.refresh();
      expect(provider.state!.status, ProductionOfflineReadinessStatus.partial);
      expect(provider.state!.inventoryDownloaded, isFalse);
      expect(provider.state!.downloadedFormulations, 1);
    },
  );

  test(
    'zero usable formulas is unavailable without download failures',
    () async {
      server.formulaUnavailable = true;
      await provider.refresh();
      expect(
        provider.state!.status,
        ProductionOfflineReadinessStatus.unavailable,
      );
      expect(provider.state!.unavailableFeedIds, [22]);
      expect(provider.state!.failedFeedIds, isEmpty);
      expect(await provider.verifyOfflineProduction(), isFalse);
    },
  );

  test('manual refresh and forced synchronization refresh bypass the routine throttle', () async {
    await provider.requestAutomatic(productionStaff, false);
    final first = server.requested.length;
    await provider.requestAutomatic(productionStaff, false);
    expect(server.requested, hasLength(first));
    await provider.refresh();
    expect(server.requested, hasLength(first * 2));
    await provider.requestAutomatic(productionStaff, true);
    expect(server.requested, hasLength(first * 3));
    clock = clock.add(const Duration(minutes: 5));
    await provider.requestAutomatic(productionStaff, false);
    expect(server.requested, hasLength(first * 4));
  });

  test('manual requests share one flight and late requests cannot publish for another account', () async {
    final started = Completer<void>();
    final release = Completer<void>();
    server.beforeFetch = (_) async {
      if (!started.isCompleted) {
        started.complete();
        await release.future;
      }
    };
    final first = provider.refresh();
    await started.future;
    expect(identical(provider.refresh(), first), isTrue);
    await select(secondStaff);
    release.complete();
    await first;
    expect(provider.state!.scope, OfflineReads.scopeFor(secondStaff));
    expect(
      provider.state!.status,
      ProductionOfflineReadinessStatus.notDownloaded,
    );
    expect(server.requested, hasLength(1));
    await provider.refresh();
    expect(provider.state!.isReady, isTrue);
  });

  test('transport interruption retains readiness when the verified manifest is still intact', () async {
    await provider.refresh();
    server.unreachablePath = '/feed-formulas/22/options';
    await provider.refresh();
    expect(provider.state!.isReady, isTrue);
    expect(provider.state!.failure, isNotNull);
    await restart();
    expect(provider.state!.isReady, isTrue);
  });

  test('confirmed production forces a new download inside the routine throttle window', () async {
    final scheduled = <Future<void>>[];
    final manager = OfflineSync(
      reads: reads,
      reachable: () async => true,
      authorize: (_) async => token,
      send: (_) async => const SyncReceipt(19),
      onProductionRefresh: (owner, force) {
        expect(force, isTrue);
        scheduled.add(provider.requestAutomatic(owner, force));
      },
    );
    addTearDown(manager.dispose);
    reads.select(null);
    await manager.select(productionStaff);
    await provider.select(productionStaff);
    await provider.requestAutomatic(productionStaff, false);
    final previousRequests = server.requested.length;
    final saved = await manager.submitProduction({
      'feed_id': 22,
      'formula_id': 7,
      'formula_version': revision,
      'submission_token': 'confirmed-production',
    });
    expect(saved.serverId, 19);
    expect(scheduled, hasLength(1));
    await scheduled.single;
    expect(server.requested, hasLength(previousRequests * 2));
    expect(provider.state!.isReady, isTrue);
  });

  test(
    'metadata failure stops the attempt before any snapshots can be replaced',
    () async {
      await provider.refresh();
      final initial = server.requested.length;
      storage.failWrites = true;
      await provider.refresh();
      expect(provider.state!.isReady, isFalse);
      expect(provider.state!.status, ProductionOfflineReadinessStatus.stale);
      expect(server.requested, hasLength(initial));
    },
  );

  test('snapshot clearing leaves queued production records and invalidates the active card', () async {
    await provider.refresh();
    const original = {
      'formula_version': 'legacy',
      'submission_token': 'original',
    };
    await reads.store.saveOperation(scope, 'draft', original);
    await reads.store.clearSnapshots(scope);
    expect(provider.state!.status, ProductionOfflineReadinessStatus.stale);
    expect(await reads.store.readProductionReadiness(scope), isNull);
    await restart();
    expect(await reads.store.operation(scope, 'draft'), original);
    expect(provider.state!.isReady, isFalse);
  });

  test('new offline drafts require a verified revision and existing drafts keep their keys', () async {
    final manager = OfflineSync(
      reads: reads,
      reachable: () async => false,
      authorize: (_) async => token,
      send: (_) async => const SyncReceipt(1),
    );
    addTearDown(manager.dispose);
    reads.select(null);
    await manager.select(productionStaff);
    await provider.select(productionStaff);
    final payload = {
      'feed_id': 22,
      'formula_id': 7,
      'formula_version': revision,
      'submission_token': 'fixture-001',
    };
    await expectLater(
      manager.submitProduction(payload),
      throwsA(isA<ApiException>()),
    );
    await provider.refresh();
    await expectLater(
      manager.submitProduction({...payload, 'formula_version': replacement}),
      throwsA(isA<ApiException>()),
    );
    final original = await manager.submitProduction(payload);
    await reads.store.clearSnapshots(scope);
    final retry = await manager.submitProduction(payload);
    expect(retry.id, original.id);
    expect(retry.payload, payload);
  });

  testWidgets('status card renders actual counts and offline copy at 320 px', (
    tester,
  ) async {
    await tester.runAsync(() async {
      server.additionalUnavailableFeeds.add(23);
      await provider.refresh();
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 660);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProductionOfflineStatusCard(provider: provider, offline: true),
        ),
      ),
    );
    expect(find.text('Ready for offline production'), findsOneWidget);
    expect(find.textContaining('1 of 2 feed products'), findsOneWidget);
    expect(
      find.textContaining('1 feed product without usable formulations'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Current stock availability will be verified'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Sync Center shows readiness only for eligible Production Staff',
    (tester) async {
      final manager = OfflineSync(
        reads: reads,
        reachable: () async => true,
        authorize: (_) async => token,
        send: (_) async => const SyncReceipt(1),
      );
      addTearDown(manager.dispose);
      await tester.runAsync(() async {
        reads.select(null);
        await manager.select(productionStaff);
        await provider.select(productionStaff);
        await provider.refresh();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider.value(
            value: provider,
            child: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showSyncCenter(context, manager),
                  child: const Text('Open center'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open center'));
      await tester.pumpAndSettle();
      expect(find.text('Production Offline Data'), findsOneWidget);
      expect(find.textContaining('0 pending'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await manager.select(cashier);
        await provider.select(cashier);
      });
      await tester.tap(find.text('Open center'));
      await tester.pumpAndSettle();
      expect(find.text('Production Offline Data'), findsNothing);
    },
  );
}

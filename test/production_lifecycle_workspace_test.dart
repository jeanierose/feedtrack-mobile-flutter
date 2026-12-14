import 'dart:async';

import 'package:feedtrack_fluttermobile/app/theme.dart';
import 'package:feedtrack_fluttermobile/models/load_status.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_batch.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_operation.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_status.dart';
import 'package:feedtrack_fluttermobile/providers/feed_provider.dart';
import 'package:feedtrack_fluttermobile/providers/mobile_production_provider.dart';
import 'package:feedtrack_fluttermobile/screens/production/production_lifecycle_workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'mobile_production_lifecycle_test.dart'
    show LifecycleFixture, journalTable, otherStaff;
import 'mobile_production_models_test.dart' show lifecycleUuid;
import 'mobile_production_provider_test.dart' show ProviderTestStorage;
import 'production_formulation_cache_test.dart' show productionStaff;

const readError =
    'FeedTrack could not open the local production journal on this device.';

void main() {
  late ProviderTestStorage storage;
  late LifecycleFixture fixture;
  late MobileProductionProvider provider;

  setUp(() async {
    storage = ProviderTestStorage();
    fixture = LifecycleFixture(storage);
    await fixture.cacheRecipe();
    provider = MobileProductionProvider(lifecycle: fixture.service);
  });

  tearDown(() => provider.dispose());

  Future<MobileProductionBatch> record(
    MobileProductionStatus status, {
    int grams = 500000,
  }) async {
    final service = fixture.service;
    final pending = await service.createProduction(
      fixture.request(grams: grams),
    );
    final id = pending.clientBatchUuid;
    if (status == MobileProductionStatus.pending) return pending;
    if (status == MobileProductionStatus.cancelled) {
      return service.cancelProduction(
        clientBatchUuid: id,
        reason: 'Schedule changed',
      );
    }
    final started = await service.startProduction(id);
    if (status == MobileProductionStatus.inProgress) return started;
    final finished = await service.finishProduction(id);
    if (status == MobileProductionStatus.awaitingResults) return finished;
    return service.completeProduction(
      clientBatchUuid: id,
      actualOutputGrams: 490125,
    );
  }

  Future<void> pumpWorkspace(
    WidgetTester tester, {
    double width = 390,
    double textScale = 1,
    bool includeProvider = true,
    FeedProvider? feeds,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final app = MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: const Scaffold(
        body: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: ProductionLifecycleWorkspace(),
        ),
      ),
    );
    await tester.pumpWidget(
      includeProvider
          ? ChangeNotifierProvider<MobileProductionProvider>.value(
              value: provider,
              child: feeds == null
                  ? app
                  : ChangeNotifierProvider<FeedProvider>.value(
                      value: feeds,
                      child: app,
                    ),
            )
          : app,
    );
  }

  Future<void> showJournal(WidgetTester tester) async {
    await provider.select(productionStaff);
    await pumpWorkspace(tester);
    await tester.pumpAndSettle();
  }

  testWidgets('workspace opens preparation with the standard recording gate', (
    tester,
  ) async {
    final feeds = FeedProvider()..status = LoadStatus.success;
    addTearDown(feeds.dispose);
    await provider.select(productionStaff);
    await pumpWorkspace(tester, feeds: feeds);
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(OutlinedButton, 'Create Production Batch'),
    );
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(AppBar, 'Create Production Batch'),
      findsOneWidget,
    );
    expect(find.textContaining('recording is not yet enabled'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Create Production Batch'),
          )
          .onPressed,
      isNull,
    );
    expect(await fixture.store.allOperations(), isEmpty);
  });

  testWidgets('a lifecycle card opens details for its own journal batch', (
    tester,
  ) async {
    final batch = await record(MobileProductionStatus.pending, grams: 420000);
    await showJournal(tester);
    final details = find.byTooltip('View lifecycle batch details');
    await tester.ensureVisible(details);
    await tester.pump();
    await tester.tap(details);
    await tester.pumpAndSettle();
    expect(find.text('Production Batch Details'), findsOneWidget);
    expect(find.textContaining(batch.clientBatchUuid), findsOneWidget);
    expect(find.text('420.000 kg'), findsOneWidget);
    expect(await fixture.store.allOperations(), hasLength(1));
  });

  void addDamagedRecord(String key, Map<String, Object?> value) {
    storage.rows[(journalTable, fixture.scope, key)] = value;
  }

  testWidgets('an empty journal renders the empty state', (tester) async {
    await showJournal(tester);
    expect(find.text('Production Lifecycle'), findsOneWidget);
    expect(find.text('No local production batches yet.'), findsOneWidget);
    expect(find.text('0 unconfirmed operations'), findsOneWidget);
  });

  testWidgets('a pending batch shows the recorded feed and quantities', (
    tester,
  ) async {
    await record(MobileProductionStatus.pending);
    await showJournal(tester);
    expect(find.text('Starter Feed'), findsOneWidget);
    expect(find.text('Planned production'), findsOneWidget);
    expect(find.text('500.000 kg'), findsOneWidget);
    expect(find.text('525.000 kg'), findsOneWidget);
    expect(find.text('Actual output'), findsNothing);
  });

  for (final (status, label) in [
    (MobileProductionStatus.inProgress, 'In Progress'),
    (MobileProductionStatus.awaitingResults, 'Awaiting Results'),
  ]) {
    testWidgets('a recorded $label batch has a matching lifecycle badge', (
      tester,
    ) async {
      await record(status);
      await showJournal(tester);
      expect(find.text(label), findsNWidgets(3)); // Metric, filter, and badge.
      expect(find.text('Local Only'), findsOneWidget);
      expect(find.text('Actual output'), findsNothing);
    });
  }

  testWidgets('a completed batch displays actual output to three decimals', (
    tester,
  ) async {
    await record(MobileProductionStatus.completed);
    await showJournal(tester);
    expect(find.text('Completed'), findsNWidgets(3));
    expect(find.text('Actual output'), findsOneWidget);
    expect(find.text('490.125 kg'), findsOneWidget);
  });

  testWidgets('the cancelled filter exposes the cancelled batch', (
    tester,
  ) async {
    await record(MobileProductionStatus.pending, grams: 100000);
    await record(MobileProductionStatus.cancelled, grams: 200000);
    await showJournal(tester);
    await tapVisible(tester, statusChip('Cancelled'));
    expect(provider.selectedStatus, MobileProductionStatus.cancelled);
    expect(find.text('200.000 kg'), findsOneWidget);
    expect(find.text('100.000 kg'), findsNothing);
    expect(find.text('Cancelled'), findsNWidgets(2));
  });

  testWidgets('a metric card selects the corresponding batch filter', (
    tester,
  ) async {
    await record(MobileProductionStatus.pending, grams: 100000);
    await record(MobileProductionStatus.inProgress, grams: 200000);
    await showJournal(tester);
    await tapVisible(
      tester,
      find
          .ancestor(
            of: find.byIcon(Icons.settings_outlined),
            matching: find.byType(InkWell),
          )
          .first,
    );
    expect(provider.selectedStatus, MobileProductionStatus.inProgress);
    expect(
      tester.widget<ChoiceChip>(statusChip('In Progress')).selected,
      isTrue,
    );
    expect(find.text('200.000 kg'), findsOneWidget);
    expect(find.text('100.000 kg'), findsNothing);
  });

  testWidgets('status chips update visible records and All restores them', (
    tester,
  ) async {
    await record(MobileProductionStatus.pending, grams: 100000);
    await record(MobileProductionStatus.awaitingResults, grams: 200000);
    await showJournal(tester);
    await tapVisible(tester, statusChip('Pending'));
    expect(find.text('100.000 kg'), findsOneWidget);
    expect(find.text('200.000 kg'), findsNothing);
    await tapVisible(tester, statusChip('Awaiting Results'));
    expect(find.text('100.000 kg'), findsNothing);
    expect(find.text('200.000 kg'), findsOneWidget);
    await tapVisible(tester, statusChip('All'));
    expect(find.text('Starter Feed'), findsNWidgets(2));
  });

  testWidgets('Show all batches clears an empty filter', (tester) async {
    await record(MobileProductionStatus.pending);
    await showJournal(tester);
    await tapVisible(tester, statusChip('Completed'));
    expect(find.text('No completed batches.'), findsOneWidget);
    await tapVisible(tester, find.text('Show all batches'));
    expect(provider.selectedStatus, isNull);
    expect(find.text('Starter Feed'), findsOneWidget);
  });

  testWidgets('refresh reads newly appended journal records', (tester) async {
    await showJournal(tester);
    await record(MobileProductionStatus.pending);
    expect(find.text('Starter Feed'), findsNothing);
    await tapVisible(tester, find.byTooltip('Refresh local production'));
    expect(find.text('Starter Feed'), findsOneWidget);
  });

  testWidgets('a delayed journal read shows loading and disables refresh', (
    tester,
  ) async {
    final release = Completer<void>();
    storage.beforeJournalRead = () => release.future;
    final selection = provider.select(productionStaff);
    await pumpWorkspace(tester);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is LinearProgressIndicator &&
            widget.semanticsLabel == 'Loading local production records',
      ),
      findsOneWidget,
    );
    final refresh = find.byWidgetPredicate(
      (widget) =>
          widget is IconButton && widget.tooltip == 'Refresh local production',
    );
    expect(tester.widget<IconButton>(refresh).onPressed, isNull);
    release.complete();
    await selection;
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('No local production batches yet.'), findsOneWidget);
  });

  testWidgets('an unreadable journal shows a controlled error', (tester) async {
    storage.failJournalReads = true;
    await showJournal(tester);
    expect(find.text(readError), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('No local production batches yet.'), findsNothing);
  });

  testWidgets('Retry recovers records after storage is available again', (
    tester,
  ) async {
    await record(MobileProductionStatus.pending);
    storage.failJournalReads = true;
    await showJournal(tester);
    storage.failJournalReads = false;
    await tapVisible(tester, find.text('Retry'));
    expect(find.text(readError), findsNothing);
    expect(find.text('Starter Feed'), findsOneWidget);
  });

  testWidgets(
    'refresh failure identifies previously displayed records as unverified',
    (tester) async {
      await record(MobileProductionStatus.pending);
      await showJournal(tester);
      storage.failJournalReads = true;
      await tapVisible(tester, find.byTooltip('Refresh local production'));
      expect(find.text(readError), findsOneWidget);
      expect(
        find.textContaining('Their current state could not be verified.'),
        findsOneWidget,
      );
      expect(find.text('Starter Feed'), findsOneWidget);
    },
  );

  testWidgets(
    'a damaged journal shows a recovery notice alongside healthy batches',
    (tester) async {
      await record(MobileProductionStatus.pending);
      addDamagedRecord('${lifecycleUuid(80)}/1', {'version': 1, 'payload': []});
      await showJournal(tester);
      expect(find.text('Production records require review'), findsOneWidget);
      expect(find.textContaining('1 local recovery issue'), findsOneWidget);
      expect(find.text('Starter Feed'), findsOneWidget);
    },
  );

  testWidgets(
    'expanding recovery details shows the specific reason and reference',
    (tester) async {
      final key = '${lifecycleUuid(81)}/1';
      addDamagedRecord(key, {'version': 3});
      await showJournal(tester);
      final details = find.textContaining('Unsupported record version');
      expect(details, findsNothing);
      await tapVisible(tester, find.text('Recovery details'));
      expect(
        find.text('Unsupported record version\nReference: $key'),
        findsOneWidget,
      );
      await tapVisible(tester, find.text('Recovery details'));
      expect(details, findsNothing);
    },
  );

  testWidgets('local completion stays distinct from server confirmation', (
    tester,
  ) async {
    await record(MobileProductionStatus.completed);
    await showJournal(tester);
    expect(find.text('Completed'), findsNWidgets(3));
    expect(find.text('Local Only'), findsOneWidget);
    expect(find.text('Server status: Not confirmed'), findsOneWidget);
    expect(find.text('Server Confirmed'), findsNothing);
  });

  testWidgets('unconfirmed operation counts exclude the acknowledged prefix', (
    tester,
  ) async {
    final batch = await record(MobileProductionStatus.inProgress);
    await record(MobileProductionStatus.cancelled, grams: 100000);
    final create = (await fixture.store.operationsForBatch(
      batch.clientBatchUuid,
    )).first;
    await fixture.store.updateOperationSyncState(
      create.withSyncState(
        MobileProductionDelivery(
          status: MobileProductionOperationStatus.applied,
          attempts: 1,
          serverResponse: {
            'data': {
              'production': {
                'id': 12,
                'batch_code': 'PR-12',
                'status': 'pending',
              },
            },
          },
        ),
      ),
    );
    await showJournal(tester);
    expect(find.text('3 unconfirmed operations'), findsOneWidget);
    expect(find.text('1 unconfirmed operation'), findsOneWidget);
    expect(find.text('2 unconfirmed operations'), findsOneWidget);
    expect(find.text('Partially Synced'), findsOneWidget);
  });

  testWidgets('the workspace stays hidden with an unavailable provider', (
    tester,
  ) async {
    await pumpWorkspace(tester);
    expect(find.text('Production Lifecycle'), findsNothing);
  });

  testWidgets('the workspace stays hidden when no provider is registered', (
    tester,
  ) async {
    await pumpWorkspace(tester, includeProvider: false);
    expect(find.text('Production Lifecycle'), findsNothing);
  });

  testWidgets(
    'account switching removes previous records before the new journal loads',
    (tester) async {
      await record(MobileProductionStatus.pending, grams: 100000);
      await showJournal(tester);
      await tapVisible(tester, statusChip('Pending'));
      fixture.select(otherStaff);
      await fixture.cacheRecipe();
      await record(MobileProductionStatus.pending, grams: 200000);
      final release = Completer<void>();
      storage.beforeJournalRead = () => release.future;
      final selection = provider.select(otherStaff);
      await tester.pump();
      expect(find.text('100.000 kg'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      release.complete();
      await selection;
      await tester.pumpAndSettle();
      expect(find.text('100.000 kg'), findsNothing);
      expect(find.text('200.000 kg'), findsOneWidget);
      expect(tester.widget<ChoiceChip>(statusChip('All')).selected, isTrue);
    },
  );

  testWidgets(
    'lifecycle pages reach older records and reset on filter changes',
    (tester) async {
      for (var index = 1; index <= 12; index++) {
        await record(MobileProductionStatus.pending, grams: index * 10000);
      }
      await record(MobileProductionStatus.completed);
      await showJournal(tester);
      final view = find.byTooltip('View lifecycle batch details');
      final next = find.widgetWithText(OutlinedButton, 'Next page');
      final previous = find.widgetWithText(OutlinedButton, 'Previous page');
      expect(find.text('Showing 1–10 of 13 batches'), findsOneWidget);
      expect(view, findsNWidgets(10));
      await tapVisible(tester, next);
      expect(find.text('Showing 11–13 of 13 batches'), findsOneWidget);
      expect(view, findsNWidgets(3));
      expect(tester.widget<OutlinedButton>(next).onPressed, isNull);
      await tapVisible(tester, previous);
      expect(view, findsNWidgets(10));
      await tapVisible(tester, next);
      await tapVisible(tester, statusChip('Pending'));
      expect(find.text('Showing 1–10 of 12 batches'), findsOneWidget);
      await tapVisible(tester, next);
      expect(find.text('Showing 11–12 of 12 batches'), findsOneWidget);
      expect(view, findsNWidgets(2));
      await tapVisible(tester, view.first);
      expect(find.text('Production Batch Details'), findsOneWidget);
    },
  );

  for (final (width, scale) in [
    (320.0, 1.0),
    (360.0, 1.0),
    (390.0, 1.0),
    (414.0, 1.0),
    (430.0, 1.0),
    (320.0, 2.0),
  ]) {
    testWidgets('workspace fits at ${width.toInt()} px with ${scale}x text', (
      tester,
    ) async {
      await record(MobileProductionStatus.completed);
      addDamagedRecord('${lifecycleUuid(81)}/1', {'version': 3});
      await provider.select(productionStaff);
      await pumpWorkspace(tester, width: width, textScale: scale);
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Recovery details'));
      await tester.ensureVisible(find.text('490.125 kg'));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(ProductionLifecycleWorkspace)).width,
        width - 32,
      );
      expect(find.text('Awaiting Results'), findsNWidgets(2));
      expect(find.text('490.125 kg').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

Finder statusChip(String label) => find.widgetWithText(ChoiceChip, label);

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

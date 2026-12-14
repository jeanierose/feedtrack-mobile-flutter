import 'dart:async';

import 'package:dio/dio.dart';
import 'package:feedtrack_fluttermobile/api/api_client.dart';
import 'package:feedtrack_fluttermobile/app/theme.dart';
import 'package:feedtrack_fluttermobile/models/feed_product.dart';
import 'package:feedtrack_fluttermobile/models/load_status.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_batch.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_status.dart';
import 'package:feedtrack_fluttermobile/models/production_lifecycle_capabilities.dart';
import 'package:feedtrack_fluttermobile/providers/feed_provider.dart';
import 'package:feedtrack_fluttermobile/providers/mobile_production_provider.dart';
import 'package:feedtrack_fluttermobile/screens/production/create_production_batch_form.dart';
import 'package:feedtrack_fluttermobile/screens/production/production_lifecycle_details.dart';
import 'package:feedtrack_fluttermobile/services/feed_formula_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'mobile_production_lifecycle_test.dart'
    show InterruptibleStorage, LifecycleFixture, otherStaff;
import 'mobile_production_models_test.dart' show lifecycleRevision;
import 'mobile_production_provider_test.dart' show fixtureCreation;
import 'production_formulation_cache_test.dart'
    show FixtureProductionSession, productionStaff;

Finder get submit =>
    find.widgetWithText(FilledButton, 'Create Production Batch');
Finder get quantity =>
    find.widgetWithText(TextField, 'Planned production quantity');
Finder get remarks => find.widgetWithText(TextField, 'Remarks (optional)');

class FormFixture {
  FormFixture({required bool enabled}) {
    local = LifecycleFixture(storage);
    production = MobileProductionProvider(
      lifecycle: local.service,
      capabilities: enabled
          ? fixtureCreation
          : const ProductionLifecycleCapabilities(),
    );
    ApiClient.offlineReads = local.reads;
    client.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) async {
          requests.add('${request.method} ${request.path}');
          await pause?.call(request);
          if (rejectRequests) {
            handler.reject(
              DioException(
                requestOptions: request,
                type: DioExceptionType.connectionError,
              ),
            );
            return;
          }
          final segments = request.path.split('/');
          if (request.method != 'GET' ||
              segments.length < 3 ||
              segments[1] != 'feed-formulas') {
            handler.reject(
              DioException(
                requestOptions: request,
                error: 'Unexpected fixture request',
              ),
            );
            return;
          }
          final feedId = int.parse(segments[2]);
          final formulaId = request.queryParameters['formula_id'] as int? ?? 7;
          final response = request.path.endsWith('/options')
              ? (options[feedId] ??
                    [
                      _option(
                        7,
                        feedId == 22 ? 'Starter reference' : 'Other reference',
                        revision,
                      ),
                    ])
              : {
                  ...LifecycleFixture.formulaData(
                    revision: revision,
                    hasStock: hasStock,
                  ),
                  'id': formulaId,
                  'feed_id': feedId,
                  'name': formulaId == 7
                      ? 'Starter reference'
                      : 'Alternate reference',
                  if (shortStock || revision != lifecycleRevision)
                    'items': [
                      {
                        'id': 1,
                        'raw_material_id': 3,
                        'material_name': 'Corn',
                        'quantity_kg': revision != lifecycleRevision
                            ? '90'
                            : '80',
                        'current_stock': shortStock ? '100' : '900',
                        'unit': 'kg',
                        'reorder_level': '0',
                        'reserved_stock': '10',
                      },
                      {
                        'id': 2,
                        'raw_material_id': 4,
                        'material_name': 'Bran',
                        'quantity_kg': '25',
                        'current_stock': '200',
                        'unit': 'kg',
                        'reorder_level': '0',
                        'reserved_stock': '5',
                      },
                    ],
                };
          handler.resolve(
            Response(
              requestOptions: request,
              statusCode: 200,
              data: {'data': response},
            ),
          );
        },
      ),
    );
  }

  final storage = InterruptibleStorage();
  final client = ApiClient(storageService: FixtureProductionSession());
  final requests = <String>[];
  final options = <int, List<Map<String, Object?>>>{};
  final feeds = FeedProvider()
    ..status = LoadStatus.success
    ..feeds = const [
      FeedProduct(
        id: 22,
        name: 'Starter Feed',
        category: 'Poultry',
        density: 'High Density',
      ),
      FeedProduct(
        id: 23,
        name: 'Layer Feed',
        category: 'Chicken',
        density: 'Low Density',
      ),
      FeedProduct(
        id: 25,
        name: 'Pig Grower',
        category: 'Swine',
        density: 'Low Density',
      ),
    ];
  late final LifecycleFixture local;
  late final MobileProductionProvider production;
  MobileProductionBatch? result;
  String revision = lifecycleRevision;
  bool hasStock = true;
  bool shortStock = false;
  bool rejectRequests = false;
  Future<void> Function(RequestOptions)? pause;

  static Map<String, Object?> _option(int id, String name, String revision) => {
    'id': id,
    'name': name,
    'version': 2,
    'base_quantity': '100.000',
    'formula_version': revision,
  };

  Future<void> open(
    WidgetTester tester, {
    double width = 390,
    double scale = 1,
    bool showDetailsAfterRecording = false,
  }) async {
    await local.cacheRecipe();
    local.reads.verifyOfflineProduction = (feed, formula, hash) async =>
        local.ready &&
        feed == 22 &&
        (formula == 7 || formula == 8) &&
        hash == revision;
    await production.select(productionStaff);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await Navigator.of(context)
                    .push<MobileProductionBatch>(
                      MaterialPageRoute(
                        builder: (_) => CreateProductionBatchForm(
                          production: production,
                          feeds: feeds,
                          formulas: FeedFormulaService(apiClient: client),
                          now: () => DateTime.utc(2026, 12, 12, 18),
                        ),
                      ),
                    );
                final recorded = result;
                if (!context.mounted ||
                    !showDetailsAfterRecording ||
                    recorded == null) {
                  return;
                }
                await Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => ProductionLifecycleDetails(
                      production: production,
                      clientBatchUuid: recorded.clientBatchUuid,
                    ),
                  ),
                );
              },
              child: const Text('Open preparation'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open preparation'));
    await tester.pumpAndSettle();
  }

  Future<void> choose(
    WidgetTester tester, {
    String product = 'Starter Feed',
  }) async {
    await select(tester, 'Feed category', 'Chicken');
    await select(tester, 'Feed product', product);
  }

  void close() {
    production.dispose();
    feeds.dispose();
    client.dio.close(force: true);
    ApiClient.offlineReads = null;
  }
}

Future<void> visibleTap(
  WidgetTester tester,
  Finder finder, {
  bool settle = true,
}) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  if (settle) await tester.pumpAndSettle();
}

Future<void> select(
  WidgetTester tester,
  String label,
  String value, {
  bool settle = true,
  bool openingSettles = true,
}) async {
  final dropdown = find
      .ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate(
          (widget) => widget is DropdownButtonFormField,
        ),
      )
      .first;
  await visibleTap(tester, dropdown, settle: openingSettles);
  if (!openingSettles) await tester.pump(const Duration(milliseconds: 350));
  await tester.tap(find.text(value).last);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 350));
  }
}

Future<void> enterQuantity(WidgetTester tester, String value) async {
  await tester.ensureVisible(quantity);
  await tester.enterText(quantity, value);
  await tester.pumpAndSettle();
}

void main() {
  FormFixture fixture({bool enabled = false}) {
    final value = FormFixture(enabled: enabled);
    addTearDown(value.close);
    return value;
  }

  testWidgets(
    'staff can prepare, start, finish and complete the same journal batch',
    (tester) async {
      final form = fixture(enabled: true);
      await form.open(tester, showDetailsAfterRecording: true);
      await form.choose(tester);
      await enterQuantity(tester, '500');
      expect(find.text('400.000 kg'), findsOneWidget);
      expect(find.text('525.000 kg'), findsOneWidget);
      await visibleTap(tester, submit);
      await visibleTap(tester, find.text('Record Pending Batch'));
      final id = form.result!.clientBatchUuid;
      final store = form.local.store;
      final saved = [(await store.operationsForBatch(id)).single];
      expect(find.text('Local · Pending'), findsOneWidget);

      Future<void> show(Finder finder) async {
        await tester.scrollUntilVisible(
          finder,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();
      }

      Future<void> action(String label) async {
        final button = find.widgetWithText(FilledButton, label);
        await show(button);
        await visibleTap(tester, button);
        await tester.tap(
          find.descendant(of: find.byType(AlertDialog), matching: button),
        );
        await tester.pumpAndSettle();
        saved.add((await store.operationsForBatch(id)).last);
      }

      await action('Start Production');
      expect(find.text('Local · In Progress'), findsOneWidget);
      await action('Finish Production');
      expect(find.text('Local · Awaiting Results'), findsOneWidget);
      final results = find.widgetWithText(FilledButton, 'Record Results');
      await show(results);
      await visibleTap(tester, results);
      final weight = find.widgetWithText(
        TextFormField,
        'Actual finished output (kg)',
      );
      await show(weight);
      await tester.enterText(weight, '490.125');
      await tester.pumpAndSettle();
      expect(find.text('34.875 kg'), findsOneWidget);
      expect(find.text('93.36%'), findsOneWidget);
      expect(find.text('40.125 kg'), findsOneWidget);
      final submitResult = find.widgetWithText(
        FilledButton,
        'Complete Production',
      );
      await show(submitResult);
      await visibleTap(tester, submitResult);
      await visibleTap(
        tester,
        find.widgetWithText(FilledButton, 'Record Completion'),
      );
      expect(find.text('Local · Completed'), findsOneWidget);
      saved.add(form.production.operationsForBatch(id).last);

      final recovery = LifecycleFixture(form.storage).store;
      final operations = await recovery.operationsForBatch(id);
      expect(operations.map((entry) => entry.sequenceNumber), [1, 2, 3, 4]);
      expect(operations.map((entry) => entry.action), [
        MobileProductionAction.create,
        MobileProductionAction.start,
        MobileProductionAction.finish,
        MobileProductionAction.complete,
      ]);
      for (final (index, operation) in saved.indexed) {
        expect(operations[index].sameRequest(operation), isTrue);
      }
      expect(operations.first.immutablePayload['target_quantity'], '500.000');
      expect(operations[1].immutablePayload, isEmpty);
      expect(operations[2].immutablePayload, isEmpty);
      expect(operations.last.immutablePayload['actual_output_kg'], '490.125');
      expect(
        operations.map((entry) => entry.operationUuid).toSet(),
        hasLength(4),
      );
      expect((await recovery.batch(id))?.actualOutputGrams, 490125);
      await show(find.text('Recorded output'));
      expect(find.text('34.875 kg'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Record Results'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'the normal form prepares a verified batch and communicates the rollout gate',
    (tester) async {
      final form = fixture();
      await form.open(tester);
      expect(find.text('Create Production Batch'), findsNWidgets(2));
      expect(
        find.textContaining('recording is not yet enabled'),
        findsOneWidget,
      );
      expect(find.textContaining('Dec 13'), findsOneWidget);
      await form.choose(tester);
      expect(find.textContaining('Starter reference · v2'), findsOneWidget);
      expect(find.text('Verified for offline production'), findsOneWidget);
      await enterQuantity(tester, '500');
      expect(find.text('525.000 kg'), findsOneWidget);
      expect(find.text('25.000 kg'), findsWidgets);
      expect(find.text('400.000 kg'), findsOneWidget);
      expect(find.text('125.000 kg'), findsOneWidget);
      expect(find.text('Actual output'), findsNothing);
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      expect(await form.local.store.allOperations(), isEmpty);
    },
  );

  testWidgets(
    'catalog category and density constrain products and clear out-of-scope recipes',
    (tester) async {
      final form = fixture();
      await form.open(tester);
      await select(tester, 'Feed category', 'Chicken');
      await select(tester, 'Feed density', 'High Density');
      await select(tester, 'Feed product', 'Starter Feed');
      expect(find.textContaining('Starter reference · v2'), findsOneWidget);
      await select(tester, 'Feed density', 'Low Density');
      expect(find.textContaining('Starter reference · v2'), findsNothing);
      await select(tester, 'Feed product', 'Layer Feed');
      expect(find.textContaining('Other reference · v2'), findsOneWidget);
      await select(tester, 'Feed category', 'Pig');
      expect(find.textContaining('Other reference · v2'), findsNothing);
      await select(tester, 'Feed product', 'Pig Grower');
      expect(find.text('Pig Grower'), findsOneWidget);
    },
  );

  testWidgets(
    'a feed with multiple usable recipes requires explicit selection',
    (tester) async {
      final form = fixture();
      form.options[22] = [
        FormFixture._option(7, 'Starter reference', lifecycleRevision),
        FormFixture._option(8, 'Alternate reference', lifecycleRevision),
      ];
      await form.open(tester);
      await form.choose(tester);
      expect(find.text('Verified for offline production'), findsNothing);
      await select(
        tester,
        'Usable formulation',
        'Alternate reference · v2 · 100.000 kg',
      );
      expect(find.text('Verified for offline production'), findsOneWidget);
    },
  );

  testWidgets('empty approved options prevent submission', (tester) async {
    final form = fixture(enabled: true);
    form.options[22] = [];
    await form.open(tester);
    await form.choose(tester);
    expect(
      find.text('No usable formulation is available for this feed.'),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
  });

  testWidgets(
    'a slower response for the old feed cannot replace the current options',
    (tester) async {
      final form = fixture();
      final release = Completer<void>();
      form.pause = (request) async {
        if (request.path == '/feed-formulas/22/options') await release.future;
      };
      await form.open(tester);
      await select(tester, 'Feed category', 'Chicken');
      await select(tester, 'Feed product', 'Starter Feed', settle: false);
      await select(tester, 'Feed product', 'Layer Feed', openingSettles: false);
      expect(find.textContaining('Other reference · v2'), findsOneWidget);
      release.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('Other reference · v2'), findsOneWidget);
      expect(find.textContaining('Starter reference · v2'), findsNothing);
    },
  );

  testWidgets(
    'offline verified recipes load from the real cache without HTTP or stock mutation',
    (tester) async {
      final form = fixture(enabled: true);
      await form.open(tester);
      form.local.reads.offline = true;
      form.rejectRequests = true;
      final inventory = await form.local.reads.store.snapshot(
        form.local.scope,
        form.local.key('/inventory'),
      );
      await form.choose(tester);
      await enterQuantity(tester, '500');
      await visibleTap(tester, submit);
      await visibleTap(tester, find.text('Record Pending Batch'));
      expect(form.result?.isPending, isTrue);
      expect(form.requests, isEmpty);
      expect(
        await form.local.reads.store.snapshot(
          form.local.scope,
          form.local.key('/inventory'),
        ),
        inventory,
      );
      expect(
        (await form.local.store.allOperations())
            .single
            .immutablePayload['target_quantity'],
        '500.000',
      );
    },
  );

  testWidgets('invalidated offline recipe evidence remains unavailable', (
    tester,
  ) async {
    final form = fixture(enabled: true);
    await form.open(tester);
    form.local.reads.offline = true;
    form.rejectRequests = true;
    await form.local.reads.remember(
      form.local.scope,
      form.local.key('/feed-formulas/22/options'),
      {
        'data': [FormFixture._option(7, 'Starter reference', 'b' * 64)],
      },
    );
    await form.choose(tester);
    expect(
      find.textContaining('has not been verified for offline production'),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
  });

  testWidgets(
    'sacks convert exactly and quantities with invalid precision or bounds cannot be recorded',
    (tester) async {
      final form = fixture(enabled: true);
      await form.open(tester);
      await form.choose(tester);
      await enterQuantity(tester, '500');
      await select(tester, 'Quantity unit', 'Sacks (50 kg)');
      expect(tester.widget<TextField>(quantity).controller!.text, '10.000');
      expect(find.text('525.000 kg'), findsOneWidget);
      await enterQuantity(tester, '1.125');
      await select(tester, 'Quantity unit', 'Kilograms');
      expect(tester.widget<TextField>(quantity).controller!.text, '56.250');
      for (final invalid in ['0', '-1', '1.0001', '100000000']) {
        await enterQuantity(tester, invalid);
        expect(
          find.textContaining('Enter a positive quantity'),
          findsOneWidget,
        );
        expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      }
      await enterQuantity(tester, '99999999.999');
      expect(find.textContaining('Enter a positive quantity'), findsNothing);
      expect(find.textContaining('cannot be scaled'), findsOneWidget);
      await enterQuantity(tester, '1.001');
      await select(tester, 'Quantity unit', 'Sacks (50 kg)');
      expect(
        find.textContaining('could not be converted exactly'),
        findsOneWidget,
      );
      expect(tester.widget<TextField>(quantity).controller!.text, isEmpty);
    },
  );

  for (final missing in [true, false]) {
    testWidgets(
      '${missing ? 'missing' : 'insufficient'} stock keeps the submit action disabled',
      (tester) async {
        final form = fixture(enabled: true);
        form.hasStock = !missing;
        form.shortStock = !missing;
        await form.open(tester);
        await form.choose(tester);
        await enterQuantity(tester, '500');
        expect(
          find.textContaining(
            missing ? 'Stock snapshot unverified' : 'Shortage 310.000 kg',
          ),
          findsWidgets,
        );
        expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      },
    );
  }

  testWidgets(
    'a stale form preserves the draft and explicit reload recalculates ingredients',
    (tester) async {
      final form = fixture(enabled: true);
      await form.open(tester);
      await form.choose(tester);
      await enterQuantity(tester, '500');
      await tester.ensureVisible(remarks);
      await tester.enterText(remarks, 'Retain this draft');
      await tester.pumpAndSettle();
      form.revision = 'b' * 64;
      await visibleTap(tester, submit);
      expect(
        find.textContaining('The selected formulation has changed'),
        findsOneWidget,
      );
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      expect(tester.widget<TextField>(quantity).controller!.text, '500');
      expect(
        tester.widget<TextField>(remarks).controller!.text,
        'Retain this draft',
      );
      expect(find.textContaining('Dec 13'), findsOneWidget);
      expect(await form.local.store.allOperations(), isEmpty);
      await visibleTap(tester, find.text('Reload Formulation'));
      expect(find.text('450.000 kg'), findsOneWidget);
      expect(find.text('575.000 kg'), findsOneWidget);
      expect(
        find.textContaining('The selected formulation has changed'),
        findsNothing,
      );
      expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
    },
  );

  testWidgets(
    'confirmation can be cancelled and valid business date and remarks are persisted',
    (tester) async {
      final form = fixture(enabled: true);
      await form.open(tester);
      await form.choose(tester);
      await enterQuantity(tester, '500');
      await tester.ensureVisible(remarks);
      await tester.enterText(remarks, 'a' * 2001);
      await tester.pumpAndSettle();
      expect(find.textContaining('2000 characters'), findsOneWidget);
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await tester.enterText(remarks, 'Account fixture remarks');
      await tester.pumpAndSettle();
      await visibleTap(tester, submit);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await form.local.store.allOperations(), isEmpty);
      await visibleTap(tester, submit);
      await visibleTap(tester, find.text('Record Pending Batch'));
      final recorded = (await form.local.store.allOperations()).single;
      expect(recorded.immutablePayload['batch_date'], '2026-12-13');
      expect(recorded.immutablePayload['remarks'], 'Account fixture remarks');
      expect(form.result?.formulatedInputGrams, 525000);
      expect(
        form.requests.every(
          (request) => request.startsWith('GET /feed-formulas/'),
        ),
        isTrue,
      );
      expect(
        (await LifecycleFixture(form.storage).store
                .batch(form.result!.clientBatchUuid))
            ?.isPending,
        isTrue,
      );
    },
  );

  testWidgets(
    'uncertain persistence freezes the submitted draft and recovers its original intent',
    (tester) async {
      final form = fixture(enabled: true);
      await form.open(tester);
      await form.choose(tester);
      await enterQuantity(tester, '500');
      form.storage.afterJournalWrite = () async =>
          throw StateError('Lost acknowledgment');
      await visibleTap(tester, submit);
      await visibleTap(tester, find.text('Record Pending Batch'));
      final original = (await form.local.store.allOperations()).single;
      expect(find.text('Check Local Journal'), findsOneWidget);
      expect(tester.widget<TextField>(quantity).enabled, isFalse);
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await visibleTap(tester, find.text('Check Local Journal'));
      expect(form.result?.clientBatchUuid, original.clientBatchUuid);
      expect(
        (await form.local.store.allOperations()).single.operationUuid,
        original.operationUuid,
      );
    },
  );

  testWidgets(
    'a second submit tap cannot start another write and account switch hides the old result',
    (tester) async {
      final form = fixture(enabled: true);
      await form.open(tester);
      await form.choose(tester);
      await enterQuantity(tester, '500');
      await tester.ensureVisible(submit);
      await tester.pump();
      await tester.tap(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      final began = Completer<void>();
      final release = Completer<void>();
      form.storage.beforeJournalWrite = () async {
        began.complete();
        await release.future;
      };
      await tester.tap(find.text('Record Pending Batch'));
      await tester.pump(const Duration(milliseconds: 350));
      await began.future;
      form.local.select(otherStaff);
      await form.production.select(otherStaff);
      release.complete();
      await tester.pumpAndSettle();
      expect(
        find.textContaining('unavailable for this account'),
        findsOneWidget,
      );
      expect(form.result, isNull);
      expect(await form.local.store.allOperations(), isEmpty);
      form.local.select(productionStaff);
      expect(await form.local.store.allOperations(), hasLength(1));
    },
  );

  for (final (width, scale) in [
    (320.0, 1.0),
    (360.0, 1.0),
    (390.0, 1.0),
    (320.0, 2.0),
  ]) {
    testWidgets(
      'preparation and preview fit ${width.toInt()} px at ${scale}x text',
      (tester) async {
        final form = fixture();
        await form.open(tester, width: width, scale: scale);
        await form.choose(tester);
        await enterQuantity(tester, '500');
        await tester.ensureVisible(find.text('Corn'));
        await tester.pumpAndSettle();
        expect(find.text('Corn').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

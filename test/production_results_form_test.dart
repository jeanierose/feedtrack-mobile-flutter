import 'package:feedtrack_fluttermobile/app/theme.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_batch.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_status.dart';
import 'package:feedtrack_fluttermobile/providers/mobile_production_provider.dart';
import 'package:feedtrack_fluttermobile/screens/production/production_lifecycle_details.dart';
import 'package:feedtrack_fluttermobile/screens/production/production_results_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'mobile_production_lifecycle_test.dart'
    show LifecycleFixture, otherStaff;
import 'mobile_production_provider_test.dart'
    show ProviderTestStorage, fixtureCreation, recordingError;
import 'production_formulation_cache_test.dart' show productionStaff;

final outputField = find.widgetWithText(
  TextFormField,
  'Actual finished output (kg)',
);
final remarksField = find.widgetWithText(
  TextFormField,
  'Completion remarks (optional)',
);
final submitButton = find.widgetWithText(FilledButton, 'Complete Production');
final confirmButton = find.widgetWithText(FilledButton, 'Record Completion');

Future<void> showField(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    180,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pump();
}

Future<void> tapField(WidgetTester tester, Finder finder) async {
  await showField(tester, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> enter(WidgetTester tester, Finder field, String value) async {
  await showField(tester, field);
  await tester.enterText(field, value);
  await tester.pumpAndSettle();
}

void main() {
  late ProviderTestStorage storage;
  late LifecycleFixture fixture;
  late MobileProductionBatch awaiting;

  setUp(() async {
    storage = ProviderTestStorage();
    fixture = LifecycleFixture(storage);
    await fixture.cacheRecipe();
    final created = await fixture.service.createProduction(fixture.request());
    await fixture.service.startProduction(created.clientBatchUuid);
    awaiting = await fixture.service.finishProduction(created.clientBatchUuid);
  });

  Future<MobileProductionProvider> open(
    WidgetTester tester, {
    bool enabled = true,
    double width = 390,
    double scale = 1,
  }) async {
    final production = enabled
        ? MobileProductionProvider(
            lifecycle: fixture.service,
            capabilities: fixtureCreation,
          )
        : MobileProductionProvider(lifecycle: fixture.service);
    addTearDown(production.dispose);
    await production.select(productionStaff);
    await tester.binding.setSurfaceSize(Size(width, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: ProductionLifecycleDetails(
          production: production,
          clientBatchUuid: awaiting.clientBatchUuid,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tapField(tester, find.widgetWithText(FilledButton, 'Record Results'));
    expect(find.byType(ProductionResultsForm), findsOneWidget);
    return production;
  }

  testWidgets(
    'standard app opens a read-only preparation form with the saved batch',
    (tester) async {
      final production = await open(tester, enabled: false);
      expect(find.text('Starter Feed'), findsOneWidget);
      expect(find.textContaining(awaiting.clientBatchUuid), findsOneWidget);
      expect(find.textContaining('Version 2'), findsOneWidget);
      expect(find.text('500.000 kg'), findsOneWidget);
      expect(find.text('525.000 kg'), findsOneWidget);
      expect(find.text('Started on device'), findsOneWidget);
      expect(find.text('Finished on device'), findsOneWidget);
      await enter(tester, outputField, '490.125');
      await showField(tester, submitButton);
      expect(tester.widget<FilledButton>(submitButton).onPressed, isNull);
      expect(
        find.textContaining('after inventory protection and synchronization'),
        findsOneWidget,
      );
      await expectLater(
        production.completeProduction(
          clientBatchUuid: awaiting.clientBatchUuid,
          actualOutputGrams: 490125,
        ),
        recordingError('lifecycle_creation_disabled'),
      );
    },
  );

  testWidgets(
    'output uses exact decimals, rejects invalid entries, and distinguishes zero from empty',
    (tester) async {
      await open(tester, width: 320, scale: 2);
      await showField(tester, outputField);
      expect(find.textContaining('preview the result'), findsOneWidget);
      for (final value in ['-1', '1.0001', '100000000.000', '525.001', '']) {
        await enter(tester, outputField, value);
        expect(tester.widget<FilledButton>(submitButton).onPressed, isNull);
        expect(find.text('Production difference'), findsNothing);
      }
      await enter(tester, outputField, '0');
      expect(find.text('0.00%'), findsOneWidget);
      expect(find.text('0.000 kg'), findsNWidgets(2));
      expect(find.text('525.000 kg'), findsWidgets);
      expect(tester.widget<FilledButton>(submitButton).onPressed, isNotNull);
      await enter(tester, outputField, '490.125');
      expect(find.text('34.875 kg'), findsOneWidget);
      expect(find.text('93.36%'), findsOneWidget);
      expect(find.text('9'), findsOneWidget);
      expect(find.text('40.125 kg'), findsOneWidget);
      await enter(
        tester,
        remarksField,
        'x' * (maxMobileProductionTextLength + 1),
      );
      expect(find.textContaining('2000 characters'), findsOneWidget);
      expect(tester.widget<FilledButton>(submitButton).onPressed, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'completion saves sequence four and returns to the same batch details',
    (tester) async {
      final production = await open(tester);
      final id = awaiting.clientBatchUuid;
      final original = await fixture.store.operationsForBatch(id);
      final inventory = await fixture.reads.store.snapshot(
        fixture.scope,
        fixture.key('/inventory'),
      );
      await enter(tester, outputField, '490.125');
      await enter(tester, remarksField, 'Production completed.');
      await tapField(tester, submitButton);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(await fixture.store.operationsForBatch(id), hasLength(3));
      await tapField(tester, submitButton);
      await tester.tap(confirmButton);
      await tester.pumpAndSettle();
      expect(find.byType(ProductionResultsForm), findsNothing);
      expect(find.text('Local · Completed'), findsOneWidget);
      expect(production.findBatch(id)?.actualOutputGrams, 490125);
      final operations = await fixture.store.operationsForBatch(id);
      expect(operations.map((op) => op.sequenceNumber), [1, 2, 3, 4]);
      for (final (index, operation) in original.indexed) {
        expect(operations[index].sameRequest(operation), isTrue);
      }
      expect(operations.last.action, MobileProductionAction.complete);
      expect(operations.last.immutablePayload, {
        'actual_output_kg': '490.125',
        'remarks': 'Production completed.',
      });
      final after = await fixture.reads.store.snapshot(
        fixture.scope,
        fixture.key('/inventory'),
      );
      expect(after?.data, inventory?.data);
      await expectLater(
        production.completeProduction(
          clientBatchUuid: id,
          actualOutputGrams: 0,
        ),
        recordingError('invalid_transition'),
      );
      expect(await fixture.store.operationsForBatch(id), hasLength(4));
    },
  );

  testWidgets(
    'an uncertain zero-output completion freezes the draft and reloads the saved result',
    (tester) async {
      final production = await open(tester);
      final id = awaiting.clientBatchUuid;
      storage.afterJournalWrite = () async =>
          throw StateError('Lost acknowledgment');
      await enter(tester, outputField, '0');
      await tapField(tester, submitButton);
      await tester.tap(confirmButton);
      await tester.pumpAndSettle();
      expect(production.hasUnconfirmedBatch(id), isTrue);
      await showField(tester, outputField);
      final output = tester.widget<TextFormField>(outputField);
      expect(output.controller!.text, '0');
      expect(output.enabled, isFalse);
      final original = (await fixture.store.operationsForBatch(id)).last;
      await tester.tap(find.byTooltip('Refresh local batch'));
      await tester.pumpAndSettle();
      await showField(tester, find.text('Recorded result'));
      expect(
        find.text('This batch already has a recorded result.'),
        findsOneWidget,
      );
      expect(find.text('0.00%'), findsOneWidget);
      expect(submitButton, findsNothing);
      expect(
        (await fixture.store.operationsForBatch(id)).last.sameRequest(original),
        isTrue,
      );
    },
  );

  testWidgets(
    'a stale draft yields to an existing result and old-account data is hidden',
    (tester) async {
      final production = await open(tester);
      final id = awaiting.clientBatchUuid;
      await enter(tester, outputField, '490.125');
      await fixture.service.completeProduction(
        clientBatchUuid: id,
        actualOutputGrams: 487000,
      );
      await tapField(tester, submitButton);
      await showField(tester, find.text('Recorded result'));
      expect(find.text('487.000 kg'), findsOneWidget);
      expect(confirmButton, findsNothing);
      expect(await fixture.store.operationsForBatch(id), hasLength(4));
      fixture.select(otherStaff);
      await production.select(otherStaff);
      await tester.pumpAndSettle();
      expect(
        find.text('Batch details are unavailable for this account.'),
        findsOneWidget,
      );
      expect(find.text('487.000 kg'), findsNothing);
    },
  );
}

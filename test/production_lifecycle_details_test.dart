import 'dart:async';

import 'package:feedtrack_fluttermobile/app/theme.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_batch.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_operation.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_requests.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_status.dart';
import 'package:feedtrack_fluttermobile/providers/mobile_production_provider.dart';
import 'package:feedtrack_fluttermobile/screens/production/production_lifecycle_details.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'mobile_production_lifecycle_test.dart'
    show LifecycleFixture, journalTable, otherStaff;
import 'mobile_production_provider_test.dart'
    show ProviderTestStorage, fixtureCreation, recordingError;
import 'production_formulation_cache_test.dart' show productionStaff;

void main() {
  late ProviderTestStorage storage;
  late LifecycleFixture fixture;
  late MobileProductionBatch pending;

  setUp(() async {
    storage = ProviderTestStorage();
    fixture = LifecycleFixture(storage);
    await fixture.cacheRecipe();
    final request = fixture.request();
    pending = await fixture.service.createProduction(
      MobileProductionCreateRequest(
        intent: request.intent,
        feed: request.feed,
        formula: request.formula,
        batchDate: request.batchDate,
        plannedQuantityGrams: request.plannedQuantityGrams,
        remarks: 'Original shift notes',
      ),
    );
  });

  Future<MobileProductionProvider> chooseProvider({
    bool enabled = false,
  }) async {
    final production = enabled
        ? MobileProductionProvider(
            lifecycle: fixture.service,
            capabilities: fixtureCreation,
          )
        : MobileProductionProvider(lifecycle: fixture.service);
    addTearDown(production.dispose);
    await production.select(productionStaff);
    return production;
  }

  Future<void> open(
    WidgetTester tester,
    MobileProductionProvider production,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: ProductionLifecycleDetails(
          production: production,
          clientBatchUuid: pending.clientBatchUuid,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  final startButton = find.widgetWithText(FilledButton, 'Start Production');
  final cancelButton = find.widgetWithText(OutlinedButton, 'Cancel Batch');
  final confirmCancellation = find.widgetWithText(
    FilledButton,
    'Confirm Cancellation',
  );

  Future<void> acknowledge(String id, int count) async {
    final operations = await fixture.store.operationsForBatch(id);
    for (final operation in operations.take(count)) {
      await fixture.store.updateOperationSyncState(
        operation.withSyncState(
          MobileProductionDelivery(
            status: MobileProductionOperationStatus.applied,
            attempts: 1,
            serverAppliedAt: operation.deviceRecordedAt,
            serverResponse: {
              'data': {
                'production': {
                  'id': 12,
                  'batch_code': 'PR-12',
                  'status': operation.action.resultStatus.apiValue,
                  if (operation.action == MobileProductionAction.cancel)
                    'cancelled_at': operation.deviceRecordedAt
                        .toIso8601String(),
                },
              },
            },
          ),
        ),
      );
    }
  }

  testWidgets(
    'details show saved requirements and disable normal app mutations',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final production = await chooseProvider();
      await fixture.cacheRecipe(revision: 'b' * 64);
      await open(tester, production);
      expect(find.text('Local Only'), findsOneWidget);
      expect(find.text('Server status is unconfirmed'), findsOneWidget);
      await tester.scrollUntilVisible(
        startButton,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.widget<FilledButton>(startButton).onPressed, isNull);
      expect(tester.widget<OutlinedButton>(cancelButton).onPressed, isNull);
      await tester.scrollUntilVisible(
        find.text('Corn'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Starter reference'), findsOneWidget);
      expect(find.text('Version 2'), findsOneWidget);
      expect(find.text('400.000 kg'), findsOneWidget);
      expect(find.text('125.000 kg'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(await fixture.store.allOperations(), hasLength(1));
      await expectLater(
        production.startPendingBatch(pending.clientBatchUuid),
        recordingError('lifecycle_creation_disabled'),
      );
      await expectLater(
        production.cancelPendingBatch(pending.clientBatchUuid, 'Test'),
        recordingError('lifecycle_creation_disabled'),
      );
    },
  );

  testWidgets(
    'starting requires confirmation and records a single local transition',
    (tester) async {
      final production = await chooseProvider(enabled: true);
      await open(tester, production);
      await tapVisible(tester, startButton);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(await fixture.store.allOperations(), hasLength(1));
      await tapVisible(tester, startButton);
      final confirm = find.descendant(
        of: find.byType(AlertDialog),
        matching: startButton,
      );
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      final persisted = await fixture.store.batch(pending.clientBatchUuid);
      expect(persisted?.isInProgress, isTrue);
      expect(persisted?.serverStatus, isNull);
      expect(persisted?.localStartedAt, isNotNull);
      expect(find.text('Local · In Progress'), findsOneWidget);
      expect(startButton, findsNothing);
      expect(cancelButton, findsNothing);
      await expectLater(
        production.cancelPendingBatch(pending.clientBatchUuid, 'Test'),
        recordingError('invalid_transition'),
      );
      expect(await fixture.store.allOperations(), hasLength(2));
    },
  );

  testWidgets(
    'cancellation validates the supported reason and preserves evidence',
    (tester) async {
      final production = await chooseProvider(enabled: true);
      await open(tester, production);
      await tapVisible(tester, cancelButton);
      await tester.enterText(find.byType(TextField), '   ');
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilledButton>(confirmCancellation).onPressed,
        isNull,
      );
      await tester.enterText(
        find.byType(TextField),
        'x' * (maxMobileProductionTextLength + 1),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilledButton>(confirmCancellation).onPressed,
        isNull,
      );
      await tester.enterText(
        find.byType(TextField),
        '  Staff schedule changed  ',
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(confirmCancellation);
      await tester.tap(confirmCancellation);
      await tester.pumpAndSettle();
      final persisted = await fixture.store.batch(pending.clientBatchUuid);
      expect(persisted?.isCancelled, isTrue);
      expect(persisted?.cancellationReason, 'Staff schedule changed');
      expect(persisted?.localCancelledAt, isNotNull);
      expect(
        persisted?.formulationSnapshot.toJson(),
        pending.formulationSnapshot.toJson(),
      );
      expect(
        (await fixture.store.allOperations()).last.action,
        MobileProductionAction.cancel,
      );
      expect(find.text('Local · Cancelled'), findsOneWidget);
      expect(startButton, findsNothing);
    },
  );

  testWidgets(
    'an unacknowledged transition stays blocked until a journal refresh',
    (tester) async {
      final production = await chooseProvider(enabled: true);
      await open(tester, production);
      storage.afterJournalWrite = () async =>
          throw StateError('Lost acknowledgment');
      await tapVisible(tester, startButton);
      await tester.tap(
        find.descendant(of: find.byType(AlertDialog), matching: startButton),
      );
      await tester.pumpAndSettle();
      expect(production.mutationErrorCode, 'recording_unconfirmed');
      await tester.scrollUntilVisible(
        startButton,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.widget<FilledButton>(startButton).onPressed, isNull);
      await tester.tap(find.byTooltip('Refresh local batch'));
      await tester.pumpAndSettle();
      expect(find.text('Local · In Progress'), findsOneWidget);
      expect(await fixture.store.allOperations(), hasLength(2));
    },
  );

  test(
    'a refresh started before recording cannot resolve its uncertain result',
    () async {
      final production = await chooseProvider(enabled: true);
      final id = pending.clientBatchUuid;
      final readStarted = Completer<void>();
      final releaseRead = Completer<void>();
      storage.beforeJournalRead = () async {
        if (readStarted.isCompleted) return;
        readStarted.complete();
        await releaseRead.future;
      };
      final delayed = production.refresh();
      await readStarted.future;
      storage.afterJournalWrite = () async =>
          throw StateError('Lost acknowledgment');
      await expectLater(
        production.startPendingBatch(id),
        recordingError('recording_unconfirmed'),
      );
      releaseRead.complete();
      await delayed;
      expect(production.hasUnconfirmedBatch(id), isTrue);
      expect(
        production.canRecordAction(id, MobileProductionAction.start),
        isFalse,
      );
      await production.refresh();
      expect(production.hasUnconfirmedBatch(id), isFalse);
      expect(production.findBatch(id)?.isInProgress, isTrue);
      expect(await fixture.store.allOperations(), hasLength(2));
    },
  );

  testWidgets(
    'account changes clear details and cannot confirm the old batch',
    (tester) async {
      final production = await chooseProvider(enabled: true);
      await open(tester, production);
      await tapVisible(tester, startButton);
      fixture.select(otherStaff);
      await production.select(otherStaff);
      await tester.tap(
        find.descendant(of: find.byType(AlertDialog), matching: startButton),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Batch details are unavailable for this account.'),
        findsOneWidget,
      );
      expect(find.text('Starter Feed'), findsNothing);
      expect(await fixture.store.allOperations(), isEmpty);
      fixture.select(productionStaff);
      expect(await fixture.store.allOperations(), hasLength(1));
    },
  );

  testWidgets(
    'Finish is gated and an In Progress batch shows saved start evidence',
    (tester) async {
      final id = pending.clientBatchUuid;
      await fixture.service.startProduction(id);
      final production = await chooseProvider();
      await open(tester, production);
      final finish = find.widgetWithText(FilledButton, 'Finish Production');
      await tester.scrollUntilVisible(
        finish,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.widget<FilledButton>(finish).onPressed, isNull);
      expect(
        find.textContaining('Central inventory effects are not yet confirmed'),
        findsOneWidget,
      );
      expect(startButton, findsNothing);
      expect(cancelButton, findsNothing);
      expect(find.text('Record Results'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Started on device'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Started on device'), findsOneWidget);
      await expectLater(
        production.finishProduction(id),
        recordingError('lifecycle_creation_disabled'),
      );
      expect(await fixture.store.allOperations(), hasLength(2));
    },
  );

  testWidgets(
    'Finish requires confirmation and appends the empty sequence-three payload',
    (tester) async {
      final id = pending.clientBatchUuid;
      final started = await fixture.service.startProduction(id);
      final production = await chooseProvider(enabled: true);
      await open(tester, production);
      final finish = find.widgetWithText(FilledButton, 'Finish Production');
      await tapVisible(tester, finish);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(await fixture.store.allOperations(), hasLength(2));
      await tapVisible(tester, finish);
      await tester.tap(
        find.descendant(of: find.byType(AlertDialog), matching: finish),
      );
      await tester.pumpAndSettle();
      final finished = production.findBatch(id)!;
      expect(finished.isAwaitingResults, isTrue);
      expect(finished.localStartedAt, started.localStartedAt);
      expect(finished.localFinishedAt, isNotNull);
      expect(finished.actualOutputGrams, isNull);
      final last = (await fixture.store.allOperations()).last;
      expect(last.action, MobileProductionAction.finish);
      expect(last.sequenceNumber, 3);
      expect(last.immutablePayload, isEmpty);
      expect(last.deviceRecordedAt, finished.localFinishedAt);
      expect(find.text('Local · Awaiting Results'), findsOneWidget);
      await expectLater(
        production.finishProduction(id),
        recordingError('invalid_transition'),
      );
      expect(await fixture.store.allOperations(), hasLength(3));
    },
  );

  testWidgets(
    'completed details show historical results and separate per-operation confirmation',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final id = pending.clientBatchUuid;
      await fixture.service.startProduction(id);
      await fixture.service.finishProduction(id);
      await fixture.service.completeProduction(
        clientBatchUuid: id,
        actualOutputGrams: 490125,
        remarks: 'Completion shift notes',
      );
      await acknowledge(id, 1);
      await fixture.cacheRecipe(revision: 'b' * 64);
      final production = await chooseProvider(enabled: true);
      await open(tester, production);
      expect(find.text('Local · Completed'), findsOneWidget);
      expect(find.text('Partially Synced'), findsOneWidget);
      expect(find.text('Server status Pending'), findsOneWidget);
      Future<void> reveal(String text) => tester.scrollUntilVisible(
        find.textContaining(text),
        210,
        scrollable: find.byType(Scrollable).first,
      );
      await reveal('Recorded output');
      expect(find.text('34.875 kg'), findsOneWidget);
      expect(find.text('93.36%'), findsOneWidget);
      expect(find.text('9'), findsOneWidget);
      expect(find.text('40.125 kg'), findsOneWidget);
      expect(
        find.textContaining('inventory has not yet been confirmed'),
        findsOneWidget,
      );
      await reveal('Saved formulation');
      expect(find.textContaining(pending.formulaRevision), findsOneWidget);
      expect(find.text('400.000 kg'), findsOneWidget);
      expect(find.text('Available at download'), findsNWidgets(2));
      await reveal('Timeline');
      expect(find.text('Confirmed by server'), findsOneWidget);
      expect(find.text('Awaiting synchronization'), findsNWidgets(3));
      expect(find.text('Completed on device'), findsOneWidget);
      await reveal('Original shift notes');
      expect(find.textContaining('Completion shift notes'), findsOneWidget);
      expect(startButton, findsNothing);
      expect(cancelButton, findsNothing);
      expect(find.text('Finish Production'), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Record Results'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a server-confirmed zero-output batch displays its saved zero and terminal state',
    (tester) async {
      final id = pending.clientBatchUuid;
      await fixture.service.startProduction(id);
      await fixture.service.finishProduction(id);
      await fixture.service.completeProduction(
        clientBatchUuid: id,
        actualOutputGrams: 0,
      );
      await acknowledge(id, 4);
      final production = await chooseProvider();
      await open(tester, production);
      expect(find.text('Server Confirmed'), findsOneWidget);
      expect(find.text('Server batch PR-12'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Recorded output'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('0.00%'), findsOneWidget);
      expect(find.text('0.000 kg'), findsNWidgets(2));
      expect(
        find.text('The server has confirmed production completion.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'cancelled details keep the original evidence and show only the two saved stages',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final id = pending.clientBatchUuid;
      final reason = 'Delivery rescheduled for the next shift. ' * 12;
      await fixture.service.cancelProduction(
        clientBatchUuid: id,
        reason: reason,
      );
      final production = await chooseProvider(enabled: true);
      await open(tester, production);
      expect(find.text('Local · Cancelled'), findsOneWidget);
      expect(find.text('Local Only'), findsOneWidget);
      expect(find.text('500.000 kg'), findsOneWidget);
      Future<void> reveal(String text) => tester.scrollUntilVisible(
        find.textContaining(text),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await reveal('Delivery rescheduled');
      expect(find.text(reason), findsOneWidget);
      expect(
        find.textContaining('Central inventory effects are not yet confirmed'),
        findsOneWidget,
      );
      await reveal('Saved formulation');
      expect(find.text('400.000 kg'), findsOneWidget);
      await reveal('Cancelled on device');
      expect(find.text('Created on device'), findsOneWidget);
      expect(find.text('Started on device'), findsNothing);
      expect(find.text('Finished on device'), findsNothing);
      expect(find.text('Completed on device'), findsNothing);
      expect(startButton, findsNothing);
      expect(cancelButton, findsNothing);
      expect(find.text('Finish Production'), findsNothing);
      expect(find.text('Record Results'), findsNothing);
      expect(tester.takeException(), isNull);
      await acknowledge(id, 2);
      await tester.tap(find.byTooltip('Refresh local batch'));
      await tester.pumpAndSettle();
      expect(find.text('Server Confirmed'), findsOneWidget);
      expect(find.text('Server status Cancelled'), findsOneWidget);
      await reveal('Cancellation');
      expect(
        find.text('The server has confirmed cancellation.'),
        findsOneWidget,
      );
      await reveal('Cancelled on device');
      expect(find.text('Server timestamp'), findsOneWidget);
      final operations = await fixture.store.operationsForBatch(id);
      expect(operations.map((op) => op.action), [
        MobileProductionAction.create,
        MobileProductionAction.cancel,
      ]);
    },
  );

  testWidgets(
    'a batch that requires review exposes its reason and blocks actions',
    (tester) async {
      final original = (await fixture.store.allOperations()).single;
      final key = storage.rows.keys.singleWhere(
        (key) => key.$1 == journalTable,
      );
      storage.rows[key] = original
          .withSyncState(
            MobileProductionDelivery(
              status: MobileProductionOperationStatus.requiresReview,
              conflictCode: 'fixture_conflict',
              errorMessage: 'Production evidence requires checking.',
            ),
          )
          .toJson();
      final production = await chooseProvider(enabled: true);
      await open(tester, production);
      expect(find.text('Requires Review'), findsOneWidget);
      await tester.scrollUntilVisible(
        startButton,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.widget<FilledButton>(startButton).onPressed, isNull);
      expect(tester.widget<OutlinedButton>(cancelButton).onPressed, isNull);
      await expectLater(
        production.startPendingBatch(pending.clientBatchUuid),
        recordingError('invalid_transition'),
      );
    },
  );
}

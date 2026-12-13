import 'dart:convert';

import 'package:feedtrack_fluttermobile/models/mobile_production_batch.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_operation.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_requests.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_status.dart';
import 'package:feedtrack_fluttermobile/models/mobile_production_timestamp.dart';
import 'package:feedtrack_fluttermobile/models/production_quantities.dart';
import 'package:flutter_test/flutter_test.dart';

String lifecycleUuid(int id) =>
    '00000000-0000-4000-8000-${id.toRadixString(16).padLeft(12, '0')}';
final lifecycleRevision = 'a' * 64;
const lifecycleTimestamp = '2026-12-13T08:00:00+08:00';

MobileProductionFormulationSnapshot evidenceFor(int grams) =>
    MobileProductionFormulationSnapshot(
      feedId: 22,
      feedName: 'Starter Feed',
      formulaId: 7,
      formulaRevision: lifecycleRevision,
      formulaName: 'Starter recipe',
      formulaVersionNumber: 2,
      referenceGrams: 100000,
      baseUnit: 'kg',
      ingredients: [
        MobileProductionIngredientSnapshot(
          formulaItemId: 1,
          materialId: 3,
          materialName: 'Corn',
          referenceGrams: 100000,
          requiredGrams: grams,
          stockGrams: 900000,
          reservedGrams: 100000,
          availableGrams: 800000,
        ),
      ],
    );

List<MobileProductionOperation> modelJournal({
  int grams = 500000,
  int output = 490125,
}) => [
  for (final action in [
    MobileProductionAction.create,
    MobileProductionAction.start,
    MobileProductionAction.finish,
    MobileProductionAction.complete,
  ])
    MobileProductionOperation(
      operationUuid: lifecycleUuid(action.index + 2),
      clientBatchUuid: lifecycleUuid(1),
      accountScope: 'fixture/production_staff/1',
      sequenceNumber: action.index + 1,
      action: action,
      deviceTimestamp: lifecycleTimestamp,
      localEvidence: action == MobileProductionAction.create
          ? evidenceFor(grams)
          : null,
      immutablePayload: switch (action) {
        MobileProductionAction.create => {
          'feed_id': 22,
          'formula_id': 7,
          'formula_version': lifecycleRevision,
          'batch_date': '2026-12-13',
          'target_quantity': formatProductionKg(grams),
          'remarks': null,
        },
        MobileProductionAction.complete => {
          'actual_output_kg': formatProductionKg(output),
          'remarks': 'Scale checked.',
        },
        _ => const {},
      },
    ),
];

void main() {
  test('API statuses and actions have explicit round-trip values', () {
    expect(MobileProductionStatus.inProgress.apiValue, 'in_progress');
    expect(MobileProductionStatus.awaitingResults.apiValue, 'awaiting_results');
    expect(
      MobileProductionSyncStatus.partiallyApplied.storedValue,
      'partially_applied',
    );
    for (final status in MobileProductionStatus.values) {
      expect(MobileProductionStatus.parse(status.apiValue), status);
    }
    for (final action in MobileProductionAction.values) {
      expect(MobileProductionAction.parse(action.apiValue), action);
    }
    expect(
      () => MobileProductionStatus.parse('inProgress'),
      throwsFormatException,
    );
    expect(
      () => MobileProductionAction.parse('unknown'),
      throwsFormatException,
    );
    expect(
      () => MobileProductionOperationStatus.parse('partially_applied'),
      throwsFormatException,
    );
    expect(() => MobileProductionSyncStatus.parse(null), throwsFormatException);
  });

  test('timestamps match Laravel and preserve valid explicit offsets', () {
    final date = DateTime.parse('2026-12-13T08:00:00.950+08:00');
    expect(formatProductionDeviceTimestamp(date), '2026-12-13T00:00:00+00:00');
    expect(
      parseProductionDeviceTimestamp(lifecycleTimestamp),
      DateTime.utc(2026, 12, 13),
    );
    expect(
      parseProductionDeviceTimestamp('2026-12-13T02:00:01-05:30'),
      DateTime.utc(2026, 12, 13, 7, 30, 1),
    );
    for (final invalid in [
      '2026-12-13T00:00:00Z',
      '2026-12-13T00:00:00.001+00:00',
      '2026-12-13T24:00:00+00:00',
      '2026-12-13T00:00:00+01:80',
      '2026-02-30T00:00:00+00:00',
    ]) {
      expect(
        () => parseProductionDeviceTimestamp(invalid),
        throwsFormatException,
        reason: invalid,
      );
    }
    expect(() => parseProductionDate('2026-02-29'), throwsFormatException);
  });

  test('operation serialization isolates its API payload and preserves exact timestamp and evidence', () {
    final original = modelJournal().first;
    final restored = MobileProductionOperation.fromJson(
      _jsonRoundTrip(original.toJson()),
    );
    expect(restored.sameRequest(original), isTrue);
    expect(restored.toJson(), original.toJson());
    expect(
      restored.toApiPayload().keys,
      unorderedEquals([
        'client_batch_uuid',
        'operation_uuid',
        'sequence_number',
        'action',
        'device_recorded_at',
        'payload',
      ]),
    );
    expect(restored.toApiPayload()['device_recorded_at'], lifecycleTimestamp);
    for (final operation in modelJournal().skip(1).take(2)) {
      expect(jsonEncode(operation.toApiPayload()), contains('"payload":{}'));
    }
    final input = {...original.immutablePayload};
    final copied = MobileProductionOperation.fromJson({
      ...original.toJson(),
      'payload': input,
    });
    input['remarks'] = 'Another remark';
    expect(copied.immutablePayload['remarks'], isNull);
    expect(
      () => copied.immutablePayload['remarks'] = 'Changed',
      throwsUnsupportedError,
    );
    expect(
      () => copied.localEvidence!.ingredients.clear(),
      throwsUnsupportedError,
    );
    expect(
      () => copied.localEvidence!.requirements[3] = 0,
      throwsUnsupportedError,
    );
  });

  test('only delivery metadata can change and the server response is deeply immutable', () {
    final original = modelJournal().first;
    final values = <Object?>['received'];
    final updated = original.withSyncState(
      MobileProductionDelivery(
        attempts: 1,
        serverResponse: {
          'data': {'values': values},
        },
      ),
    );
    values.clear();
    expect(updated.sameRequest(original), isTrue);
    expect(updated.toApiPayload(), original.toApiPayload());
    final stored =
        (updated.delivery.serverResponse!['data'] as Map)['values']
            as List<Object?>;
    expect(stored, ['received']);
    expect(() => stored.add('changed'), throwsUnsupportedError);
    expect(updated.delivery.attempts, 1);
  });

  test('malformed or unsupported requests are rejected', () {
    final journal = modelJournal();
    final original = journal.first.toJson();
    final invalidRecords = [
      {...original, 'version': 2},
      {...original, 'operation_uuid': 'wrong'},
      {...original, 'operation_uuid': original['client_batch_uuid']},
      {...original, 'sequence_number': 2},
      {...original, 'device_recorded_at': '2026-12-13'},
      {
        ...original,
        'payload': {
          ...journal.first.immutablePayload,
          'formula_version': 'A' * 64,
        },
      },
      {
        ...original,
        'payload': {...journal.first.immutablePayload, 'target_quantity': '-1'},
      },
      {
        ...original,
        'payload': {
          ...journal.first.immutablePayload,
          'target_quantity': '100000000.000',
        },
      },
      {
        ...original,
        'payload': {...journal.first.immutablePayload, 'feed_id': 0},
      },
      {
        ...journal[1].toJson(),
        'payload': {'remarks': null},
      },
      {
        ...journal.last.toJson(),
        'payload': {'actual_output_kg': '-1.000'},
      },
    ];
    for (final record in invalidRecords) {
      expect(
        () => MobileProductionOperation.fromJson(record),
        throwsFormatException,
      );
    }
  });

  test(
    'batch projection preserves precision, computed output and serialization',
    () {
      final journal = modelJournal();
      final pending = MobileProductionBatch.fromJournal(
        journal.take(1).toList(),
      );
      expect(pending.actualOutputGrams, isNull);
      expect(pending.fullSacks, isNull);
      final batch = MobileProductionBatch.fromJournal(journal);
      expect(
        batch.isCompleted && batch.isTerminal && batch.hasPendingOperations,
        isTrue,
      );
      expect(batch.feedName, 'Starter Feed');
      expect(batch.formulatedInputGrams, 500000);
      expect(batch.actualOutputGrams, 490125);
      expect(batch.productionDifference, 9875);
      expect(batch.fullSacks, 9);
      expect(batch.remainingOutputGrams, 40125);
      expect(batch.yieldPercent, closeTo(98.025, 0.00001));
      expect(batch.nextLocalSequence, 5);
      expect(batch.nextServerSequence, 1);
      expect(
        MobileProductionBatch.fromJson(_jsonRoundTrip(batch.toJson())).toJson(),
        batch.toJson(),
      );
      expect(
        () => MobileProductionBatch.fromJson({...batch.toJson(), 'version': 0}),
        throwsFormatException,
      );
      expect(
        () => MobileProductionBatch.fromJson({
          ...batch.toJson(),
          'last_server_applied_sequence': 5,
        }),
        throwsFormatException,
      );
      expect(
        () => MobileProductionBatch.fromJournal(modelJournal(output: 500001)),
        throwsFormatException,
      );
      final zero = MobileProductionBatch.fromJournal(
        modelJournal(grams: maxProductionMilliKg, output: 0),
      );
      expect(zero.actualOutputGrams, 0);
      expect(zero.formulatedInputGrams, maxProductionMilliKg);
      expect(zero.fullSacks, 0);
    },
  );

  test(
    'server confirmation and review remain separate from the local timeline',
    () {
      final journal = modelJournal().take(2).toList();
      final create = journal.first.withSyncState(
        MobileProductionDelivery(
          status: MobileProductionOperationStatus.applied,
          attempts: 1,
          serverResponse: {
            'data': {
              'production': {
                'id': 101,
                'batch_code': 'B-101',
                'status': 'pending',
              },
            },
          },
        ),
      );
      final pending = MobileProductionBatch.fromJournal([create, journal.last]);
      expect(pending.isInProgress, isTrue);
      expect(pending.serverStatus, MobileProductionStatus.pending);
      expect(pending.serverProductionId, 101);
      expect(pending.syncStatus, MobileProductionSyncStatus.partiallyApplied);
      final review = journal.last.withSyncState(
        MobileProductionDelivery(
          status: MobileProductionOperationStatus.requiresReview,
          attempts: 1,
          conflictCode: 'insufficient_stock',
          errorMessage: 'Check inventory.',
        ),
      );
      final reviewed = MobileProductionBatch.fromJournal([create, review]);
      expect(reviewed.requiresReview, isTrue);
      expect(reviewed.conflictingSequence, 2);
      expect(reviewed.conflictingOperationUuid, journal.last.operationUuid);
      expect(reviewed.conflictCode, 'insufficient_stock');
    },
  );
}

Map<String, Object?> _jsonRoundTrip(Map<String, Object?> value) =>
    (jsonDecode(jsonEncode(value)) as Map).cast<String, Object?>();

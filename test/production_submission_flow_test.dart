import 'dart:async';

import 'package:feedtrack_fluttermobile/api/api_exception.dart';
import 'package:feedtrack_fluttermobile/models/user.dart';
import 'package:feedtrack_fluttermobile/offline/offline_reads.dart';
import 'package:feedtrack_fluttermobile/offline/offline_store.dart';
import 'package:feedtrack_fluttermobile/offline/offline_sync.dart';
import 'package:feedtrack_fluttermobile/services/api_health_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const user = User(
  id: 11,
  firstName: 'Production',
  lastName: 'Staff',
  email: 'staff@example.test',
  role: User.roleProductionStaff,
  status: User.statusApproved,
);
const payload = <String, Object?>{
  'feed_id': 1,
  'target_quantity': 50,
  'submission_token': 'fixed-key',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('foreground production probes and posts once without exposing a pending row', () async {
    SharedPreferences.setMockInitialValues({});
    final started = Completer<void>();
    final reply = Completer<SyncReceipt>();
    var probes = 0;
    var sends = 0;
    final manager = OfflineSync(
      reads: OfflineReads(OfflineStore(BrowserOfflineStorage())),
      reachable: () async => true,
      authorize: (_) async => 'session',
      productionHealth: () async {
        probes++;
        return const ApiHealthResult.connected();
      },
      send: (op) {
        sends++;
        expect(op.payload, payload);
        started.complete();
        return reply.future;
      },
    );
    await manager.select(user);
    final first = manager.submitProduction(payload);
    await started.future;
    expect(manager.pendingCount, 0);
    expect(manager.operations, isEmpty);
    final second = manager.submitProduction(payload);
    reply.complete(const SyncReceipt(89));
    expect((await first).serverId, 89);
    expect((await second).serverId, 89);
    expect(sends, 1);
    expect(probes, 1);
    manager.dispose();
  });

  test('unreachable before POST becomes a persistent offline draft', () async {
    SharedPreferences.setMockInitialValues({});
    final store = OfflineStore(BrowserOfflineStorage());
    final manager = OfflineSync(
      reads: OfflineReads(store),
      reachable: () async => true,
      authorize: (_) async => 'session',
      productionHealth: () async =>
          const ApiHealthResult.unreachable('No network'),
      send: (_) async => throw StateError('must not send'),
    );
    await manager.select(user);
    final draft = await manager.submitProduction(payload);
    expect(draft.status, OfflineStatus.pending);
    expect(draft.lastAttempt, isNull);
    expect(
      await store.operation(OfflineReads.scopeFor(user), draft.id),
      isNotNull,
    );
    manager.dispose();
  });

  test(
    'production reconciles a lost response using the same id and original key',
    () async {
      SharedPreferences.setMockInitialValues({});
      final measuredPayload = <String, Object?>{
        ...payload,
        'formula_id': 3,
        'formula_version': 'f' * 64,
        'actual_output_kg': '49.875',
        'recoverable_kg': '0.025',
        'ingredients': [
          {'raw_material_id': 6, 'actual_quantity_kg': '50.125'},
        ],
        'loss_reason': 'grinding',
        'loss_remarks': 'Residue held in the marked bin.',
      };
      var moment = DateTime.utc(2026, 11, 26);
      var slowProbe = false;
      final requests = <Json>[];
      final manager = OfflineSync(
        reads: OfflineReads(OfflineStore(BrowserOfflineStorage())),
        reachable: () async {
          if (slowProbe) {
            throw const ApiException('Availability check timed out');
          }
          return true;
        },
        authorize: (_) async => 'session',
        productionHealth: () async => const ApiHealthResult.connected(),
        now: () => moment,
        send: (operation) async {
          requests.add(operation.payload);
          if (requests.length == 1) {
            throw const ApiException(
              'Response timed out',
              transportFailure: true,
            );
          }
          return const SyncReceipt(93);
        },
      );
      await manager.select(user);
      final pending = await manager.submitProduction(measuredPayload);
      expect(pending.status, OfflineStatus.pending);
      expect(pending.lastAttempt, isNotNull);
      moment = moment.add(const Duration(seconds: 10));
      slowProbe = true;
      await manager.check();
      expect(manager.connection, OfflineConnection.online);
      expect(requests, [measuredPayload]);
      expect(manager.operations.single.id, pending.id);
      slowProbe = false;
      await manager.check();
      expect(requests, [measuredPayload, measuredPayload]);
      expect(manager.operations.single.id, pending.id);
      expect(manager.operations.single.serverId, 93);
      manager.dispose();
    },
  );

  test(
    'changed formulation marks measured local production for review',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = OfflineStore(BrowserOfflineStorage());
      var online = false;
      var posted = 0;
      final measuredPayload = <String, Object?>{
        ...payload,
        'formula_id': 3,
        'formula_version': 'c' * 64,
        'actual_output_kg': '48.125',
        'ingredients': [
          {'raw_material_id': 6, 'actual_quantity_kg': '50.125'},
        ],
      };
      final manager = OfflineSync(
        reads: OfflineReads(store),
        reachable: () async => online,
        authorize: (_) async => 'session',
        requireQueuedPreconditions: true,
        send: (operation) async {
          posted++;
          expect(operation.payload, measuredPayload);
          throw const ApiException(
            'The recipe has changed.',
            statusCode: 409,
            code: 'formula_changed',
          );
        },
      );
      addTearDown(manager.dispose);
      await manager.select(user);
      final draft = await manager.submitProduction(
        measuredPayload,
        requireFormulaVersionForDraft: true,
      );
      expect(draft.lastAttempt, isNull);
      online = true;
      await manager.check();
      await manager.check();
      expect(posted, 1);
      expect(manager.operations.single.status, OfflineStatus.requiresReview);
      expect(manager.operations.single.payload, measuredPayload);
    },
  );

  for (final attempted in [false, true]) {
    test(
      'legacy batch is ${attempted ? 'reconciled' : 'held for review'} unchanged',
      () async {
        SharedPreferences.setMockInitialValues({});
        final store = OfflineStore(BrowserOfflineStorage());
        final scope = OfflineReads.scopeFor(user);
        final moment = DateTime.utc(2026, 12, 9);
        final operation = OfflineOperation(
          id: 'legacy-production',
          kind: OfflineKind.batch,
          payload: payload,
          createdAt: moment,
          lastAttempt: attempted ? moment : null,
        );
        await store.saveOperation(scope, operation.id, operation.toJson());
        var posts = 0;
        final manager = OfflineSync(
          reads: OfflineReads(store),
          requireQueuedPreconditions: true,
          reachable: () async => true,
          authorize: (_) async => 'session',
          send: (operation) async {
            posts++;
            expect(operation.payload, payload);
            return const SyncReceipt(91);
          },
        );
        addTearDown(manager.dispose);
        await manager.select(user);
        await manager.check();
        final result = manager.operations.single;
        expect(result.payload, payload);
        expect(posts, attempted ? 1 : 0);
        expect(
          result.status,
          attempted ? OfflineStatus.synced : OfflineStatus.requiresReview,
        );
        expect(result.canDiscard, !attempted);
      },
    );
  }

  test(
    'a responding but unhealthy endpoint does not create an offline batch',
    () async {
      SharedPreferences.setMockInitialValues({});
      final manager = OfflineSync(
        reads: OfflineReads(OfflineStore(BrowserOfflineStorage())),
        reachable: () async => false,
        authorize: (_) async => 'session',
        productionHealth: () async =>
            const ApiHealthResult.failed('Service error'),
        send: (_) async => throw StateError('must not send'),
      );
      await manager.select(user);
      await expectLater(
        manager.submitProduction(payload),
        throwsA(isA<ApiException>()),
      );
      expect(manager.operations, isEmpty);
      manager.dispose();
    },
  );

  for (final (code, expected) in <(int?, String?)>[
    (null, null),
    (500, 'server_failure'),
    (400, 'validation'),
    (422, 'validation'),
    (401, 'authorization'),
    (403, 'authorization'),
    (409, 'conflict'),
  ]) {
    test('production classifies HTTP $code or missing confirmation', () async {
      SharedPreferences.setMockInitialValues({});
      final manager = OfflineSync(
        reads: OfflineReads(OfflineStore(BrowserOfflineStorage())),
        reachable: () async => true,
        authorize: (_) async => 'session',
        productionHealth: () async => const ApiHealthResult.connected(),
        send: (_) async => throw ApiException(
          'Attempt outcome',
          statusCode: code,
          transportFailure: code == null || code == 500,
        ),
      );
      await manager.select(user);
      final result = await manager.submitProduction(payload);
      expect(result.errorCode, expected);
      expect(result.lastAttempt, isNotNull);
      expect(result.payload, payload);
      expect(manager.isOffline, isFalse);
      expect(result.status == OfflineStatus.pending, code == null);
      manager.dispose();
    });
  }
}

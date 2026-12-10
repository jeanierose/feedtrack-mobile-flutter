import 'package:dio/dio.dart';
import 'package:feedtrack_fluttermobile/api/api_client.dart';
import 'package:feedtrack_fluttermobile/api/api_exception.dart';
import 'package:feedtrack_fluttermobile/models/user.dart';
import 'package:feedtrack_fluttermobile/offline/offline_gateway.dart';
import 'package:feedtrack_fluttermobile/offline/offline_reads.dart';
import 'package:feedtrack_fluttermobile/offline/offline_store.dart';
import 'package:feedtrack_fluttermobile/offline/offline_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const customer = User(
  id: 7,
  firstName: 'Customer',
  lastName: 'One',
  email: 'customer@example.test',
  role: User.roleCustomer,
  status: User.statusApproved,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'queues retain the confirmed order ID before refreshing details',
    () async {
      final client = ApiClient();
      client.dio.interceptors.clear();
      final requests = <String>[];
      client.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add('${options.method} ${options.path}');
            if (options.method != 'POST') {
              fail('Order details should load after queue confirmation.');
            }
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 201,
                data: {
                  'success': true,
                  'data': {'id': 53},
                },
              ),
            );
          },
        ),
      );
      final result = await OfflineGateway(client).send(
        OfflineOperation(
          id: 'local-only',
          kind: OfflineKind.customerOrder,
          payload: const {'submission_token': 'stable-order'},
          createdAt: DateTime.utc(2026),
        ),
      );
      expect(result.id, 53);
      expect(result.label, isNull);
      expect(requests, ['POST /orders']);
    },
  );

  for (final (kind, failure) in [
    (OfflineKind.serviceRequest, ApiException.invalidResponse),
    (OfflineKind.batch, const ApiException('Unavailable', statusCode: 503)),
  ]) {
    test('queued ${kind.name} retries with its original key', () async {
      SharedPreferences.setMockInitialValues({});
      var now = DateTime.utc(2026, 11, 26);
      final store = OfflineStore(BrowserOfflineStorage());
      final owner = kind == OfflineKind.batch
          ? const User(
              id: 8,
              firstName: 'Production',
              lastName: 'One',
              email: 'production@example.test',
              role: User.roleProductionStaff,
              status: User.statusApproved,
            )
          : customer;
      final draft = OfflineOperation(
        id: 'local-draft',
        kind: kind,
        payload: const {'submission_token': 'stable-key'},
        createdAt: now,
      );
      await store.saveOperation(
        OfflineReads.scopeFor(owner),
        draft.id,
        draft.toJson(),
      );
      final sent = <Json>[];
      final manager = OfflineSync(
        reads: OfflineReads(store),
        reachable: () async => true,
        authorize: (_) async => 'eligible',
        now: () => now,
        send: (operation) async {
          sent.add(operation.payload);
          if (sent.length == 1) throw failure;
          return const SyncReceipt(91);
        },
      );
      addTearDown(manager.dispose);
      await manager.select(owner);
      await manager.check();
      expect(manager.operations.single.status, OfflineStatus.pending);
      expect(manager.operations.single.serverId, isNull);
      expect(manager.operations.single.nextAttempt, isNotNull);

      now = now.add(const Duration(minutes: 1));
      await manager.check();
      expect(sent, [draft.payload, draft.payload]);
      expect(manager.operations.single.status, OfflineStatus.synced);
      expect(manager.operations.single.serverId, 91);
    });
  }

  test(
    'legacy price-less orders are kept for review without being replayed',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = OfflineStore(BrowserOfflineStorage());
      final scope = OfflineReads.scopeFor(customer);
      final draft = OfflineOperation(
        id: 'legacy',
        kind: OfflineKind.customerOrder,
        payload: const {'submission_token': 'legacy-key', 'items': <Object>[]},
        createdAt: DateTime.utc(2026),
        attempts: 1,
        lastAttempt: DateTime.utc(2026),
      );
      await store.saveOperation(scope, draft.id, draft.toJson());
      final manager = OfflineSync(
        reads: OfflineReads(store),
        requireQueuedPreconditions: true,
        reachable: () async => true,
        authorize: (_) async => 'eligible',
        send: (_) async =>
            throw StateError('The unsafe draft must not be posted.'),
      );
      addTearDown(manager.dispose);
      await manager.select(customer);
      await manager.check();
      final flagged = manager.operations.single;
      expect(flagged.status, OfflineStatus.requiresReview);
      expect(flagged.errorCode, 'missing_precondition');
      expect(flagged.payload, draft.payload);
      expect(flagged.canDiscard, isFalse);
      await expectLater(manager.discard(flagged), throwsStateError);
    },
  );

  test(
    'rate limited head keeps its key and later operations wait in queue order',
    () async {
      SharedPreferences.setMockInitialValues({});
      var now = DateTime.utc(2026, 11, 26);
      final sent = <Object?>[];
      final manager = OfflineSync(
        reads: OfflineReads(OfflineStore(BrowserOfflineStorage())),
        reachable: () async => true,
        authorize: (_) async => 'eligible',
        now: () => now,
        send: (op) async {
          sent.add(op.payload['submission_token']);
          if (sent.length == 1) {
            throw const ApiException(
              'Rate limited.',
              statusCode: 429,
              retryAfter: Duration(minutes: 1),
            );
          }
          return SyncReceipt(sent.length);
        },
      );
      addTearDown(manager.dispose);
      await manager.select(customer);
      await manager.networkChanged(false);
      await manager.submit(OfflineKind.serviceRequest, {
        'submission_token': 'first',
      });
      now = now.add(const Duration(seconds: 1));
      await manager.submit(OfflineKind.serviceRequest, {
        'submission_token': 'second',
      });
      await manager.networkChanged(true);
      expect(sent, ['first']);
      now = now.add(const Duration(seconds: 35));
      await manager.check();
      expect(sent, ['first']);
      now = now.add(const Duration(seconds: 30));
      await manager.check();
      expect(sent, ['first', 'first', 'second']);
      expect(
        manager.operations.every((op) => op.status == OfflineStatus.synced),
        isTrue,
      );
    },
  );

  test(
    'unreadable or unsupported drafts do not block valid queue entries',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = OfflineStore(BrowserOfflineStorage());
      final scope = OfflineReads.scopeFor(customer);
      await store.saveOperation(scope, 'invalid', {'bad': 'row'});
      await store.saveOperation(
        scope,
        'newer',
        OfflineOperation(
          id: 'newer',
          kind: OfflineKind.serviceRequest,
          payload: const {'submission_token': 'future-format'},
          createdAt: DateTime.utc(2026),
          payloadVersion: 99,
        ).toJson(),
      );
      final sent = <String>[];
      final manager = OfflineSync(
        reads: OfflineReads(store),
        reachable: () async => true,
        authorize: (_) async => 'eligible',
        send: (op) async {
          sent.add(op.id);
          return const SyncReceipt(10);
        },
      );
      addTearDown(manager.dispose);
      await manager.select(customer);
      final draft = await manager.submit(OfflineKind.serviceRequest, {
        'quantity': '2.00',
      });
      expect(sent, [draft.id]);
      expect(
        manager.operations.singleWhere((op) => op.id == 'newer').errorCode,
        'unsupported_payload',
      );
      expect(
        manager.operations.singleWhere((op) => op.id == 'newer').status,
        OfflineStatus.requiresReview,
      );
      expect(await store.operation(scope, 'invalid'), {'bad': 'row'});
      expect(
        await store.operation(scope, 'newer'),
        containsPair('payload_version', 99),
      );
    },
  );

  test(
    'failed confirmation refresh retries reads only, including after restart',
    () async {
      SharedPreferences.setMockInitialValues({});
      var writes = 0;
      var refreshes = 0;
      OfflineSync manager() => OfflineSync(
        reads: OfflineReads(OfflineStore(BrowserOfflineStorage())),
        reachable: () async => true,
        authorize: (_) async => 'eligible',
        send: (_) async {
          writes++;
          return const SyncReceipt(6, label: 'ORD-0006', total: 12.25);
        },
        refresh: (saved) async {
          expect(saved.serverId, 6);
          refreshes++;
          if (refreshes == 1) throw StateError('Refresh failed.');
        },
      );
      final first = manager();
      await first.select(customer);
      final saved = await first.submit(OfflineKind.customerOrder, {});
      expect(saved.status, OfflineStatus.synced);
      expect(saved.refreshPending, isTrue);
      expect(saved.toJson()['server_total_centavos'], 1225);
      first.dispose();
      final afterRestart = manager();
      addTearDown(afterRestart.dispose);
      await afterRestart.select(customer);
      await afterRestart.check();
      expect(writes, 1);
      expect(refreshes, 2);
      expect(afterRestart.operations.single.refreshPending, isFalse);
      expect(afterRestart.operations.single.serverLabel, 'ORD-0006');
    },
  );

  test('logout and account switch keep drafts private and require the original account', () async {
    SharedPreferences.setMockInitialValues({});
    final sentUnder = <int>[];
    int? authorized;
    final manager = OfflineSync(
      reads: OfflineReads(OfflineStore(BrowserOfflineStorage())),
      reachable: () async => true,
      authorize: (user) async {
        authorized = user.id;
        return 'eligible';
      },
      send: (_) async {
        sentUnder.add(authorized!);
        return const SyncReceipt(11);
      },
    );
    addTearDown(manager.dispose);
    const other = User(
      id: 8,
      firstName: 'Other',
      lastName: 'Customer',
      email: 'other@example.test',
      role: User.roleCustomer,
      status: User.statusApproved,
    );
    await manager.select(customer);
    await manager.networkChanged(false);
    await manager.submit(OfflineKind.serviceRequest, {'quantity': '2.00'});
    await manager.select(null);
    expect(manager.operations, isEmpty);
    await manager.select(other);
    await manager.networkChanged(true);
    expect(manager.operations, isEmpty);
    expect(sentUnder, isEmpty);
    await manager.select(customer);
    await manager.check();
    expect(sentUnder, [customer.id]);
    expect(manager.operations.single.serverId, 11);
  });

  test(
    'identical concurrent submissions share one scoped local operation',
    () async {
      SharedPreferences.setMockInitialValues({});
      final manager = OfflineSync(
        reads: OfflineReads(OfflineStore(BrowserOfflineStorage())),
        reachable: () async => false,
        authorize: (_) async => 'session',
        send: (_) async => throw StateError('Offline sends are not allowed.'),
      );
      addTearDown(manager.dispose);
      await manager.select(customer);
      await manager.networkChanged(false);
      final drafts = await Future.wait([
        manager.submit(OfflineKind.serviceRequest, {
          'submission_token': 'same',
          'quantity': '2.00',
        }),
        manager.submit(OfflineKind.serviceRequest, {
          'quantity': '2.00',
          'submission_token': 'same',
        }),
      ]);
      expect(drafts.first.id, drafts.last.id);
      expect(manager.operations, hasLength(1));
      await expectLater(
        manager.submit(OfflineKind.serviceRequest, {
          'submission_token': 'same',
          'quantity': '3.00',
        }),
        throwsA(
          isA<ApiException>().having(
            (error) => error.statusCode,
            'status',
            409,
          ),
        ),
      );
    },
  );

  test('a restarted manager retries the exact operation after an ambiguous timeout', () async {
    SharedPreferences.setMockInitialValues({});
    var now = DateTime.utc(2026, 11, 26);
    var connected = false;
    final sent = <Json>[];
    OfflineSync manager() => OfflineSync(
      reads: OfflineReads(OfflineStore(BrowserOfflineStorage())),
      reachable: () async => connected,
      authorize: (_) async => 'test-session',
      now: () => now,
      send: (draft) async {
        sent.add(draft.payload);
        if (sent.length == 1) {
          throw const ApiException(
            'Timed out after write',
            transportFailure: true,
          );
        }
        return const SyncReceipt(87, label: 'REQ-0087');
      },
    );

    final before = manager();
    await before.select(customer);
    final pending = await before.submit(OfflineKind.serviceRequest, {
      'submission_token': 'original-token',
      'quantity': '2.00',
      'unit': 'kg',
    });
    expect(pending.status, OfflineStatus.pending);
    expect(sent, isEmpty);
    connected = true;
    await before.check();
    expect(before.operations.single.status, OfflineStatus.pending);
    before.dispose();

    now = now.add(const Duration(minutes: 1));
    final after = manager();
    await after.select(customer);
    await Future.wait([after.check(), after.check()]);
    expect(sent, hasLength(2));
    expect(sent.first, sent.last);
    expect(sent.last['submission_token'], 'original-token');
    expect(after.operations.single.id, pending.id);
    expect(after.operations.single.serverId, 87);
    expect(after.operations.single.status, OfflineStatus.synced);
    after.dispose();
  });

  test('restart recovers an operation left synchronizing with its original identity', () async {
    SharedPreferences.setMockInitialValues({});
    final reads = OfflineReads(OfflineStore(BrowserOfflineStorage()));
    final scope = OfflineReads.scopeFor(customer);
    final draft = OfflineOperation(
      id: 'local-running-id',
      kind: OfflineKind.serviceRequest,
      payload: const {
        'submission_token': 'stable-running-token',
        'quantity': 4,
      },
      createdAt: DateTime.utc(2026, 11, 26),
      status: OfflineStatus.synchronizing,
      attempts: 1,
    );
    await reads.store.saveOperation(scope, draft.id, draft.toJson());
    final sent = <OfflineOperation>[];
    final manager = OfflineSync(
      reads: reads,
      reachable: () async => true,
      authorize: (_) async => 'eligible',
      send: (operation) async {
        sent.add(operation);
        return const SyncReceipt(55, label: 'REQ-0055');
      },
    );
    await manager.select(customer);
    await Future.wait([manager.check(), manager.check()]);
    expect(sent.single.id, draft.id);
    expect(sent.single.payload, draft.payload);
    expect(sent.single.attempts, 2);
    expect(manager.operations.single.status, OfflineStatus.synced);
    manager.dispose();
  });

  test(
    'stock conflicts require review, and deactivated accounts cannot send',
    () async {
      SharedPreferences.setMockInitialValues({});
      var online = false;
      var eligible = true;
      var calls = 0;
      final manager = OfflineSync(
        reads: OfflineReads(OfflineStore(BrowserOfflineStorage())),
        reachable: () async => online,
        authorize: (_) async => eligible ? 'test-session' : null,
        send: (_) async {
          calls++;
          throw const ApiException(
            'Stock changed',
            statusCode: 409,
            code: 'offline_conflict',
          );
        },
      );
      await manager.select(customer);
      await manager.submit(OfflineKind.customerOrder, {'items': []});
      online = true;
      await manager.check();
      expect(manager.operations.single.status, OfflineStatus.requiresReview);
      await manager.check();
      expect(calls, 1);

      eligible = false;
      await manager.submit(OfflineKind.serviceRequest, {
        'quantity': 1,
        'unit': 'kg',
      });
      expect(
        manager.operations.any((item) => item.status == OfflineStatus.failed),
        isTrue,
      );
      expect(calls, 1);
      manager.dispose();
    },
  );
}

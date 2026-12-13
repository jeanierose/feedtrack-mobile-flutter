import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:feedtrack_fluttermobile/api/api_client.dart';
import 'package:feedtrack_fluttermobile/api/api_exception.dart';
import 'package:feedtrack_fluttermobile/models/user.dart';
import 'package:feedtrack_fluttermobile/offline/offline_reads.dart';
import 'package:feedtrack_fluttermobile/offline/offline_store.dart';
import 'package:feedtrack_fluttermobile/services/feed_formula_service.dart';
import 'package:feedtrack_fluttermobile/services/production_prefetch_service.dart';
import 'package:feedtrack_fluttermobile/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';

const owner = 'fixture/production_staff/1';
final revision = 'a' * 64;
final replacement = 'b' * 64;
const token = 'fixture-token';
const productionStaff = User(
  id: 1,
  firstName: 'Production',
  lastName: 'Fixture',
  email: 'production@example.test',
  role: User.roleProductionStaff,
  status: User.statusApproved,
);
final formula = {
  'data': {
    'id': 7,
    'feed_id': 22,
    'base_quantity': '100.000',
    'formula_version': revision,
    'items': [
      {
        'id': 1,
        'raw_material_id': 1,
        'quantity_kg': '100',
        'current_stock': '100',
        'reorder_level': '0',
      },
    ],
  },
};

Map<String, Object?> options(String revision, [int id = 7]) => {
  'data': [
    {
      'id': id,
      'base_quantity': '100',
      'version': 1,
      'formula_version': revision,
    },
  ],
};

RequestOptions request(String path, {int? formulaId}) => RequestOptions(
  baseUrl: 'http://localhost:8000/api',
  path: path,
  queryParameters: formulaId == null ? {} : {'formula_id': formulaId},
);

class MemoryOfflineStorage implements OfflineStorage {
  final rows = <(OfflineTable, String, String), Json>{};
  Future<void> Function(String)? beforeRead;
  bool failWrites = false;
  String? droppedSnapshot;

  @override
  Future<Json?> read(OfflineTable table, String scope, String key) async {
    await beforeRead?.call(key);
    return rows[(table, scope, key)];
  }

  @override
  Future<List<Json>> list(OfflineTable table, String scope) async => [
    for (final entry in rows.entries)
      if (entry.key.$1 == table && entry.key.$2 == scope) entry.value,
  ];

  @override
  Future<Map<String, Json?>> keyedRows(
    OfflineTable table,
    String scope,
  ) async => {
    for (final entry in rows.entries)
      if (entry.key.$1 == table && entry.key.$2 == scope)
        entry.key.$3: entry.value,
  };

  @override
  Future<void> write(
    OfflineTable table,
    String scope,
    String key,
    Json value, {
    bool insertOnly = false,
  }) async {
    if (failWrites) throw StateError('Simulated storage failure');
    if (table == OfflineTable.snapshots && key == droppedSnapshot) return;
    if (insertOnly && rows.containsKey((table, scope, key))) {
      throw StateError('Simulated duplicate local key');
    }
    rows[(table, scope, key)] = value;
  }

  @override
  Future<void> remove(OfflineTable table, String scope, String key) async {
    rows.remove((table, scope, key));
  }

  @override
  Future<void> clear(OfflineTable table, String scope) async {
    rows.removeWhere((key, _) => key.$1 == table && key.$2 == scope);
  }
}

class FixtureProductionSession extends StorageService {
  @override
  Future<String?> getToken() async => token;
}

class FixtureProductionApi implements HttpClientAdapter {
  String optionsRevision = revision;
  String detailRevision = revision;
  String? unreachablePath;
  final statusByPath = <String, int>{};
  final additionalUnavailableFeeds = <int>[];
  bool formulaUnavailable = false;
  Future<void> Function(RequestOptions)? beforeFetch;
  final requested = <Uri>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    expect(request.headers['Authorization'], 'Bearer $token');
    requested.add(request.uri);
    await beforeFetch?.call(request);
    if (request.path == unreachablePath) {
      throw DioException(
        requestOptions: request,
        type: DioExceptionType.connectionError,
      );
    }
    final body = switch (request.path) {
      '/feeds' => {
        'data': [
          {'id': 22, 'name': 'Starter Feed'},
          for (final id in additionalUnavailableFeeds)
            {'id': id, 'name': 'Feed $id'},
        ],
      },
      '/inventory' => {'data': []},
      '/feed-formulas/22/options' when !formulaUnavailable => options(
        optionsRevision,
      ),
      final path when path.endsWith('/options') => {'data': []},
      '/feed-formulas/22' => {
        'data': {...formula['data']!, 'formula_version': detailRevision},
      },
      _ => throw StateError('Unexpected request ${request.uri}'),
    };
    return ResponseBody.fromString(
      jsonEncode(body),
      statusByPath[request.path] ?? 200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late MemoryOfflineStorage storage;
  late OfflineReads reads;
  final defaultRequest = request('/feed-formulas/22');
  final selectedRequest = request('/feed-formulas/22', formulaId: 7);
  final optionsRequest = request('/feed-formulas/22/options');

  Future<Response<dynamic>?> lookup(RequestOptions request) =>
      reads.cached(request, request.uri.toString(), owner);

  setUp(() async {
    storage = MemoryOfflineStorage();
    reads = OfflineReads(OfflineStore(storage))..scope = owner;
    await reads.store.cache(owner, defaultRequest.uri.toString(), formula);
    await reads.store.cache(owner, selectedRequest.uri.toString(), formula);
    await reads.store.cache(
      owner,
      optionsRequest.uri.toString(),
      options(revision),
    );
  });

  test('valid revision works for distinct default and explicit IDs', () async {
    expect(defaultRequest.uri, isNot(selectedRequest.uri));
    expect(await lookup(defaultRequest), isNotNull);
    expect(await lookup(selectedRequest), isNotNull);
    final wrong = request('/feed-formulas/22', formulaId: 8);
    await reads.store.cache(owner, wrong.uri.toString(), formula);
    expect(await lookup(wrong), isNull);
  });

  test('replacement, removed ID and empty options block old details', () async {
    for (final value in [
      options(replacement),
      options(revision, 8),
      {'data': []},
    ]) {
      await reads.store.cache(owner, optionsRequest.uri.toString(), value);
      expect(await lookup(defaultRequest), isNull);
      expect(await lookup(selectedRequest), isNull);
    }
    expect(
      await reads.store.snapshot(owner, selectedRequest.uri.toString()),
      isNotNull,
    );
  });

  test(
    'missing options, malformed revision and removed feed block details',
    () async {
      await reads.store.clearSnapshots(owner);
      await reads.store.cache(owner, defaultRequest.uri.toString(), formula);
      expect(await lookup(defaultRequest), isNull);
      await reads.store.cache(
        owner,
        optionsRequest.uri.toString(),
        options('invalid'),
      );
      expect(await lookup(defaultRequest), isNull);
      await reads.store.cache(
        owner,
        optionsRequest.uri.toString(),
        options(revision),
      );
      await reads.store.cache(owner, request('/feeds').uri.toString(), {
        'data': [],
      });
      expect(await lookup(defaultRequest), isNull);
      expect(await lookup(optionsRequest), isNull);
    },
  );

  test(
    'account changes during the options read block the cached details',
    () async {
      storage.beforeRead = (key) async {
        if (key == optionsRequest.uri.toString()) {
          reads.scope = 'fixture/production_staff/2';
          reads.generation++;
        }
      };
      expect(await lookup(defaultRequest), isNull);
      expect(await lookup(selectedRequest), isNull);
    },
  );

  test(
    'validated changes invalidate even if options write fails during session',
    () async {
      await reads.store.saveOperation(owner, 'original', {
        'token': 'unchanged',
      });
      final orders = request('/orders');
      final sales = request('/sales/2');
      await reads.store.cache(owner, orders.uri.toString(), {'data': []});
      await reads.store.cache(owner, sales.uri.toString(), {
        'data': {'id': 2},
      });
      storage.failWrites = true;
      await reads.remember(
        owner,
        optionsRequest.uri.toString(),
        options(replacement),
      );
      expect(reads.cacheWriteFailed, true);
      expect(await lookup(defaultRequest), isNull);
      expect(await lookup(orders), isNotNull);
      expect(await lookup(sales), isNotNull);
      expect(await reads.store.operation(owner, 'original'), {
        'token': 'unchanged',
      });
    },
  );

  test(
    'empty or malformed detail revisions and invalid IDs are rejected',
    () async {
      final detail = formula['data']!;
      for (final field in [
        {'formula_version': null},
        {'formula_version': 'invalid'},
        {'id': 0},
        {'feed_id': 23},
      ]) {
        await reads.store.cache(owner, defaultRequest.uri.toString(), {
          'data': {...detail, ...field},
        });
        expect(await lookup(defaultRequest), isNull);
      }
    },
  );

  test(
    'a different account cannot read the previous account snapshots',
    () async {
      reads.select(productionStaff);
      expect(await lookup(defaultRequest), isNull);
      expect(await lookup(optionsRequest), isNull);
    },
  );

  group('production download and submission verification', () {
    late ApiClient client;
    late FixtureProductionApi server;
    late FeedFormulaService formulas;
    late ProductionPrefetchService prefetch;

    Future<ProductionPrefetchResult> download() =>
        prefetch.download(owner: productionStaff, token: token);

    setUp(() {
      reads.select(productionStaff);
      ApiClient.offlineReads = reads;
      client = ApiClient(storageService: FixtureProductionSession());
      server = FixtureProductionApi();
      client.dio.httpClientAdapter = server;
      formulas = FeedFormulaService(apiClient: client);
      prefetch = ProductionPrefetchService(apiClient: client, reads: reads);
    });

    tearDown(() {
      ApiClient.offlineReads = null;
      client.dio.close();
    });

    test(
      'readiness requires readable default and explicit snapshots',
      () async {
        final result = await download();
        expect(result.isReady, isTrue);
        expect(result.downloadedFormulations, 1);
        final details = server.requested.where(
          (uri) => uri.path.endsWith('/22'),
        );
        expect(details.map((uri) => uri.query), ['', 'formula_id=7']);
        final onlineRequestCount = server.requested.length;
        reads.offline = true;
        expect((await formulas.getFormula(22)).version, revision);
        expect((await formulas.getFormula(22, formulaId: 7)).version, revision);
        expect(server.requested, hasLength(onlineRequestCount));
      },
    );

    test(
      'a silently dropped snapshot cannot produce false readiness',
      () async {
        final request = RequestOptions(
          baseUrl: client.dio.options.baseUrl,
          path: '/feed-formulas/22',
          queryParameters: {'formula_id': 7},
        );
        storage.droppedSnapshot = request.uri.toString();
        final result = await download();
        expect(result.isReady, isFalse);
        expect(result.cacheWriteFailed, isTrue);
        expect(result.failedFeedIds, [22]);
        expect(result.downloadedFormulations, 0);
      },
    );

    test(
      'transport failure keeps the previously validated options and details',
      () async {
        await download();
        server.unreachablePath = '/feed-formulas/22/options';
        await expectLater(
          download(),
          throwsA(
            isA<ApiException>().having(
              (error) => error.transportFailure,
              'transport failure',
              true,
            ),
          ),
        );
        reads.offline = true;
        expect((await formulas.getOptions(22)).single.revision, revision);
        expect((await formulas.getFormula(22, formulaId: 7)).version, revision);
      },
    );

    test('new options block stale details when detail requests fail', () async {
      await download();
      server.optionsRevision = replacement;
      server.unreachablePath = '/feed-formulas/22';
      await expectLater(
        download(),
        throwsA(
          isA<ApiException>().having(
            (error) => error.transportFailure,
            'transport failure',
            true,
          ),
        ),
      );
      reads.offline = true;
      expect((await formulas.getOptions(22)).single.revision, replacement);
      await expectLater(
        formulas.getFormula(22, formulaId: 7),
        throwsA(isA<ApiException>()),
      );
    });

    test(
      'a mismatched detail cannot replace the last validated detail',
      () async {
        await download();
        server.detailRevision = replacement;
        final result = await download();
        expect(result.isReady, isFalse);
        expect(result.failedFeedIds, [22]);
        expect(result.cacheWriteFailed, isFalse);
        reads.offline = true;
        expect((await formulas.getFormula(22)).version, revision);
      },
    );

    test('an open form requires reload when the revision changes', () async {
      final active = await formulas.getFormula(22, formulaId: 7);
      await formulas.verifyForProduction(22, active, formulaId: 7);
      server.optionsRevision = replacement;
      await expectLater(
        formulas.verifyForProduction(22, active, formulaId: 7),
        throwsA(
          isA<ApiException>().having(
            (error) => error.code,
            'code',
            'formula_refresh_required',
          ),
        ),
      );
    });
  });
}

import 'package:feedtrack_fluttermobile/offline/offline_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('corrupt queue bytes leave independent records readable', () async {
    const scope = 'server/customer/1';
    final key =
        'feedtrack.offline.v1.operations.${Uri.encodeComponent(scope)}.broken';
    SharedPreferences.setMockInitialValues({key: '{invalid json'});
    final store = OfflineStore(BrowserOfflineStorage());
    await store.saveOperation(scope, 'safe', {'status': 'pending'});

    expect(
      await store.operations(scope),
      unorderedEquals([
        {},
        {'status': 'pending'},
      ]),
    );
    expect(
      (await SharedPreferences.getInstance()).getString(key),
      '{invalid json',
    );
  });

  test(
    'durable account scopes isolate cache, operations and metadata',
    () async {
      SharedPreferences.setMockInitialValues({});
      final first = OfflineStore(BrowserOfflineStorage());
      await first.cache('server/customer/1', '/orders', {
        'data': [42],
      });
      await first.saveOperation('server/customer/1', 'local-1', {
        'status': 'pending',
        'payload': {'submission_token': 'stable'},
      });
      await first.markSync('server/customer/1', DateTime.utc(2026, 11, 26));

      final restarted = OfflineStore(BrowserOfflineStorage());
      expect((await restarted.snapshot('server/customer/1', '/orders'))?.data, {
        'data': [42],
      });
      expect(
        (await restarted.operations('server/customer/1')).single['status'],
        'pending',
      );
      expect(
        await restarted.lastSync('server/customer/1'),
        DateTime.utc(2026, 11, 26),
      );
      expect(await restarted.snapshot('server/customer/2', '/orders'), isNull);
      expect(await restarted.operations('server/customer/2'), isEmpty);

      await restarted.clearSnapshots('server/customer/1');
      expect(await restarted.snapshot('server/customer/1', '/orders'), isNull);
      expect(await restarted.operations('server/customer/1'), hasLength(1));
    },
  );
}

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

typedef Json = Map<String, Object?>;
typedef CachedResponse = ({Object? data, DateTime cachedAt});

Json? _decodeStoredJson(Object? value) {
  if (value is! String) return null;
  try {
    final decoded = jsonDecode(value);
    return decoded is Map<String, Object?> ? decoded : null;
  } on FormatException {
    return null;
  }
}

enum OfflineTable {
  snapshots,
  operations,
  metadata,
  productionLifecycleOperations,
}

abstract interface class OfflineStorage {
  Future<Json?> read(OfflineTable table, String scope, String key);
  Future<List<Json>> list(OfflineTable table, String scope);
  Future<Map<String, Json?>> keyedRows(OfflineTable table, String scope);
  Future<void> write(
    OfflineTable table,
    String scope,
    String key,
    Json value, {
    bool insertOnly = false,
  });
  Future<void> remove(OfflineTable table, String scope, String key);
  Future<void> clear(OfflineTable table, String scope);
}

class OfflineStore {
  OfflineStore(this.storage);

  factory OfflineStore.platform() => OfflineStore(
    !kIsWeb &&
            [
              TargetPlatform.android,
              TargetPlatform.iOS,
              TargetPlatform.macOS,
            ].contains(defaultTargetPlatform)
        ? SqliteOfflineStorage()
        : BrowserOfflineStorage(),
  );

  final OfflineStorage storage;
  void Function(String scope)? onSnapshotsCleared;

  Future<void> cache(String scope, String key, Object? data) => storage.write(
    OfflineTable.snapshots,
    scope,
    key,
    {'data': data, 'cached_at': DateTime.now().toUtc().toIso8601String()},
  );

  Future<CachedResponse?> snapshot(String scope, String key) async {
    final row = await storage.read(OfflineTable.snapshots, scope, key);
    if (row == null) return null;
    return (
      data: row['data'],
      cachedAt: DateTime.parse(row['cached_at'] as String),
    );
  }

  static const _productionReadinessKey = 'production_offline_readiness_v1';

  Future<void> clearSnapshots(String scope) async {
    await storage.clear(OfflineTable.snapshots, scope);
    onSnapshotsCleared?.call(scope);
    await clearProductionReadiness(scope);
  }

  Future<Json?> readProductionReadiness(String scope) =>
      storage.read(OfflineTable.metadata, scope, _productionReadinessKey);

  Future<void> saveProductionReadiness(String scope, Json data) => storage
      .write(OfflineTable.metadata, scope, _productionReadinessKey, data);

  Future<void> clearProductionReadiness(String scope) =>
      storage.remove(OfflineTable.metadata, scope, _productionReadinessKey);

  Future<Json?> readProductionAuthority(String scope, String key) =>
      storage.read(OfflineTable.metadata, scope, 'production_authority:$key');

  Future<void> saveProductionAuthority(
    String scope,
    String key,
    Object? data,
  ) => storage.write(
    OfflineTable.metadata,
    scope,
    'production_authority:$key',
    {'data': data},
  );

  Future<void> clearProductionAuthority(String scope, String key) =>
      storage.remove(OfflineTable.metadata, scope, 'production_authority:$key');

  Future<List<Json>> operations(String scope) =>
      storage.list(OfflineTable.operations, scope);

  Future<Json?> operation(String scope, String id) =>
      storage.read(OfflineTable.operations, scope, id);

  Future<void> saveOperation(String scope, String id, Json row) =>
      storage.write(OfflineTable.operations, scope, id, row);

  Future<void> removeOperation(String scope, String id) =>
      storage.remove(OfflineTable.operations, scope, id);

  Future<void> markSync(String scope, DateTime moment) => storage.write(
    OfflineTable.metadata,
    scope,
    'last_sync',
    {'timestamp': moment.toUtc().toIso8601String()},
  );

  Future<DateTime?> lastSync(String scope) async {
    final record = await storage.read(
      OfflineTable.metadata,
      scope,
      'last_sync',
    );
    return record == null
        ? null
        : DateTime.parse(record['timestamp'] as String);
  }
}

class SqliteOfflineStorage implements OfflineStorage {
  static const schemaVersion = 2;
  late final Future<Database> _database = _open();

  Future<Database> _open() async => openDatabase(
    path.join(await getDatabasesPath(), 'feedtrack-offline.db'),
    version: schemaVersion,
    onCreate: createSchema,
    onUpgrade: upgradeSchema,
  );

  static Future<void> createSchema(Database db, int version) async {
    for (final table in OfflineTable.values) {
      if (version >= 2 || table != OfflineTable.productionLifecycleOperations) {
        await _createTable(db, table);
      }
    }
  }

  static Future<void> upgradeSchema(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2 && newVersion >= 2) {
      await _createTable(db, OfflineTable.productionLifecycleOperations);
    }
  }

  static Future<void> _createTable(Database db, OfflineTable table) =>
      db.execute(
        'CREATE TABLE ${table.name} (scope TEXT NOT NULL, '
        'record_key TEXT NOT NULL, value TEXT NOT NULL, '
        'updated_at TEXT NOT NULL, PRIMARY KEY (scope, record_key))',
      );

  @override
  Future<Json?> read(OfflineTable table, String scope, String key) async {
    final rows = await (await _database).query(
      table.name,
      where: 'scope = ? AND record_key = ?',
      whereArgs: [scope, key],
    );
    return rows.isEmpty ? null : _decodeStoredJson(rows.single['value']);
  }

  @override
  Future<List<Json>> list(OfflineTable table, String scope) async =>
      (await keyedRows(
        table,
        scope,
      )).values.map((row) => row ?? <String, Object?>{}).toList();

  @override
  Future<Map<String, Json?>> keyedRows(
    OfflineTable table,
    String scope,
  ) async => {
    for (final row in await (await _database).query(
      table.name,
      columns: ['record_key', 'value'],
      where: 'scope = ?',
      whereArgs: [scope],
    ))
      row['record_key'] as String: _decodeStoredJson(row['value']),
  };

  @override
  Future<void> write(
    OfflineTable table,
    String scope,
    String key,
    Json value, {
    bool insertOnly = false,
  }) async {
    await (await _database).insert(
      table.name,
      {
        'scope': scope,
        'record_key': key,
        'value': jsonEncode(value),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: insertOnly
          ? ConflictAlgorithm.abort
          : ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> remove(OfflineTable table, String scope, String key) async {
    await (await _database).delete(
      table.name,
      where: 'scope = ? AND record_key = ?',
      whereArgs: [scope, key],
    );
  }

  @override
  Future<void> clear(OfflineTable table, String scope) async {
    await (await _database).delete(
      table.name,
      where: 'scope = ?',
      whereArgs: [scope],
    );
  }
}

/// Each entry is stored independently by the persistent preferences plugin.
class BrowserOfflineStorage implements OfflineStorage {
  Future<SharedPreferences> _preferences() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    return prefs;
  }

  String _prefix(OfflineTable table, String scope) =>
      'feedtrack.offline.v1.${table.name}.${Uri.encodeComponent(scope)}.';

  @override
  Future<Json?> read(OfflineTable table, String scope, String key) async {
    return _decodeStoredJson(
      (await _preferences()).get(_prefix(table, scope) + key),
    );
  }

  @override
  Future<List<Json>> list(OfflineTable table, String scope) async =>
      (await keyedRows(
        table,
        scope,
      )).values.map((row) => row ?? <String, Object?>{}).toList();

  @override
  Future<Map<String, Json?>> keyedRows(OfflineTable table, String scope) async {
    final prefs = await _preferences();
    final prefix = _prefix(table, scope);
    return {
      for (final key in prefs.getKeys())
        if (key.startsWith(prefix))
          key.substring(prefix.length): _decodeStoredJson(prefs.get(key)),
    };
  }

  @override
  Future<void> write(
    OfflineTable table,
    String scope,
    String key,
    Json value, {
    bool insertOnly = false,
  }) async {
    final prefs = await _preferences();
    final qualified = _prefix(table, scope) + key;
    if (insertOnly && prefs.containsKey(qualified)) {
      throw StateError('FeedTrack already has a record at this key.');
    }
    if (!await prefs.setString(qualified, jsonEncode(value))) {
      throw StateError('FeedTrack could not save on this device.');
    }
  }

  @override
  Future<void> remove(OfflineTable table, String scope, String key) async {
    if (!await (await _preferences()).remove(_prefix(table, scope) + key)) {
      throw StateError('FeedTrack could not delete local data.');
    }
  }

  @override
  Future<void> clear(OfflineTable table, String scope) async {
    final prefs = await _preferences();
    final prefix = _prefix(table, scope);
    for (final key in prefs.getKeys().where((key) => key.startsWith(prefix))) {
      if (!await prefs.remove(key)) {
        throw StateError('FeedTrack could not clear local data.');
      }
    }
  }
}

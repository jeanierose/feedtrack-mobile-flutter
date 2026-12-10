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

enum OfflineTable { snapshots, operations, metadata }

abstract interface class OfflineStorage {
  Future<Json?> read(OfflineTable table, String scope, String key);
  Future<List<Json>> list(OfflineTable table, String scope);
  Future<void> write(OfflineTable table, String scope, String key, Json value);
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

  Future<void> clearSnapshots(String scope) =>
      storage.clear(OfflineTable.snapshots, scope);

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
  late final Future<Database> _database = _open();

  Future<Database> _open() async => openDatabase(
    path.join(await getDatabasesPath(), 'feedtrack-offline.db'),
    version: 1,
    onCreate: (db, _) async {
      for (final table in OfflineTable.values) {
        await db.execute(
          'CREATE TABLE ${table.name} (scope TEXT NOT NULL, '
          'record_key TEXT NOT NULL, value TEXT NOT NULL, '
          'updated_at TEXT NOT NULL, PRIMARY KEY (scope, record_key))',
        );
      }
    },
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
      (await (await _database).query(
            table.name,
            where: 'scope = ?',
            whereArgs: [scope],
          ))
          .map((row) => _decodeStoredJson(row['value']) ?? <String, Object?>{})
          .toList();

  @override
  Future<void> write(
    OfflineTable table,
    String scope,
    String key,
    Json value,
  ) async {
    await (await _database).insert(table.name, {
      'scope': scope,
      'record_key': key,
      'value': jsonEncode(value),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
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
  Future<List<Json>> list(OfflineTable table, String scope) async {
    final prefs = await _preferences();
    final prefix = _prefix(table, scope);
    return [
      for (final key in prefs.getKeys())
        if (key.startsWith(prefix))
          _decodeStoredJson(prefs.get(key)) ?? <String, Object?>{},
    ];
  }

  @override
  Future<void> write(
    OfflineTable table,
    String scope,
    String key,
    Json value,
  ) async {
    if (!await (await _preferences()).setString(
      _prefix(table, scope) + key,
      jsonEncode(value),
    )) {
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

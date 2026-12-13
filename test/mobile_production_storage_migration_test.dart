import 'dart:convert';
import 'dart:io';

import 'package:feedtrack_fluttermobile/offline/offline_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';

class _SchemaRecorder extends Fake implements Database {
  final statements = <String>[];

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) async {
    statements.add(sql);
  }
}

void main() {
  test('SQLite version 2 adds only the journal and fresh databases create the same schema', () async {
    final old = _SchemaRecorder();
    final upgrade = _SchemaRecorder();
    final current = _SchemaRecorder();
    expect(SqliteOfflineStorage.schemaVersion, 2);
    await SqliteOfflineStorage.createSchema(old, 1);
    await SqliteOfflineStorage.upgradeSchema(upgrade, 1, 2);
    await SqliteOfflineStorage.createSchema(current, 2);
    expect(old.statements.map((sql) => sql.split(' ')[2]), [
      'snapshots',
      'operations',
      'metadata',
    ]);
    expect(upgrade.statements, hasLength(1));
    expect(
      upgrade.statements.single,
      startsWith('CREATE TABLE productionLifecycleOperations '),
    );
    expect(
      upgrade.statements.single,
      contains('PRIMARY KEY (scope, record_key)'),
    );
    expect(current.statements, [...old.statements, ...upgrade.statements]);
    await SqliteOfflineStorage.upgradeSchema(upgrade, 2, 2);
    expect(upgrade.statements, hasLength(1));

    // The opt-in run executes the same DDL in a real desktop SQLite engine.
    const php = String.fromEnvironment('FEEDTRACK_SQLITE_FIXTURE_PHP');
    if (php.isEmpty) return;
    final result = await Process.run(php, [
      '-r',
      r'''
$db = new PDO('sqlite::memory:', options: [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);
foreach (json_decode(base64_decode($argv[1])) as $sql) $db->exec($sql);
$db->exec('PRAGMA user_version = 1');
$legacy = ['snapshots' => 'inventory', 'operations' => 'legacy-batch', 'metadata' => 'production_offline_readiness_v1'];
foreach ($legacy as $table => $value) {
    $db->prepare("INSERT INTO $table VALUES (?, ?, ?, ?)")->execute(['fixture', $value, $value, 'saved']);
}
$db->beginTransaction();
foreach (json_decode(base64_decode($argv[2])) as $sql) $db->exec($sql);
$db->exec('PRAGMA user_version = 2');
$db->commit();
foreach ($legacy as $table => $value) {
    $row = $db->query("SELECT * FROM $table")->fetch(PDO::FETCH_ASSOC);
    if ($row !== ['scope' => 'fixture', 'record_key' => $value, 'value' => $value, 'updated_at' => 'saved']) exit(1);
}
if ((int) $db->query('PRAGMA user_version')->fetchColumn() !== 2) exit(2);
$insert = $db->prepare('INSERT INTO productionLifecycleOperations VALUES (?, ?, ?, ?)');
$insert->execute(['fixture', 'batch/1', 'journal', 'saved']);
$insert->execute(['another-scope', 'batch/1', 'another journal', 'saved']);
try { $insert->execute(['fixture', 'batch/1', 'duplicate', 'saved']); exit(3); }
catch (PDOException $error) { if ($error->getCode() !== '23000') throw $error; }
echo 'SQLite preserved snapshots, operations, and metadata. The scoped journal key is unique.';
''',
      base64Encode(utf8.encode(jsonEncode(old.statements))),
      base64Encode(utf8.encode(jsonEncode(upgrade.statements))),
    ]);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    expect(
      result.stdout,
      contains('SQLite preserved snapshots, operations, and metadata.'),
    );
  });
}

import 'dart:io';

import 'package:drift/native.dart';
import 'package:finance_copilot/database/database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;

/// The database of a release opens in this one with the tables, columns and
/// indexes of a new database. Each fixture in test/fixtures/release_schemas is
/// the database a new install of a release created, as `sqlite3 .dump` wrote
/// it.
void main() {
  const fixtures = 'test/fixtures/release_schemas';
  final versions = [
    for (final f in Directory(fixtures).listSync())
      if (f.path.endsWith('.sql')) int.parse(p.basenameWithoutExtension(f.path).substring(1)),
  ]..sort();

  late Directory dir;

  setUp(() async => dir = await Directory.systemTemp.createTemp('fc_release_schemas_'));
  tearDown(() => dir.delete(recursive: true));

  /// A database file holding the fixture of schema [version].
  String restore(int version) {
    final path = p.join(dir.path, 'release_v$version.db');
    final raw = sqlite.sqlite3.open(path);
    try {
      raw.execute(File(p.join(fixtures, 'v$version.sql')).readAsStringSync());
    } finally {
      raw.close();
    }
    return path;
  }

  /// Opens [db], running its upgrade, and reads the version it is at.
  Future<int> userVersion(AppDatabase db) async => (await db.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version');

  // Steps 22 and earlier added these by hand, without the NOT NULL a new
  // database gives them. Neither holds a null: intermediaries.id is the rowid,
  // and step 29 gave every asset an intermediary.
  const addedWithoutNotNull = {'intermediaries.id', 'assets.intermediary_id'};

  /// Each table with its columns, and each index with what it indexes, of the
  /// database file at [path].
  Map<String, String> shapeOf(String path) {
    final db = sqlite.sqlite3.open(path, mode: sqlite.OpenMode.readOnly);
    try {
      String columnsOf(String table) => ([
        for (final c in db.select('PRAGMA table_info("$table")'))
          [
            c['name'],
            c['type'],
            if (c['notnull'] == 1 && !addedWithoutNotNull.contains('$table.${c['name']}')) 'NOT NULL',
            if (c['pk'] != 0) 'PK${c['pk']}',
          ].join(' '),
      ]..sort()).join(', ');
      String keysOf(String index) => [
        for (final c in db.select('PRAGMA index_xinfo("$index")'))
          if (c['key'] == 1) '${c['name']}${c['desc'] == 1 ? ' DESC' : ''}',
      ].join(', ');
      return {
        for (final o in db.select(
          "SELECT type, name, tbl_name FROM sqlite_master WHERE type IN ('table', 'index') AND name NOT LIKE 'sqlite%'",
        ))
          '${o['type']} ${o['name']}': o['type'] == 'table'
              ? columnsOf(o['name'] as String)
              : '${o['tbl_name']}(${keysOf(o['name'] as String)})',
      };
    } finally {
      db.close();
    }
  }

  /// The shape of a new database.
  Future<Map<String, String>> newShape() async {
    final path = p.join(dir.path, 'new.db');
    final db = AppDatabase.forTesting(NativeDatabase(File(path)));
    await userVersion(db);
    await db.close();
    return shapeOf(path);
  }

  test('the fixtures hold the schemas of v0.1.38 to v1.9.1', () {
    expect(versions, containsAll([17, 18, 19, 20, 22, 23, 24, 25, 26, 28, 32, 40, 43, 46, 47, 48, 50]));
  });

  for (final version in versions) {
    test('a database of schema v$version opens with the tables, columns and indexes of a new one', () async {
      final path = restore(version);
      final db = AppDatabase.forTesting(NativeDatabase(File(path)));
      expect(await userVersion(db), db.schemaVersion);
      await db.close();

      expect(shapeOf(path), await newShape());
    });
  }

  test('a database of schema v40 keeps its data through the upgrade', () async {
    final path = restore(40);
    final raw = sqlite.sqlite3.open(path);
    try {
      raw.execute('''
        INSERT INTO intermediaries (id, name) VALUES (1, 'Bank');
        INSERT INTO accounts (id, name, intermediary_id) VALUES (1, 'Current', 1);
        INSERT INTO transactions (account_id, operation_date, value_date, amount, description)
          VALUES (1, 1767225600, 1767312000, -12.5, 'GROCERY STORE');
        INSERT INTO assets (id, name, asset_type, intermediary_id, valuation_method, include_in_net_worth)
          VALUES (1, 'Fund', 'stockEtf', 1, 'marketPrice', 0);
        INSERT INTO import_configs (account_id, mappings_json) VALUES (1, '{"date":"Data"}');
      ''');
    } finally {
      raw.close();
    }

    final db = AppDatabase.forTesting(NativeDatabase(File(path)));
    final tx = await db.select(db.transactions).getSingle();
    expect(
      (tx.accountId, tx.valueDate, tx.amount, tx.description, tx.merchantKey),
      (1, DateTime.fromMillisecondsSinceEpoch(1767312000 * 1000), -12.5, 'GROCERY STORE', null),
    );
    expect((await db.select(db.assets).getSingle()).includeInSavings, isFalse);
    final config = await db.select(db.importConfigs).getSingle();
    expect((config.accountId, config.scope, config.mappingsJson), (1, 'transaction', '{"date":"Data"}'));
    await db.close();
  });

  test('a database of schema v40 whose upgrade stopped after step 41 completes it on the next start', () async {
    // The upgrade runs outside a transaction: when a failure stops it, the
    // steps it ran stay and so does the version it started from, so the next
    // start runs them again. The upgrades of v1.7.0 to v1.9.1 stopped on these
    // databases at the end of step 41, creating an index on a column step 50
    // adds.
    final path = restore(40);
    final stopped = _UpgradeStoppedAt(NativeDatabase(File(path)), 'ALTER TABLE assets RENAME COLUMN include_in_net_worth');
    await expectLater(userVersion(stopped), throwsA(isA<_UpgradeStopped>()));
    await stopped.close();

    final db = AppDatabase.forTesting(NativeDatabase(File(path)));
    expect(await userVersion(db), db.schemaVersion);
    await db.close();

    expect(shapeOf(path), await newShape());
  });
}

/// The app database, with an upgrade a failure stops at the first statement
/// starting with [stopAt].
class _UpgradeStoppedAt extends AppDatabase {
  _UpgradeStoppedAt(super.e, this.stopAt) : super.forTesting();

  final String stopAt;

  @override
  Future<void> customStatement(String statement, [List<dynamic>? args]) async {
    if (statement.startsWith(stopAt)) throw const _UpgradeStopped();
    return super.customStatement(statement, args);
  }
}

class _UpgradeStopped implements Exception {
  const _UpgradeStopped();
}

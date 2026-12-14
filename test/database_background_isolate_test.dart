// The app's database file is opened on a background isolate: every
// statement runs there, so a long query or a slow disk never stalls a frame.
// Pins that everything the app does with its database still works across that
// boundary — schema creation, the manual-edit record (manual and automatic
// writes told apart), live queries, snapshots and merges — and that a closed
// database file is deleted together with its journal, the delete retried
// while the closing connection still holds the file (Windows refuses to
// delete an open file).
import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/manual_edit_tracker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  late Directory dir;

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('fc_isolate_db_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      pathProvider,
      (call) async => call.method == 'getTemporaryDirectory' ? p.join(dir.path, 'tmp') : null,
    );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(pathProvider, null);
    await dir.delete(recursive: true);
  });

  /// The app's database on [name] in the test folder, as the app opens it.
  AppDatabase open(String name) {
    final db = AppDatabase.forTesting(openDatabaseFile(File(p.join(dir.path, name))), manualEdits: ManualEditTracker());
    addTearDown(db.close);
    return db;
  }

  test('the schema is created, and a write waiting for a locked file waits', () async {
    final db = open('app.db');

    await db.into(db.intermediaries).insert(IntermediariesCompanion.insert(name: 'Broker'));

    expect((await db.select(db.intermediaries).get()).map((i) => i.name), ['Broker']);
    expect((await db.customSelect('PRAGMA busy_timeout').getSingle()).data.values.single, 5000);
  });

  test('manual and automatic writes are still told apart', () async {
    final db = open('app.db');

    await automaticWrites(() => db.into(db.intermediaries).insert(IntermediariesCompanion.insert(name: 'Synced')));
    expect(await db.lastManualEdit(), isNull, reason: 'a write inside automaticWrites is no edit');

    await db.into(db.intermediaries).insert(IntermediariesCompanion.insert(name: 'Typed'));
    expect(await db.lastManualEdit(), isNotNull);
  });

  test('a live query sees the writes', () async {
    final db = open('app.db');
    final names = <List<String>>[];
    final seen = Completer<void>();
    final subscription = db.select(db.intermediaries).watch().listen((rows) {
      names.add([for (final r in rows) r.name]);
      if (rows.isNotEmpty && !seen.isCompleted) seen.complete();
    });
    addTearDown(subscription.cancel);

    await db.into(db.intermediaries).insert(IntermediariesCompanion.insert(name: 'Broker'));
    await seen.future.timeout(const Duration(seconds: 5));

    expect(names.last, ['Broker']);
  });

  test('a snapshot is a standalone file another database merges', () async {
    final source = open('source.db');
    await source.into(source.intermediaries).insert(IntermediariesCompanion.insert(name: 'From the snapshot'));

    final snapshot = await source.snapshotToTempFile();
    expect(AppDatabase.readSnapshotFacts(snapshot).schemaVersion, source.schemaVersion);

    final target = open('target.db');
    await automaticWrites(() => target.mergeFromAttachedDb(snapshot));

    expect((await target.select(target.intermediaries).get()).map((i) => i.name), ['From the snapshot']);
  });

  group('deleteFile', () {
    test('deletes a closed database and its journal', () async {
      final db = AppDatabase.forTesting(openDatabaseFile(File(p.join(dir.path, 'app.db'))));
      await db.into(db.intermediaries).insert(IntermediariesCompanion.insert(name: 'Broker'));
      await db.close();
      final file = File(p.join(dir.path, 'app.db'));
      final journal = File('${file.path}-journal')..writeAsStringSync('left by a crash');

      await AppDatabase.deleteFile(file);

      expect(file.existsSync(), isFalse);
      expect(journal.existsSync(), isFalse, reason: 'it would be replayed onto the next database of that name');
    });

    test('a refused delete is tried again until it succeeds', () async {
      final folder = Directory(p.join(dir.path, 'held'))..createSync();
      final file = File(p.join(folder.path, 'app.db'))..writeAsStringSync('db');
      Process.runSync('chmod', ['555', folder.path]);
      // The connection lets go of the file a moment later.
      Timer(const Duration(milliseconds: 300), () => Process.runSync('chmod', ['755', folder.path]));

      await AppDatabase.deleteFile(file);

      expect(file.existsSync(), isFalse);
    }, skip: Platform.isWindows ? 'folder permissions are POSIX here' : false);

    test('a delete still refused after its patience fails', () async {
      final folder = Directory(p.join(dir.path, 'held'))..createSync();
      final file = File(p.join(folder.path, 'app.db'))..writeAsStringSync('db');
      Process.runSync('chmod', ['555', folder.path]);
      addTearDown(() => Process.runSync('chmod', ['755', folder.path]));

      await expectLater(AppDatabase.deleteFile(file, patience: const Duration(milliseconds: 300)), throwsA(isA<FileSystemException>()));
      expect(file.existsSync(), isTrue);
    }, skip: Platform.isWindows ? 'folder permissions are POSIX here' : false);
  });
}

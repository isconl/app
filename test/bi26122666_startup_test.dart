import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/api/client.dart';
import 'package:isconl/data/db.dart';
import 'package:isconl/data/modules.dart';
import 'package:isconl/data/store.dart';
import 'package:isconl/services/start_times.dart';
import 'package:isconl/util/big_json.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// BI26122666 (Sconl, 25 Dec 2026: "the whole app is starting to feel sluggish, especially on startup").
/// Set BENCH=1 to print timings on a library the size of his (1,500 modules of about 40 KB).
Future<AppDb> _open(String path) async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfi.openDatabase(path);
  await db.execute('CREATE TABLE IF NOT EXISTS snapshots (key TEXT PRIMARY KEY, json TEXT NOT NULL, fetched_at INTEGER NOT NULL)');
  return AppDb.forTesting(db, progressReady: true);
}

ModuleLibrary _library(AppDb db) {
  final api = ApiClient(baseUrl: '');
  return ModuleLibrary(db, Store(db, () => api), () => api);
}

Map<String, dynamic> _lesson(int i, {int kb = 40}) => {
      'rev': 'r$i',
      'blocks': [for (var k = 0; k < kb; k++) {'t': 'p', 'text': 'word ' * 200}],
    };

void main() {
  test('downloaded modules from an older version are found, and their revisions kept for the next start', () async {
    final db = await _open(inMemoryDatabasePath);
    for (var i = 0; i < 90; i++) {
      await db.raw.insert('snapshots', {'key': 'lesson:c/m$i.md', 'json': jsonEncode(_lesson(i, kb: 1)), 'fetched_at': i});
    }
    await db.raw.insert('snapshots', {'key': 'lesson:c/broken.md', 'json': '{', 'fetched_at': 1});
    await db.putSnapshot('learning', {'courses': []});
    var lib = _library(db);
    await lib.load();
    expect(lib.downloadedCount, 91, reason: 'a module that is on the phone never reads as absent');
    expect(lib.localRevisions['c/m7.md'], 'r7');

    // The next start reads no body at all: one changed behind its back still shows the kept revision.
    await db.raw.update('snapshots', {'json': '{}'}, where: 'key = ?', whereArgs: ['lesson:c/m7.md']);
    lib = _library(db);
    await lib.load();
    expect(lib.localRevisions['c/m7.md'], 'r7');

    // A fresh copy brings its own revision, and a deleted one is gone.
    await db.putSnapshot('lesson:c/m7.md', _lesson(700, kb: 1));
    await db.deleteSnapshot('lesson:c/m8.md');
    lib = _library(db);
    await lib.load();
    expect(lib.localRevisions['c/m7.md'], 'r700');
    expect(lib.localRevisions.containsKey('c/m8.md'), isFalse);
    expect(lib.downloadedCount, 90);
    await db.raw.close();
  });

  test('a large body reads the same off the screen thread', () async {
    final body = _lesson(1, kb: 200);
    final text = jsonEncode(body);
    expect(text.length, greaterThan(kBigJson));
    expect(await decodeJson(text), body);
    final line = await decodeSyncLine(jsonEncode({'key': 'learning', 'status': 200, 'body': body})) as Map;
    expect(line['body'], body);
    expect(jsonDecode(line[bodyTextKey] as String), body);
    await expectLater(decodeJson('$text}'), throwsFormatException);
  });

  test('a second reader of a stored space waits for the first one', () async {
    final db = await _open(inMemoryDatabasePath);
    await db.putSnapshot('ideas', {'ideas': [1]});
    final snap = Store(db, () => ApiClient(baseUrl: '')).ideas;
    snap.hydrate().ignore();
    await snap.hydrate();
    expect(snap.value, {'ideas': [1]});
    await db.raw.close();
  });

  test('opening times are kept on the phone, the last twenty', () async {
    final db = await _open(inMemoryDatabasePath);
    await db.putSnapshot('start_times', [for (var i = 0; i < 25; i++) {'screen': 900, 'library': 1500}]);
    final t = StartTimes.fresh()..begin();
    t.firstScreen();
    await t.libraryIn(db);
    expect(t.opens, hasLength(StartTimes.keep));
    expect(t.opens.last['library'], t.libraryMs);
    expect(StartTimes.median([5, 1, 9]), 5);
    await db.raw.close();
  });

  test('timing on a library of 1,500 modules', () async {
    final dir = await Directory.systemTemp.createTemp('startup');
    final path = '${dir.path}/b.db';
    var db = await _open(path);
    final b = db.raw.batch();
    for (var i = 0; i < 1500; i++) {
      b.insert('snapshots', {'key': 'lesson:c${i % 60}/m$i.md', 'json': jsonEncode(_lesson(i)), 'fetched_at': i});
    }
    await b.commit(noResult: true);
    for (final run in ['first open', 'second open']) {
      await db.raw.close();
      db = await _open(path);
      final lib = _library(db);
      final w = Stopwatch()..start();
      await lib.load();
      // ignore: avoid_print
      print('$run: library ready in ${w.elapsedMilliseconds} ms, ${lib.downloadedCount} modules');
    }
    await db.raw.close();
    await dir.delete(recursive: true);
  }, skip: Platform.environment['BENCH'] != '1' ? 'BENCH=1 to run' : false, timeout: const Timeout(Duration(minutes: 5)));
}

// BI26122415 (Sconl, 24 Dec 2026): Words opens at once from what the phone keeps, with no connection, and draws only
// what is in view; modules are indexed off the screen's thread and only when their saved copy changed.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/console/console_mode.dart' show ConsoleKeyValue;
import 'package:isconl/data/db.dart';
import 'package:isconl/ui/views/vocabulary_view.dart';
import 'package:isconl/features/spark/data/study_search.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Kv implements ConsoleKeyValue {
  final Map<String, String> m = {};
  int writes = 0;
  @override
  Future<String?> read(String key) async => m[key];
  @override
  Future<void> write(String key, String value) async {
    writes++;
    m[key] = value;
  }
}

ModuleDoc _doc(String term, String meaning) =>
    ModuleDoc('c', 'm.md', 'M', [Para(0, '', '$term is used here.')], [GlossTerm(term, meaning, usage: '$term is used here.')], 1);

void main() {
  setUpAll(sqfliteFfiInit);

  test('the kept words come back with no module on the phone', () async {
    final kv = _Kv();
    final first = VocabCache.forTesting();
    await first.attach(kv);
    first.listFor([_doc('Margin', 'What you keep')]);
    await Future<void>.delayed(Duration.zero);

    final restarted = VocabCache.forTesting();
    await restarted.attach(kv);
    final words = restarted.listFor(const []);
    expect(words.single.term, 'Margin');
    expect(words.single.meaning, 'What you keep');
    expect(words.single.usage, 'Margin is used here.');
  });

  test('nothing is saved over the kept words before they are read', () async {
    final kv = _Kv();
    final c = VocabCache.forTesting();
    expect(c.listFor([_doc('Margin', 'x')]), isEmpty);
    expect(kv.writes, 0);
    await c.attach(kv);
    expect(c.listFor([_doc('Margin', 'x')]), hasLength(1));
  });

  test('a redraw does no work again; a changed meaning is saved', () async {
    final kv = _Kv();
    final c = VocabCache.forTesting();
    await c.attach(kv);
    final docs = [_doc('Margin', 'old')];
    final a = c.listFor(docs);
    expect(identical(a, c.listFor(docs)), isTrue);
    expect(kv.writes, 1);
    expect(c.listFor([_doc('Margin', 'new')]).single.meaning, 'new');
    expect(kv.writes, 2);
  });

  test('the index takes in new and refreshed modules, drops removed ones, and survives a damaged one', () async {
    final raw = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(
            version: 1,
            onCreate: (d, _) => d.execute('CREATE TABLE snapshots (key TEXT PRIMARY KEY, json TEXT NOT NULL, fetched_at INTEGER NOT NULL)')));
    Future<void> put(String key, String content, int at) => raw.insert(
        'snapshots', {'key': 'lesson:c/$key', 'json': jsonEncode({'title': key, 'content': content}), 'fetched_at': at},
        conflictAlgorithm: ConflictAlgorithm.replace);
    await put('a.md', '# A\n\nThe [[margin|what you keep]] matters. More.', 1);
    await raw.insert('snapshots', {'key': 'lesson:c/bad.md', 'json': '{broken', 'fetched_at': 1});
    final db = AppDb.forTesting(raw);
    final index = StudyIndex.live();
    var told = 0;
    index.addListener(() => told++);

    await index.ensureBuilt(db);
    expect(index.ready, isTrue);
    expect(index.docs.single.terms.single.definition, 'what you keep');
    expect(index.docs.single.terms.single.usage, 'The margin matters.');
    expect(told, 1);

    await index.ensureBuilt(db);
    expect(told, 1, reason: 'nothing changed, nothing redrawn');

    // The same number of modules, one of them refreshed: the old index missed this.
    await put('a.md', '# A\n\nThe [[margin|profit kept]] matters.', 2);
    await index.ensureBuilt(db);
    expect(index.docs.single.terms.single.definition, 'profit kept');

    await raw.delete('snapshots', where: 'key = ?', whereArgs: ['lesson:c/a.md']);
    await index.ensureBuilt(db);
    expect(index.docs, isEmpty);
    await raw.close();
  });

  testWidgets('of a thousand words only the ones in view are drawn', (t) async {
    final docs = [
      ModuleDoc('c', 'm.md', 'M', const [], [for (var i = 0; i < 1000; i++) GlossTerm('Word $i', 'Meaning $i', usage: '')], 0),
    ];
    await t.pumpWidget(MaterialApp(home: Scaffold(body: VocabularyView(docs: docs, now: DateTime(2026, 12, 24)))));
    expect(find.text('All 1000'), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right_rounded).evaluate().length, lessThan(40));
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/console/console_mode.dart' show ConsoleKeyValue;
import 'package:isconl/data/db.dart';
import 'package:isconl/features/spark/screens/learning.dart' show NotesAndWords, NotesWordsButton;
import 'package:isconl/ui/views/vocabulary_view.dart';
import 'package:isconl/util/markdown.dart';
import 'package:isconl/features/spark/data/study_search.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Kv implements ConsoleKeyValue {
  final Map<String, String> m = {};
  @override
  Future<String?> read(String key) async => m[key];
  @override
  Future<void> write(String key, String value) async => m[key] = value;
}

Future<AppDb> _db(Map<String, String> modules) async {
  final raw = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
      options: OpenDatabaseOptions(
          singleInstance: false,
          version: 1,
          onCreate: (d, _) => d.execute('CREATE TABLE snapshots (key TEXT PRIMARY KEY, json TEXT NOT NULL, fetched_at INTEGER NOT NULL)')));
  final b = raw.batch();
  modules.forEach((k, v) => b.insert('snapshots', {'key': 'lesson:$k', 'json': jsonEncode({'title': k, 'content': v}), 'fetched_at': 1}));
  await b.commit(noResult: true);
  return AppDb.forTesting(raw);
}

void main() {
  setUpAll(sqfliteFfiInit);
  tearDown(() {
    glossaryFallback = null;
    glossaryReady = null;
    NotesAndWords.words.value = false;
  });

  testWidgets('one switch between Notes and Words, naming what a tap shows', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Center(child: NotesWordsButton()))));
    expect(find.byTooltip('Show words'), findsOneWidget);
    expect(find.byIcon(Icons.translate_rounded), findsOneWidget);
    await t.tap(find.byKey(const Key('notes-words-switch')));
    await t.pump();
    expect(NotesAndWords.words.value, isTrue);
    expect(find.byTooltip('Show notes'), findsOneWidget);
    expect(find.byIcon(Icons.sticky_note_2_outlined), findsOneWidget);
    await t.tap(find.byKey(const Key('notes-words-switch')));
    await t.pump();
    expect(NotesAndWords.words.value, isFalse);
  });

  test('words are kept as modules arrive, and answer after a restart with no connection', () async {
    final db = await _db({'c/a.md': 'The [[profit margin|what you keep]] matters.', 'd/b.md': 'A [[proxy|a stand-in]].'});
    final kv = _Kv();
    final index = StudyIndex.live();
    await VocabCache.forTesting().attach(kv, index: index);
    await index.ensureBuilt(db, first: 'd');
    await Future<void>.delayed(Duration.zero);
    await db.raw.close();

    // Started again in flight mode: Words never opened, no module looked at.
    glossaryFallback = null;
    await VocabCache.forTesting().attach(kv);
    expect(glossaryLookup('Profit margins')?.definition, 'what you keep');
    expect(glossaryLookup('proxies')?.definition, 'a stand-in');
    expect(glossaryLookup('unknown'), isNull);
  });

  test('a second look waits for the one under way', () async {
    final db = await _db({'c/a.md': 'The [[margin|kept]] matters.'});
    final index = StudyIndex.live();
    index.ensureBuilt(db).ignore();
    await index.ensureBuilt(db);
    expect(index.docs, hasLength(1));
    await db.raw.close();
  });

  testWidgets('a tap before the kept words are read still opens the meaning', (t) async {
    glossaryReady = () async => glossaryFallback = (term) => GlossTerm(term, 'what you keep');
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Markdown('The [[margin]] matters.'))));
    await t.tap(find.byKey(const Key('jargon-bare')));
    await t.pumpAndSettle();
    expect(find.textContaining('what you keep'), findsOneWidget);
  });

  test('time to open a term', () async {
    final db = await _db({for (var i = 0; i < 1500; i++) 'c${i ~/ 15}/m$i.md': 'The [[term $i|meaning $i]] matters. ${'Plain words here. ' * 2000}'});
    final sw = Stopwatch()..start();
    final index = StudyIndex.live();
    final kv = _Kv();
    final keep = VocabCache.forTesting();
    await keep.attach(kv, index: index);
    await index.ensureBuilt(db);
    // ignore: avoid_print
    print('first word after a start, before (index every module): ${sw.elapsedMilliseconds} ms');
    glossaryFallback = null;
    sw.reset();
    await VocabCache.forTesting().attach(kv);
    expect(glossaryLookup('term 1499'), isNotNull);
    // ignore: avoid_print
    print('after (kept words): ${sw.elapsedMicroseconds / 1000} ms');
    sw.reset();
    for (var i = 0; i < 200; i++) {
      for (final d in index.docs) {
        for (final x in d.terms) {
          if (glossaryKey(x.term) == 'term 1499') break;
        }
      }
    }
    // ignore: avoid_print
    print('one lookup, before: ${sw.elapsedMicroseconds / 200} us');
    glossaryLookup('term 1499', docs: index.docs);
    sw.reset();
    for (var i = 0; i < 200; i++) {
      glossaryLookup('term 1499', docs: index.docs);
    }
    // ignore: avoid_print
    print('one lookup, after: ${sw.elapsedMicroseconds / 200} us');
    await db.raw.close();
  }, skip: Platform.environment['BENCH'] != '1');
}

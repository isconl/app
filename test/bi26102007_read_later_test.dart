import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/data/read_later.dart';
import 'package:isconl/ui/views/read_later.dart';

import 'support/test_services.dart';

/// BI26102007: Read later, the app half.
void main() {
  final list = {
    'ok': true,
    'items': [
      {'id': 'rl1', 'source': 'module', 'ref': 'sconl-real-talk/30_rest.md', 'title': 'Rest Counts', 'savedAt': '2026-12-15T10:00:00Z', 'readAt': null},
      {'id': 'rl2', 'source': 'web', 'ref': 'https://example.com/a', 'title': 'A page', 'savedAt': '2026-12-16T10:00:00Z', 'readAt': null},
      {'id': 'rl3', 'source': 'slate', 'ref': 'ESTATE.md', 'title': 'Estate', 'savedAt': '2026-12-14T10:00:00Z', 'readAt': '2026-12-15T20:00:00Z'},
    ],
  };

  test('unread first, newest saved first; read ones after', () {
    expect(readLaterItems(list).map((i) => i.id), ['rl2', 'rl1', 'rl3']);
    expect(readLaterUnread(list), 2);
  });

  test('a module ref splits into course and file; a deck ref into kind and id', () {
    final m = readLaterItems(list).firstWhere((i) => i.id == 'rl1');
    expect(m.course, 'sconl-real-talk');
    expect(m.file, '30_rest.md');
    final d = ReadLaterItem.from({'id': 'x', 'source': 'deck', 'ref': 'board:b12', 'title': 'Board'});
    expect(d.deckKind, 'board');
    expect(d.deckId, 'b12');
  });

  test('web addresses match with the host lowercased and the fragment dropped', () {
    expect(readLaterKey('web', 'https://Example.COM/a#top'), readLaterKey('web', 'https://example.com/a'));
    expect(readLaterFind(list, 'web', 'https://EXAMPLE.com/a#x')?.id, 'rl2');
  });

  test('a local save shows at once, waiting to sync, and never twice', () {
    final once = readLaterAddLocal(list, source: 'deck', ref: 'draft:d1', title: 'Draft', now: DateTime.utc(2026, 12, 16, 22));
    final items = readLaterItems(once);
    expect(items.first.ref, 'draft:d1');
    expect(items.first.queued, isTrue);
    final twice = readLaterAddLocal(once, source: 'deck', ref: 'draft:d1', title: 'Draft');
    expect(readLaterItems(twice).length, items.length);
    expect(readLaterUnread(twice), 3);
  });

  test('marking read and unread again patches the list', () {
    final read = readLaterMarkLocal(list, id: 'rl2', read: true, now: DateTime.utc(2026, 12, 16, 22));
    expect(readLaterUnread(read), 1);
    final again = readLaterMarkLocal(read, id: 'rl2', read: false);
    expect(readLaterUnread(again), 2);
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 4; i++) {
      await t.pump();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    }
  }

  Future<AppServices> pump(WidgetTester tester, Widget child, {bool online = false}) async {
    tester.view.physicalSize = const Size(420, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final services = (await tester.runAsync(() => buildTestServices(ScriptedApi({'/api/read-later': list}), online: online)))!;
    await tester.pumpWidget(AppScope(services: services, child: MaterialApp(home: child)));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    return services;
  }

  testWidgets('the list shows unread and read sections', (tester) async {
    final services = await pump(tester, const ReadLaterScreen());
    await tester.runAsync(() => services.mutations.readLater.refresh());
    await settle(tester);
    expect(find.text('TO READ (2)'), findsOneWidget);
    expect(find.text('READ (1)'), findsOneWidget);
    expect(find.text('Rest Counts'), findsOneWidget);
  });

  testWidgets('saving offline queues the write in the outbox and shows the item at once', (tester) async {
    final services = await pump(tester, const Scaffold(body: Center(child: ReadLaterButton(source: 'slate', ref: 'RENAMES.md', title: 'Renames'))));
    await settle(tester);
    await tester.runAsync(() async => tester.tap(find.byKey(const Key('read-later-save'))));
    await settle(tester);
    final saved = readLaterFind(services.mutations.readLater.value, 'slate', 'RENAMES.md');
    expect(saved, isNotNull);
    expect(saved!.queued, isTrue);
    expect(services.outbox.pending, 1);
    expect(find.byIcon(Icons.bookmark_rounded), findsOneWidget);
  });

  test('BI26102009: the nudge names the newest unread item, at the chosen hour, today or tomorrow', () {
    final early = readLaterNudge(list, DateTime(2026, 12, 16, 18), 20 * 60)!;
    expect(early.at, DateTime(2026, 12, 16, 20));
    expect(early.title, '2 things saved to read');
    expect(early.body, 'A page, and 1 more');
    expect(readLaterNudge(list, DateTime(2026, 12, 16, 21), 20 * 60)!.at, DateTime(2026, 12, 17, 20));
    final allRead = readLaterMarkLocal(readLaterMarkLocal(list, id: 'rl1', read: true), id: 'rl2', read: true);
    expect(readLaterNudge(allRead, DateTime(2026, 12, 16, 18), 20 * 60), isNull);
  });

  test('BI26102008: a saved module, slate doc or deck item is kept under the key its reader opens', () {
    expect(readLaterCacheTarget('module', 'c1/03 heart.md')!.path, '/api/learning/lesson?course=c1&file=03%20heart.md');
    expect(readLaterCacheTarget('module', 'c1/03 heart.md')!.id, 'c1/03 heart.md');
    expect(readLaterCacheTarget('slate', 'ESTATE.md')!.kind, 'slatedoc');
    expect(readLaterCacheTarget('deck', 'board:b1')!.path, '/api/deck/board/b1/items');
    expect(readLaterCacheTarget('deck', 'draft:d1')!.kind, 'deckdraft');
    expect(readLaterCacheTarget('web', 'https://a.io'), isNull);
  });
}

// BI26122541: deck in the app. Every document loads past 200, a long PDF is drawn as he reads, a PDF that fails says so,
// opened documents read offline, and nothing widens who can open a document without his own tap.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/api/client.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/data/deck_docs.dart';
import 'package:isconl/data/deck_forms.dart';
import 'package:isconl/ui/views/channel_subs.dart';
import 'package:isconl/ui/views/deck_doc.dart';
import 'package:isconl/ui/views/deck_library.dart';
import 'package:isconl/ui/views/deck_live.dart';
import 'package:isconl/ui/views/deck_new.dart';

import 'support/test_services.dart';

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

class _Api extends ApiClient {
  _Api() : super(baseUrl: 'http://test', token: 'test');
  bool offline = false;
  Object? refuse;
  final posts = <(String, Map<String, dynamic>)>[];
  final answers = <String, dynamic>{};
  @override
  Future<dynamic> getJson(String path, {bool cold = false, bool stored = true}) async {
    if (offline) throw OfflineException();
    return answers[path.split('?').first] ?? <String, dynamic>{};
  }

  @override
  Future<dynamic> postJson(String path, Map<String, dynamic> body, {bool cold = false, bool queueIfOffline = true}) async {
    if (offline && !queueIfOffline) throw OfflineException();
    posts.add((path, body));
    if (refuse != null) throw refuse!;
    if (path == '/api/deck/app/new') return {'ok': true, 'document': {'id': 'd1', 'title': body['title']}};
    return offline ? ApiClient.queuedAnswer : {'ok': true};
  }
}

class _Pages extends DeckPdfSource {
  _Pages(super.api, this.total, {this.fail});
  final int total;
  final Object? fail;
  final drawn = <(int, int)>[];
  @override
  Future<({String path, bool old})> open(String id, int rev) async => fail != null ? throw fail! : (path: '/x.pdf', old: false);
  @override
  Future<({int total, List<Uint8List> pages})?> draw(String path, {required int first, required int pages, required int width}) async {
    drawn.add((first, width));
    return (total: total, pages: [for (var i = first; i < total && i < first + pages; i++) _png]);
  }
}

Map<String, dynamic> _docs(int n) => {
      'total': n,
      'documents': [
        for (var i = 0; i < n; i++)
          {
            'id': 'd$i', 'title': 'Paper $i', 'space': i.isEven ? 'sconl' : 'wabba', 'folder': i % 10 == 0 ? 'Offers' : '', 'rev': 2,
            'sent': i == 3 ? 'pending_send' : 'draft', 'visibility': i == 5 ? 'unlisted' : 'private', 'link': i == 5 ? 'https://deck.test/d/x' : '',
            'updated': DateTime(2026, 12, 25).subtract(Duration(minutes: i)).toIso8601String(),
          },
      ],
    };

Future<(AppServices, _Api)> _pump(WidgetTester t, Widget Function() view, {int docs = 230, _Api? api}) async {
  t.view.physicalSize = const Size(420, 900);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  addTearDown(() => DeckPdfSource.forTesting = null);
  final a = api ?? _Api();
  a.answers['/api/deck/app/library'] ??= _docs(docs);
  final s = (await t.runAsync(() => buildTestServices(a, online: false)))!;
  s.store.deckLibrary.value = _docs(docs);
  await t.pumpWidget(AppScope(services: s, child: MaterialApp(home: view())));
  await _settle(t);
  return (s, a);
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await t.pump(const Duration(milliseconds: 300));
  }
}

Future<void> _end(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 11));
}

Map<String, dynamic> _doc({String visibility = 'private', bool editable = true}) => {
      'document': {'id': 'd1', 'title': 'Paper 1', 'space': 'wabba', 'rev': 2, 'visibility': visibility, 'link': visibility == 'private' ? '' : 'https://deck.test/d/x'},
      'content': '# Paper 1\n\nThe harbour opens at six.', 'source': '# Paper 1', 'editable': editable,
      'versions': [{'rev': 1, 'version': '0.1.0'}, {'rev': 2, 'version': '0.1.1'}],
      'comments': [{'id': 'n1', 'text': 'tighten this', 'done': false}],
    };

void main() {
  test('activity is newest first and says edited or sent', () {
    final lib = DeckLibrary.parse({'documents': [
      {'id': 'a', 'title': 'A', 'updated': '2026-12-20T08:00:00Z'},
      {'id': 'b', 'title': 'B', 'space': 'wabba', 'version': '1.0.0', 'sent': 'sent', 'updated': '2026-12-21T08:00:00Z'},
      {'id': 'c', 'title': 'No date'},
    ]});
    expect([for (final e in deckEvents(lib.docs)) '${e.id} ${e.detail}'], ['b sent · wabba · 1.0.0', 'a edited']);
  });

  test('do next restates the counts', () {
    expect(deckDoNext(waiting: 1, boardsWithWork: 1, stagedCards: 4), ['1 document is ready and waiting to send', '4 cards are staged on 1 board, ready to compose']);
    expect(deckDoNext(waiting: 0, boardsWithWork: 0, stagedCards: 0), isEmpty);
  });

  test('filters work together, and a file name is safe', () {
    final docs = DeckLibrary.parse(_docs(230)).docs;
    expect(const DeckFilter(space: 'wabba').apply(docs).length, 115);
    expect(const DeckFilter(space: 'sconl', folder: 'Offers').apply(docs).length, 23);
    expect(const DeckFilter(sharing: 'shared').apply(docs).map((d) => d.id), ['d5']);
    expect(deckFileName('Offer: Q1 / 2027?'), 'Offer_Q1_2027.pdf');
    expect(deckRecentWith(['a', 'b', 'c'], 'b'), ['b', 'a', 'c']);
  });

  testWidgets('every document is there past 200, the count says so, and the last one can be reached', (t) async {
    await _pump(t, () => Scaffold(body: DeckLibraryView(filter: DeckFilterState())));
    expect(find.text('230 documents'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Paper 229'), 2000, scrollable: find.descendant(of: find.byKey(const Key('deck-documents')), matching: find.byType(Scrollable)), maxScrolls: 60);
    expect(find.text('Paper 229'), findsOneWidget);
    await _end(t);
  });

  testWidgets('a space filter shows its own count, and nothing matching offers every document again', (t) async {
    final f = DeckFilterState();
    await _pump(t, () => Scaffold(body: DeckLibraryView(filter: f)));
    f.value = const DeckFilter(space: 'wabba');
    await t.pump();
    expect(find.text('115 of 230 documents'), findsOneWidget);
    f.value = const DeckFilter(space: 'wabba', folder: 'Offers');
    await t.pump();
    await t.tap(find.byKey(const Key('deck-filter-clear')));
    await t.pump();
    expect(find.text('230 documents'), findsOneWidget);
    await _end(t);
  });

  testWidgets('Home continues where he left off, then what waits to be sent, then spaces', (t) async {
    final api = _Api();
    final (s, _) = await _pump(t, () => const SizedBox(), api: api);
    await t.runAsync(() => s.db.putSnapshot(deckRecentKey, ['d7', 'gone', 'd2']));
    t.view.physicalSize = const Size(600, 2600);
    await t.pumpWidget(AppScope(services: s, child: const MaterialApp(home: Scaffold(body: DeckChannelView()))));
    await _settle(t);
    expect(find.descendant(of: find.byKey(const Key('deck-continue')), matching: find.text('Paper 7')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('deck-waiting')), matching: find.text('Paper 3')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('deck-spaces')), matching: find.text('wabba')), findsOneWidget);
    await _end(t);
  });

  testWidgets('opening a private document by link warns first and needs its own tap', (t) async {
    final api = _Api()..answers['/api/deck/app/doc/d1'] = _doc();
    await _pump(t, () => const DeckDocScreen(id: 'd1', title: 'Paper 1'), api: api);
    expect(find.textContaining('The harbour opens at six', findRichText: true), findsWidgets);
    await t.tap(find.byKey(const Key('deck-copy-link')));
    await t.pumpAndSettle();
    expect(find.textContaining('Anyone who gets that link can read this document'), findsOneWidget);
    await t.tap(find.text('Leave it as it is'));
    await t.pumpAndSettle();
    expect(api.posts, isEmpty);
    await t.tap(find.byKey(const Key('deck-copy-link')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('deck-open-link')));
    await _settle(t);
    expect(api.posts.single.$1, '/api/deck/app/doc/d1/share');
    expect(api.posts.single.$2, {'visibility': 'unlisted'});
    await _end(t);
  });

  testWidgets('offline: an opened document still reads, a comment waits, and sharing does not', (t) async {
    final api = _Api()..answers['/api/deck/app/doc/d1'] = _doc();
    await _pump(t, () => const DeckDocScreen(id: 'd1', title: 'Paper 1'), api: api);
    api.offline = true;
    await t.tap(find.byKey(const Key('deck-view-2')));
    await t.pump();
    await t.tap(find.byKey(const Key('deck-comment-add')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('deck-ask')), 'check the date');
    await t.tap(find.byKey(const Key('deck-ask-ok')));
    await _settle(t);
    expect(api.posts.single.$1, '/api/deck/app/doc/d1/comment');
    await t.tap(find.byKey(const Key('deck-copy-link')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('deck-open-link')));
    await _settle(t);
    expect(api.posts.length, 1, reason: 'opening a document to others never waits in a queue');
    await _end(t);
  });

  testWidgets('a 45 page PDF: small pages for all, big pages only near the one he is on, and a jump', (t) async {
    final api = _Api()..answers['/api/deck/app/doc/d1'] = _doc();
    late _Pages pages;
    DeckPdfSource.forTesting = (a) => pages = _Pages(a, 45);
    await _pump(t, () => const DeckDocScreen(id: 'd1', title: 'Paper 1', pdf: true), api: api);
    expect(find.text('1 of 45'), findsOneWidget);
    expect(pages.drawn.where((d) => d.$2 == 200).map((d) => d.$1), [0, 20, 40]);
    expect(pages.drawn.where((d) => d.$2 > 1000).length, lessThan(3));
    await t.scrollUntilVisible(find.byKey(const Key('deck-thumb-30')), 300, scrollable: find.descendant(of: find.byKey(const Key('deck-thumbs')), matching: find.byType(Scrollable)));
    await t.tap(find.byKey(const Key('deck-thumb-30')));
    await _settle(t);
    expect(find.text('31 of 45'), findsOneWidget);
    expect(pages.drawn, contains((28, 1240)));
    await t.tap(find.byKey(const Key('deck-page-30')));
    await t.pumpAndSettle();
    expect(find.text('Page 31 of 45'), findsOneWidget);
    await _end(t);
  });

  testWidgets('a PDF deck cannot draw says why and offers the next step', (t) async {
    final api = _Api()..answers['/api/deck/app/doc/d1'] = _doc();
    DeckPdfSource.forTesting = (a) => _Pages(a, 0, fail: ApiException(422, 'table 2, row 3 would print cut short'));
    await _pump(t, () => const DeckDocScreen(id: 'd1', title: 'Paper 1', pdf: true), api: api);
    expect(find.textContaining('table 2, row 3'), findsOneWidget);
    expect(find.byKey(const Key('deck-pdf-web')), findsOneWidget);
    await _end(t);
  });

  testWidgets('search shows titles at once and then what the text says', (t) async {
    final api = _Api()..answers['/api/deck/app/search'] = {'results': [{'id': 'd9', 'snippet': 'a lantern in the harbour'}], 'missed': 2};
    await _pump(t, () => const DeckSearchScreen(), api: api);
    await t.enterText(find.byKey(const Key('space-search-field')), 'lantern');
    await t.pump(const Duration(milliseconds: 400));
    await _settle(t);
    expect(find.text('a lantern in the harbour'), findsOneWidget);
    expect(find.textContaining('2 documents still being read'), findsOneWidget);
    await _end(t);
  });

  // BI26122541, second release: a new document from a template.
  const templates = {
    'templates': [{'id': 'own:offer', 'title': 'Offer sheet', 'own': true}, {'id': 'deck:meeting-notes', 'title': 'Meeting Notes'}],
    'spaces': ['sconl', 'wabba'],
  };
  const notes = {
    'id': 'deck:meeting-notes', 'title': 'Meeting Notes',
    'fields': [
      {'name': 'date', 'label': 'Date', 'type': 'text', 'required': true},
      {'name': 'decisions', 'label': 'Decisions (one per line)', 'type': 'list', 'required': true},
      {'name': 'action_items', 'label': 'Action items (action | owner, one per line)', 'type': 'reasoned-list', 'keys': ['action', 'owner']},
    ],
  };

  test('a form gives deck the shapes it reads, and leaves out what is empty', () {
    final f = DeckForm.parse(notes);
    expect(f.fields.last.plainLabel, 'Action items');
    final values = {'date': ' 25 December ', 'decisions': 'One\n\n Two ', 'action_items': [{'action': 'Call', 'owner': ''}, {'action': '', 'owner': ' '}]};
    expect(f.content(values), {'date': '25 December', 'decisions': ['One', 'Two'], 'action_items': [{'action': 'Call', 'owner': ''}]});
    expect([for (final x in f.missing({'date': 'x'})) x.name], ['decisions']);
    expect(deckFormRef(), matches(RegExp(r'^[a-z0-9]{12}$')));
  });

  testWidgets('picks a template, says what is missing, keeps the form when deck refuses, then opens the document', (t) async {
    final api = _Api();
    api.answers['/api/deck/app/templates'] = templates;
    api.answers['/api/deck/app/templates/deck%3Ameeting-notes'] = notes;
    api.answers['/api/deck/app/doc/d1'] = _doc();
    final (s, _) = await _pump(t, () => const DeckNewScreen(), api: api);
    expect(find.text('Your templates'), findsOneWidget);
    await t.tap(find.text('Meeting Notes'));
    await _settle(t);
    Future<void> create() async {
      await t.ensureVisible(find.byKey(const Key('deck-create')));
      await t.tap(find.byKey(const Key('deck-create')));
      await _settle(t);
    }

    await create();
    expect(find.text('Decisions · needed'), findsOneWidget);
    expect(api.posts, isEmpty);
    await t.enterText(find.byKey(const Key('deck-new-title')), 'Monday call');
    await t.enterText(find.byKey(const Key('deck-field-date')), '25 December');
    await t.enterText(find.byKey(const Key('deck-field-decisions')), 'Ship it');
    await t.enterText(find.byKey(const Key('deck-field-action_items-0-action')), 'Call Joel');
    await t.ensureVisible(find.text('wabba'));
    await t.tap(find.text('wabba'));
    await t.pump();
    api.offline = true;
    await create();
    expect(find.textContaining('kept on this phone'), findsOneWidget);
    final kept = (await t.runAsync(() => s.db.getSnapshot(deckFormKey('deck:meeting-notes'))))!.$1 as Map;
    expect(kept['title'], 'Monday call');
    api.offline = false;
    await create();
    final (path, body) = api.posts.single;
    expect(path, '/api/deck/app/new');
    expect(body['ref'], kept['ref'], reason: 'a retry carries the same reference');
    expect([body['space'], body['template'], body['content']], ['wabba', 'deck:meeting-notes', {'date': '25 December', 'decisions': ['Ship it'], 'action_items': [{'action': 'Call Joel', 'owner': ''}]}]);
    expect(find.byType(DeckDocScreen), findsOneWidget);
    expect(find.byType(DeckFormScreen), findsNothing);
    expect(await t.runAsync(() => s.db.getSnapshot(deckFormKey('deck:meeting-notes'))), isNull);
    await _end(t);
  });

  testWidgets('a form left half done is there when he comes back, rows and all', (t) async {
    final api = _Api();
    api.answers['/api/deck/app/templates'] = templates;
    api.answers['/api/deck/app/templates/deck%3Ameeting-notes'] = notes;
    await _pump(t, () => const DeckNewScreen(), api: api);
    await t.tap(find.text('Meeting Notes'));
    await _settle(t);
    await t.ensureVisible(find.byKey(const Key('deck-row-add-action_items')));
    await t.tap(find.byKey(const Key('deck-row-add-action_items')));
    await t.pump();
    await t.enterText(find.byKey(const Key('deck-field-action_items-1-action')), 'Second');
    await t.tap(find.byKey(const Key('deck-row-remove-action_items-0')));
    await _settle(t);
    await t.pageBack();
    await _settle(t);
    await t.tap(find.text('Meeting Notes'));
    await _settle(t);
    expect(find.text('Second'), findsOneWidget);
    await _end(t);
  });
}

// BI26122571 (Sconl, 25 Dec 2026): deck's documents as "the most elegant and aesthetic 'file manager' for documents,
// organized well, even with a grid view, not just a generic list".
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/data/deck_docs.dart';
import 'package:isconl/data/deck_shelf.dart';
import 'package:isconl/data/tile_layouts.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/ui/views/deck_doc.dart';
import 'package:isconl/ui/views/deck_library.dart';
import 'package:isconl/ui/views/deck_shelf_view.dart';
import 'package:isconl/ui/widgets/deck_cover.dart';
import 'package:kit_ui/kit_ui.dart';

import 'support/test_services.dart';

Map<String, dynamic> _doc(String id, String title, {String space = 'sconl', String folder = '', String at = '2026-12-20T08:00:00Z', String sent = 'draft', String visibility = 'private', String kind = ''}) =>
    {'id': id, 'title': title, 'space': space, 'folder': folder, 'rev': 1, 'sent': sent, 'visibility': visibility, 'link': visibility == 'private' ? '' : 'https://deck.test/d/$id', 'updated': at, 'kind': kind};

final _docs = [
  _doc('a', 'Letter to the school'),
  _doc('b', 'Harbour offer', space: 'wabba', folder: 'Offers', visibility: 'unlisted'),
  _doc('c', 'Invoice 14', space: 'wabba', folder: 'Money', at: '2026-11-03T08:00:00Z', sent: 'pending_send'),
  _doc('d', 'Weekly work review', at: '2026-11-01T08:00:00Z'),
];

Future<AppServices> _pump(WidgetTester t, {DeckFilterState? filter, DeckFilter base = const DeckFilter(), List<Map<String, dynamic>>? docs, double text = 1}) async {
  t.view.physicalSize = const Size(390, 1500);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final data = {'total': (docs ?? _docs).length, 'documents': docs ?? _docs};
  final s = (await t.runAsync(() => buildTestServices(ScriptedApi({'/api/deck/app/library': data}), online: false)))!;
  s.store.deckLibrary.value = data;
  await t.pumpWidget(AppScope(
    services: s,
    child: MaterialApp(
      theme: buildTheme(),
      builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(text)), child: child!),
      home: Scaffold(body: DeckLibraryView(filter: filter ?? DeckFilterState(), base: base)),
    ),
  ));
  await _settle(t);
  return s;
}

class _First extends DeckPdfSource {
  _First(super.api, this.png);
  final Uint8List png;
  @override
  Future<({int total, List<Uint8List> pages})?> draw(String path, {required int first, required int pages, required int width}) async => (total: 1, pages: [png]);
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

void main() {
  setUp(() {
    for (final page in [DeckShelfPrefs.page, DeckShelfPrefs.pinsPage]) {
      TileLayouts.instance.set(page, false, const KitTileLayout());
    }
  });

  test('the kind comes from deck\'s word, then the title, then the folder', () {
    DeckKind of(Map<String, dynamic> d) => deckKindOf(DeckLibrary.parse({'documents': [d]}).docs.single);
    expect(of(_doc('1', 'Harbour', kind: 'one-pager')), DeckKind.onePager);
    expect(of(_doc('1', 'Offer catalogue')), DeckKind.catalogue);
    expect(of(_doc('1', 'Interview guide')), DeckKind.guide);
    expect(of(_doc('1', 'Harbour', folder: 'Offers')), DeckKind.quotation);
    expect(of(_doc('1', 'Harbour')), DeckKind.document);
  });

  test('groups by month, kind and space, each keeping the order given; by title there are no months', () {
    final docs = DeckLibrary.parse({'documents': _docs}).docs;
    List<String> names(DeckShelfPrefs p) => [for (final (n, d) in deckGroups(docs, p)) '$n ${[for (final x in d) x.id].join()}'];
    expect(names(const DeckShelfPrefs()), ['December 2026 ab', 'November 2026 cd']);
    expect(names(const DeckShelfPrefs(group: DeckGrouping.space)), ['sconl ad', 'wabba bc']);
    expect(names(const DeckShelfPrefs(group: DeckGrouping.kind)), ['Letters a', 'Quotations and offers b', 'Invoices c', 'Reviews and reports d']);
    expect(names(const DeckShelfPrefs(byTitle: true)), [' abcd']);
    expect(names(const DeckShelfPrefs(group: DeckGrouping.none)), [' abcd']);
  });

  testWidgets('it opens as a grid, the switch makes it a list, and the choice is still there next time', (t) async {
    await _pump(t);
    expect(find.byType(SliverGrid), findsWidgets);
    await t.tap(find.byKey(const Key('deck-view-switch')));
    await _settle(t);
    expect(find.byType(SliverGrid), findsNothing);
    await t.pumpWidget(const SizedBox());
    await _pump(t);
    expect(find.byType(SliverGrid), findsNothing);
    expect(find.byTooltip('Show as a grid'), findsOneWidget);
    await _end(t);
  });

  testWidgets('a long press pins a document to the top, and again unpins it', (t) async {
    await _pump(t);
    expect(find.byKey(const Key('deck-shelf-pinned')), findsNothing);
    await t.longPress(find.byKey(const ValueKey('deck-doc-b')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('deck-do-pin')));
    await t.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const Key('deck-shelf-pinned')), matching: find.byKey(const ValueKey('deck-pin-b'))), findsOneWidget);
    expect(DeckShelfPrefs.pins(TileLayouts.instance), ['b']);
    await t.longPress(find.byKey(const ValueKey('deck-pin-b')));
    await t.pumpAndSettle();
    expect(find.text('Unpin'), findsOneWidget);
    await t.tap(find.byKey(const Key('deck-do-pin')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('deck-shelf-pinned')), findsNothing);
    await _end(t);
  });

  testWidgets('a private document has no link to copy; one open by link does', (t) async {
    await _pump(t);
    await t.longPress(find.byKey(const ValueKey('deck-doc-a')));
    await t.pumpAndSettle();
    expect(t.widget<ListTile>(find.byKey(const Key('deck-do-link'))).enabled, isFalse);
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    await t.longPress(find.byKey(const ValueKey('deck-doc-b')));
    await t.pumpAndSettle();
    expect(t.widget<ListTile>(find.byKey(const Key('deck-do-link'))).enabled, isTrue);
    await _end(t);
  });

  testWidgets('a space, then its folder, then the way back above them', (t) async {
    final f = DeckFilterState();
    await _pump(t, filter: f);
    await t.tap(find.byKey(const ValueKey('deck-space-wabba')));
    await _settle(t);
    expect(find.text('2 of 4 documents'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('deck-folder-Offers')));
    await _settle(t);
    expect(find.byKey(const ValueKey('deck-doc-b')), findsOneWidget);
    expect(find.byKey(const ValueKey('deck-doc-c')), findsNothing);
    await t.tap(find.byKey(const Key('deck-path-space')));
    await _settle(t);
    expect(find.byKey(const ValueKey('deck-doc-c')), findsOneWidget);
    await t.tap(find.byKey(const Key('deck-path-top')));
    await _settle(t);
    expect(find.text('4 documents'), findsOneWidget);
    await _end(t);
  });

  testWidgets('a filter shows as a pill he can take off', (t) async {
    final f = DeckFilterState();
    await _pump(t, filter: f);
    await t.tap(find.byKey(const Key('deck-filter')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('deck-filter-status-pending_send')));
    await t.tap(find.byKey(const Key('deck-filter-done')));
    await t.pumpAndSettle();
    expect(find.text('1 of 4 documents'), findsOneWidget);
    expect(find.byKey(const ValueKey('deck-doc-c')), findsOneWidget);
    await t.tap(find.byTooltip('Remove ${sentLabels['pending_send']}'));
    await t.pumpAndSettle();
    expect(find.text('4 documents'), findsOneWidget);
    await _end(t);
  });

  testWidgets('Shared holds only what is open by link, and says so when nothing is', (t) async {
    await _pump(t, base: const DeckFilter(sharing: 'shared'));
    expect(find.byKey(const ValueKey('deck-doc-b')), findsOneWidget);
    expect(find.byKey(const ValueKey('deck-doc-a')), findsNothing);
    await t.pumpWidget(const SizedBox());
    await _pump(t, base: const DeckFilter(sharing: 'shared'), docs: [_docs.first]);
    expect(find.text('Nothing is open by link'), findsOneWidget);
    await _end(t);
  });

  testWidgets('every tile and row tells a screen reader what it is and who can open it', (t) async {
    final sem = t.ensureSemantics();
    await _pump(t);
    for (var i = 0; i < 2; i++) {
      final n = t.getSemantics(find.byKey(const ValueKey('deck-doc-b')));
      expect(n.label, allOf(contains('Harbour offer'), contains('Quotation'), contains('wabba'), contains(DeckLibrary.parse({'documents': _docs}).docs[1].whoCanOpen)));
      expect(n.getSemanticsData().hasAction(SemanticsAction.longPress), isTrue);
      await t.tap(find.byKey(const Key('deck-view-switch')));
      await _settle(t);
    }
    sem.dispose();
    await _end(t);
  });

  testWidgets('two hundred documents: only the pages near the screen are built', (t) async {
    await _pump(t, docs: [for (var i = 0; i < 200; i++) _doc('n$i', 'Paper $i')]);
    final list = find.descendant(of: find.byKey(const Key('deck-documents')), matching: find.byType(Scrollable)).first;
    for (var i = 0; i < 12; i++) {
      await t.drag(list, const Offset(0, -900));
      await t.pump(const Duration(milliseconds: 16));
      expect(find.byType(DeckCover, skipOffstage: false).evaluate().length, lessThan(40));
    }
    await _end(t);
  });

  testWidgets('a cover is the real first page when the phone holds this revision, never an older one', (t) async {
    final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
    DeckPdfSource.forTesting = (a) => _First(a, png);
    addTearDown(() => DeckPdfSource.forTesting = null);
    final docs = [for (final (i, r) in const [('now', 3), ('old', 3)]) {..._doc(i, 'Paper $i'), 'rev': r}];
    await _pump(t, docs: docs);
    DeckCovers.instance.holdForTesting({'now': (path: '/now.pdf', rev: 3), 'old': (path: '/old.pdf', rev: 2)});
    await t.tap(find.byKey(const Key('deck-view-switch')));
    await _settle(t);
    await t.tap(find.byKey(const Key('deck-view-switch')));
    await _settle(t);
    Finder page(String id) => find.descendant(of: find.byKey(ValueKey('deck-doc-$id')), matching: find.byKey(const ValueKey('page')));
    expect(page('now'), findsOneWidget);
    expect(page('old'), findsNothing);
    await _end(t);
  });

  testWidgets('large text fits, in the grid and in the list', (t) async {
    await _pump(t, text: 1.8);
    expect(t.takeException(), isNull);
    await t.tap(find.byKey(const Key('deck-view-switch')));
    await _settle(t);
    expect(t.takeException(), isNull);
    await _end(t);
  });
}

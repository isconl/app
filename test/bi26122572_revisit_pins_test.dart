// BI26122572 (Sconl, 25 Dec 2026): "the revisit feature, i need it to keep working automatically, but i can pin views
// that i go to most".
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/data/tile_layouts.dart';
import 'package:isconl/services/quick_nav.dart';
import 'package:isconl/services/quick_pins.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/ui/widgets/quick_nav_card.dart';
import 'package:isconl/ui/widgets/space_header.dart';
import 'package:isconl/ui/widgets/space_manifest.dart';
import 'package:kit_ui/kit_ui.dart';

import 'support/test_services.dart';

void main() {
  late TileLayouts kept;
  late QuickPins pins;
  setUp(() {
    kept = TileLayouts(); // no server and no database: everything here is offline
    pins = QuickPins.instance = QuickPins(kept, spaceViewExists);
  });

  String ids(List<QuickNavItem> l) => [for (final p in l) '${p.space}/${p.tab}'].join(' ');
  const six = [('ledger', 'Assets'), ('tide', 'Pipeline'), ('deck', 'Documents'), ('codex', 'Books'), ('hold', 'Browse'), ('study', 'Notes')];

  test('pins come first in his order, the ranking fills the rest and repeats nothing', () {
    pins.pin('ledger', 'Assets');
    pins.pin('tide', 'Pipeline');
    final ranked = rankQuickNav([
      {'tab.open:study/Tracks': 9, 'tab.open:tide/Pipeline': 8, 'tab.open:rhythm/Habits': 7, 'tab.open:slate/Grid': 6, 'tab.open:codex/Ideas': 5, 'tab.open:inbox/All': 4, 'tab.open:hold/Browse': 3, 'tab.open:deck/Boards': 2, 'tab.open:deck/Shared': 1},
    ], max: 14);
    final before = ids(ranked);
    expect(ids(revisitItems(pins.pins, ranked)), 'ledger/Assets tide/Pipeline study/Tracks rhythm/Habits slate/Grid codex/Ideas inbox/All hold/Browse');
    expect(ids(ranked), before, reason: 'the ranking itself is untouched');
    pins.move('tide', 'Pipeline', -1);
    expect(ids(pins.pins), 'tide/Pipeline ledger/Assets');
    pins.unpin('tide', 'Pipeline');
    expect(ids(pins.pins), 'ledger/Assets');
  });

  test('six is the most, two places stay automatic, and a seventh can swap', () {
    for (final (s, t) in six) {
      expect(pins.pin(s, t), isTrue);
    }
    expect(pins.pin('slate', 'Asks'), isFalse);
    expect(pins.pins.length, 6);
    expect(revisitItems(pins.pins, const []).length, 8, reason: 'topped up with little history');
    pins.replace(pins.pins[1], 'slate', 'Asks');
    expect(ids(pins.pins), 'ledger/Assets slate/Asks deck/Documents codex/Books hold/Browse study/Notes');
  });

  test('a pinned view the app no longer has is left out', () {
    kept.set(QuickPins.page, false, const KitTileLayout(order: ['ledger/Assets', 'gone/Overview', 'deck/Old tab', 'hub/Today', 'nonsense'], at: 1));
    expect(ids(pins.pins), 'ledger/Assets');
    expect(pins.pin('gone', 'Overview'), isFalse);
  });

  test('pins stay on the phone with no network, and the newest arrangement wins between phones', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final s = await buildTestServices(ScriptedApi(const {}));
    final a = TileLayouts();
    await a.attach(db: s.db);
    QuickPins(a, spaceViewExists).pin('ledger', 'Assets');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final again = TileLayouts();
    await again.attach(db: s.db, remote: s.store.tileLayouts);
    final p = QuickPins(again, spaceViewExists);
    expect(ids(p.pins), 'ledger/Assets');
    s.store.tileLayouts.value = {
      'layouts': {'revisit-pins|narrow': {'v': 1, 'tiles': [{'id': 'deck/Documents'}], 'hidden': [], 'at': DateTime.now().millisecondsSinceEpoch + 1000}},
    };
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(ids(p.pins), 'deck/Documents');
  });

  Future<void> phone(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: w)));
    await t.pumpAndSettle();
  }

  testWidgets('holding a tile pins it: it moves to the front with its mark, and says so to a screen reader', (t) async {
    final sem = t.ensureSemantics();
    await phone(t, QuickNavCard(days: () async => [{'tab.open:study/Tracks': 9, 'tab.open:rhythm/Habits': 2}], onOpen: (_) {}));
    expect(find.byKey(const Key('revisit-pin-mark')), findsNothing);
    await t.longPress(find.byKey(const Key('quick-nav-rhythm-Habits')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pin-add')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('revisit-pin-mark')), findsOneWidget);
    expect(t.getTopLeft(find.byKey(const Key('quick-nav-rhythm-Habits'))).dx, lessThan(t.getTopLeft(find.byKey(const Key('quick-nav-study-Tracks'))).dx));
    expect(find.bySemanticsLabel('Rhythm, Habits, pinned'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pump(const Duration(seconds: 6));
    sem.dispose();
  });

  testWidgets('any view can be pinned from its rail icon or its name, ranked or not', (t) async {
    SpaceNavMode.mode.value = SpaceNav.rail;
    await phone(t, SpaceView(space: 'ledger', tabs: const [SpaceTab('Overview', SizedBox()), SpaceTab('Transactions', SizedBox()), SpaceTab('Plan', SizedBox()), SpaceTab('Assets', SizedBox()), SpaceTab('Activity', SizedBox())]));
    await t.longPress(find.byKey(const ValueKey('ledger-rail-assets')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pin-add')));
    await t.pumpAndSettle();
    expect(ids(pins.pins), 'ledger/Assets');
    await t.tap(find.textContaining('Overview', findRichText: true).first);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pin-add')));
    await t.pumpAndSettle();
    expect(ids(pins.pins), 'ledger/Assets ledger/Overview');
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('a seventh pin says six is the most and offers a swap; Edit pins lists every view', (t) async {
    for (final (s, v) in six) {
      pins.pin(s, v);
    }
    await phone(t, QuickNavCard(days: () async => const [], onOpen: (_) {}));
    await t.tap(find.byKey(const Key('revisit-edit')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('pinned-codex-Books')), findsOneWidget);
    await t.ensureVisible(find.byKey(const Key('pin-space-slate')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pin-space-slate')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('pin-view-slate-Asks')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pin-view-slate-Asks')));
    await t.pumpAndSettle();
    expect(find.text('Six pins is the most'), findsOneWidget);
    await t.tap(find.byKey(const Key('pin-swap-tide-Pipeline')));
    await t.pumpAndSettle();
    expect(pins.isPinned('slate', 'Asks'), isTrue);
    expect(pins.isPinned('tide', 'Pipeline'), isFalse);
    expect(t.takeException(), isNull);
  });
}

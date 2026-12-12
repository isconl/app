// BI26121213: the hub's quick-nav card ranks the views Sconl opens most, recent use weighing more, offline.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/quick_nav.dart';
import 'package:isconl/services/revenue_actions.dart';
import 'package:isconl/ui/widgets/quick_nav_card.dart';

void main() {
  test('opens this week outrank more opens a month ago; the hub is never offered', () {
    final days = <Map<String, int>>[
      {'tab.open:ledger/Overview': 10}, // 30 days ago
      for (var i = 0; i < 28; i++) <String, int>{},
      {'tab.open:study/Tracks': 4, 'tab.open:hub/Overview': 50, 'space.open:study': 4}, // yesterday
      {'tab.open:study/Tracks': 3, 'tab.open:rhythm/Habits': 2}, // today
    ];
    final r = rankQuickNav(days);
    expect(r.first.space, 'study');
    expect(r.first.tab, 'Tracks');
    expect(r.map((e) => e.space), isNot(contains('hub')));
    expect(r.indexWhere((e) => e.space == 'ledger'), greaterThan(r.indexWhere((e) => e.space == 'rhythm')));
    expect(r.first.label(const {'study': 'iSpark'}), 'iSpark Tracks');
  });

  test('at most eight, and revenue actions keep three', () {
    final day = {for (var i = 0; i < 12; i++) 'tab.open:s$i/V': i + 1};
    expect(rankQuickNav([day]).length, 8);
    expect(revenueRowLimit, 3);
  });

  testWidgets('the card shows two rows of the ranked views, topped up when history is thin, and opens one on tap', (t) async {
    t.view.physicalSize = const Size(400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    QuickNavItem? opened;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: QuickNavCard(
          days: () async => [
            {'tab.open:study/Tracks': 5, 'tab.open:calendar/Overview': 1},
          ],
          onOpen: (i) => opened = i,
        ),
      ),
    ));
    await t.pumpAndSettle();
    final tracks = find.byKey(const Key('quick-nav-study-Tracks'));
    expect(tracks, findsOneWidget);
    final chips = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('quick-nav-'));
    final n = chips.evaluate().length;
    expect(n, inInclusiveRange(5, 8));
    final rows = chips.evaluate().map((e) => t.getTopLeft(find.byWidget(e.widget)).dy.round()).toSet();
    expect(rows.length, 2, reason: 'two rows');
    await t.tap(tracks);
    expect(opened?.space, 'study');
    expect(opened?.tab, 'Tracks');
  });
}

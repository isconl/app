// BI26122662 (Sconl, 25 Dec 2026): "I see cards or tiles not observing the app spacings between tiles... The one for come
// back today and the three horizontal stats". Every gap there is Sz.cardGap, with the card and without it.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/come_back.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/ui/widgets/app_tiles.dart';
import 'package:isconl/ui/widgets/come_back_card.dart';
import 'package:isconl/ui/widgets/dashboard/space_dashboard.dart';
import 'package:kit_ui/kit_ui.dart';

void main() {
  for (final w in [360.0, 390.0]) {
    testWidgets('the gaps are the app\'s own at $w', (t) async {
      t.view.physicalSize = Size(w, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      DashStat stat(String l) => DashStat(label: l, value: 3);
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SpaceDashboard(page: 'gaps-a', glance: null, hero: DashHero(main: stat('Today')), side: [stat('a'), stat('b')], tri: [stat('x'), stat('y'), stat('z')]),
              ComeBackCard(always: true, store: _Due(), now: () => DateTime(2026, 12, 26), margin: const EdgeInsets.only(top: Sz.cardGap)),
              const SizedBox(height: Sz.cardGap),
              const AppTiles(page: 'gaps-b', tiles: [
                KitTile(id: 'one', name: 'One', sizes: [], child: SizedBox(key: Key('one'), height: 50)),
                KitTile(id: 'two', name: 'Two', sizes: [], child: SizedBox(key: Key('two'), height: 50)),
              ]),
            ]),
          ),
        ),
      ));
      await t.pumpAndSettle();
      final hero = t.getRect(find.byKey(const ValueKey('dash-hero')));
      final side = [for (final e in find.byType(DashStatCard).evaluate()) t.getRect(find.byWidget(e.widget))];
      final tri = t.getRect(find.byType(DashTriStrip));
      final back = t.getRect(find.byKey(const Key('come-back-card')));
      final one = t.getRect(find.byKey(const Key('one'))), two = t.getRect(find.byKey(const Key('two')));
      expect(side.first.left - hero.right, closeTo(Sz.cardGap, 0.01));
      expect(side[1].top - side[0].bottom, closeTo(Sz.cardGap, 0.01));
      expect(tri.top - hero.bottom, closeTo(Sz.cardGap, 0.01));
      expect(back.top - tri.bottom, closeTo(Sz.cardGap, 0.01));
      expect(one.top - back.bottom, closeTo(Sz.cardGap, 0.01));
      expect(two.top - one.bottom, closeTo(Sz.cardGap, 0.01));
      expect({hero.left, tri.left, back.left, one.left}, {14.0});
      expect({side.first.right, tri.right, back.right}, {w - 14});
    });
  }
}

class _Due extends ComeBackStore {
  @override
  List<ComeBackItem> due(DateTime now) => [ComeBackItem(course: 'c', file: '01.md', title: 'Leverage, one step at a time', line: 'Come back on Saturday', rev: '1')];
  @override
  List<ComeBackItem> waiting(DateTime now) => const [];
}

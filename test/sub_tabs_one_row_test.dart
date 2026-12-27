// BI26121501 (Sconl, 14 Dec 2026): every group's sub-tabs fit in one row at phone width, no scrolling.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/nav_structure.dart';
import 'package:isconl/ui/shell.dart';

void main() {
  // BI26122713: the app's own five lists, from the one manifest.
  final groups = {for (final s in appSpaces) s.label: [for (final e in s.items) e.label]};
  for (final e in groups.entries) {
    testWidgets('${e.key}: ${e.value.length} sub-tabs in one row at 360 dp, none scrolled or clipped', (t) async {
      t.view.physicalSize = const Size(360, 640);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SubTabBar(subs: [for (final l in e.value) SubTab(l, const SizedBox())], index: 1, onSelect: (_) {}),
        ),
      ));
      expect(find.byType(ListView), findsNothing);
      for (final l in e.value) {
        final f = find.text(e.value.first == l ? l.toUpperCase() : l);
        expect(f, findsOneWidget, reason: l);
        final r = t.getRect(f);
        expect(r.left, greaterThanOrEqualTo(0), reason: l);
        expect(r.right, lessThanOrEqualTo(360), reason: l);
      }
      expect(t.takeException(), isNull);
    });
  }

  test('the bottom bar letters are H C P W S', () {
    expect(bottomNavItems().map((i) => i.initial), ['H', 'C', 'P', 'W', 'S']);
  });
}

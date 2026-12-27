// BI26122713 (Sconl, 27 Dec 2026): five places in every space, Personal in the middle, and no link that opens the wrong
// one because a number moved.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/ui/nav_structure.dart';
import 'package:isconl/ui/shell.dart';
import 'package:isconl/ui/views/product_pane.dart';
import 'package:isconl/ui/views/tide/tide_home.dart';
import 'package:isconl/ui/widgets/nav_bar.dart';
import 'package:isconl/ui/widgets/sidebar_rail.dart';
import 'package:isconl/ui/widgets/space_manifest.dart';

import 'support/test_services.dart';

void main() {
  test('the five lists', () {
    expect({for (final s in appSpaces) s.label: s.items.map((e) => e.label).join(' ')}, {
      'Home': 'Hub iSignal QSail Zest Alertx',
      'Channels': 'Inbox iSocial QTide xCove Beaux',
      'Personal': 'Rhythm iSpark QMint xHold Codex',
      'Work': 'Docket iArc QDeck xKeel toolx',
      'Systems': 'Settings iOps QSlate xRope Vitalx',
    });
    expect(appSpaceLabels, ['Home', 'Channels', 'Personal', 'Work', 'Systems']);
    expect(navPlaceOf('opsec'), (4, 1));
    expect(navPlaceOf('finance'), (2, 2));
    expect(navPlaceOf('qtrue'), isNull);
  });

  test('what lost its tab is still in the menu', () {
    final ids = [for (final f in settingsFolds) for (final e in f.items) e.id];
    expect(ids, containsAll(['qtrue', 'planning', 'accounts', 'qprow']));
    for (final id in ids) {
      expect(tryNavItem(id), isNotNull, reason: id);
    }
  });

  test('every space named in the manifest opens somewhere: its tab, or its own page', () {
    final tabs = {for (final s in appSpaces) for (final e in s.items) e.label};
    for (final e in spaceTitles.entries) {
      final label = shellLabelOfSpace[e.key] ?? e.value;
      expect(tabs.contains(label) || viewForNavRoute(e.key) != null, isTrue, reason: e.key);
    }
  });

  testWidgets('the shell draws the same five lists, on the same numbers', (t) async {
    t.view.physicalSize = const Size(400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final services = (await t.runAsync(() => buildTestServices(ScriptedApi(const {}))))!;
    await t.pumpWidget(AppScope(services: services, child: MaterialApp(theme: buildTheme(), home: const Shell())));
    await t.pump(const Duration(milliseconds: 300));
    for (var s = 0; s < 5; s++) {
      if (s > 0) await t.tap(find.descendant(of: find.byType(PillNavBar), matching: find.bySemanticsLabel(appSpaceLabels[s])).first);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(t.widget<SubTabBar>(find.byType(SubTabBar)).subs.map((x) => x.label), subLabelsOf(s));
    }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 40));
  });

  testWidgets('Zest and xRope say plainly that nothing runs yet, and offer nothing to open', (t) async {
    for (final p in const [ProductPane.zest(), ProductPane.rope()]) {
      await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: p)));
      expect(find.textContaining('nothing to use here yet'), findsOneWidget);
      expect(find.byType(OutlinedButton), findsNothing);
    }
  });

  testWidgets('BI26122711: a pipeline stage in QTide has no search row', (t) async {
    final services = (await t.runAsync(() => buildTestServices(ScriptedApi(const {}))))!;
    await t.pumpWidget(AppScope(services: services, child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: TidePeople(stage: 'replied')))));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('tide-search')), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 11));
  });
}

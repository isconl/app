// BI26101809: the bottom tabs wear Sconl's own icons.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/ui/shell.dart';
import 'package:isconl/ui/widgets/nav_bar.dart';

void main() {
  test('Channels, Projects, Personal and Systems use the new assets; Command keeps its glyph', () {
    final items = bottomNavItems();
    // Sconl, 29 Nov 2026: Life before Work on the bar; the tab numbers behind them do not move.
    expect(items.map((i) => i.label), ['Home', 'Channels', 'Personal', 'Work', 'Systems']);
    expect([for (var t = 0; t < 5; t++) navTabOfSlot[navSlotOfTab[t]]], [0, 1, 2, 3, 4]);
    expect(items[navSlotOfTab[3]].label, 'Personal');
    expect(items[0].svgAsset, isNull);
    expect(items.sublist(1).map((i) => i.svgAsset), [
      'assets/icons/nav/channels.svg',
      'assets/icons/nav/personal.svg',
      'assets/icons/nav/projects.svg',
      'assets/icons/nav/systems.svg',
    ]);
  });

  test('every icon exists as a single-path SVG and as its PNG, and the folder is declared in pubspec', () {
    for (final n in ['channels', 'projects', 'personal', 'systems']) {
      final svg = File('assets/icons/nav/$n.svg').readAsStringSync();
      expect('<path'.allMatches(svg).length, 1, reason: '$n is one path');
      expect(svg, contains('viewBox="0 0 512 512"'));
      expect(File('assets/icons/nav/$n.png').existsSync(), isTrue, reason: '$n.png kept beside it');
    }
    expect(File('pubspec.yaml').readAsStringSync(), contains('- assets/icons/nav/'));
    expect(File('assets/icons/nav_projects.svg').existsSync(), isFalse, reason: 'the old icon is gone');
  });

  testWidgets('BI26112906: the bar draws bold initials, dim at rest and the nav green when selected', (t) async {
    Future<void> pump(int index) => t.pumpWidget(MaterialApp(
          home: Scaffold(bottomNavigationBar: PillNavBar(index: index, onSelect: (_) {}, items: bottomNavItems())),
        ));
    await pump(0);
    expect(find.byType(SvgPicture), findsNothing);
    Color? colourOf(String initial) => t.widget<Text>(find.text(initial)).style?.color;
    for (final i in ['C', 'W', 'P', 'S']) {
      expect(colourOf(i), C.text3, reason: '$i at rest');
      expect(t.widget<Text>(find.text(i)).style?.fontWeight, FontWeight.w800);
    }
    await pump(1);
    await t.pump();
    expect(colourOf('C'), C.greenBright, reason: 'Channels selected');
    expect(colourOf('W'), C.text3);
  });
}

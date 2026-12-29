import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kit_apps/kit_apps.dart';
import 'package:kit_l10n/kit_l10n.dart';

/// The web shell's list, read from vela's app_shell.rs the way its parse_estate and links() read it.
List<List<String>> webTiles({required bool owner}) {
  final rs = File('../../../kits/rust/app_shell.rs').readAsStringSync();
  final body = RegExp(r'pub const ESTATE: &str = "\\\n(.*?)";', dotAll: true).firstMatch(rs)!.group(1)!;
  final visible = int.parse(RegExp(r'pub const VISIBLE: usize = (\d+);').firstMatch(rs)!.group(1)!);
  final rows = body
      .replaceAll(r'\t', '\t')
      .split('\n')
      .where((l) => l.trim().isNotEmpty && !l.startsWith('#'))
      .map((l) => l.split('\t').map((c) => c.trim()).toList())
      .where((c) => c.length >= 6 && (c[2] == 'owner') == owner)
      .toList()
    ..sort((a, b) {
      final w = int.parse(b[1]).compareTo(int.parse(a[1]));
      return w != 0 ? w : a[0].compareTo(b[0]);
    });
  return (owner ? rows : rows.take(visible)).map((c) => [c[0], c[3], c[5]]).toList();
}

Future<void> openGrid(WidgetTester t, {Map<String, WidgetBuilder> native = const {}, required List<Uri> launched, bool owner = false, Size size = const Size(400, 900)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    home: Scaffold(
      appBar: AppBar(actions: [
        AppGridButton(native: native, owner: owner, launcher: (u) async {
          launched.add(u);
          return true;
        }),
      ]),
    ),
  ));
  await t.tap(find.byType(AppGridButton));
  await t.pumpAndSettle();
}

void main() {
  test('the Flutter list is exactly the web shell list, in the same order (drift test)', () {
    for (final owner in [false, true]) {
      final dart = gridApps(owner: owner).map((a) => [a.name, a.live, a.line]).toList();
      expect(dart, webTiles(owner: owner), reason: 'run python3 kits/sync/gen-apps-dart.py');
    }
    expect(gridApps().length, kitAppsVisible);
  });

  test('marks and ids follow the web rule', () {
    expect(bareName('QDeck'), 'Deck');
    expect(bareName('xSlate'), 'Slate');
    expect(bareName('Quill'), 'Quill');
    final deck = kitApps.firstWhere((a) => a.name == 'QDeck');
    expect(deck.id, 'deck');
    expect(deck.mark, 'D');
  });

  testWidgets('Soon tiles cannot be tapped; web tiles open in the in-app browser', (t) async {
    final launched = <Uri>[];
    await openGrid(t, launched: launched);
    expect(find.byType(BottomSheet), findsOneWidget, reason: 'a phone gets a bottom sheet');
    final soon = gridApps().firstWhere((a) => a.url() == null);
    await t.tap(find.byKey(ValueKey('kit-app-${soon.id}')), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(launched, isEmpty);
    expect(find.byType(BottomSheet), findsOneWidget, reason: 'a Soon tile does nothing');
    expect(find.textContaining('Soon'), findsWidgets);

    await t.tap(find.byKey(const ValueKey('kit-app-deck')));
    await t.pumpAndSettle();
    expect(launched, [Uri.parse('https://deck.qprow.com/app')]);
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('a native entry pushes its module instead of opening the web', (t) async {
    final launched = <Uri>[];
    await openGrid(t, launched: launched, native: {'slate': (_) => const Text('native slate')});
    await t.ensureVisible(find.byKey(const ValueKey('kit-app-slate')));
    await t.tap(find.byKey(const ValueKey('kit-app-slate')));
    await t.pumpAndSettle();
    expect(find.text('native slate'), findsOneWidget);
    expect(launched, isEmpty);
  });

  testWidgets('owner-only apps show only for the owner, and a wide screen gets a dialog', (t) async {
    final launched = <Uri>[];
    await openGrid(t, launched: launched);
    expect(find.text('ONLY YOU'), findsNothing);
    expect(find.byKey(const ValueKey('kit-app-aria')), findsNothing);
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();

    await openGrid(t, launched: launched, owner: true, size: const Size(1200, 900));
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(Dialog).evaluate().isNotEmpty || find.byType(KitAppGrid).evaluate().isNotEmpty, isTrue);
    expect(find.text('ONLY YOU'), findsOneWidget);
    expect(find.byKey(const ValueKey('kit-app-aria')), findsOneWidget);
  });

  test('Swahili labels exist', () {
    const sw = KitL10n(KitLang.sw);
    for (final k in ['apps.title', 'apps.soon', 'apps.onlyYou']) {
      expect(sw.t(k), isNot(k));
      expect(sw.t(k), isNot(const KitL10n(KitLang.en).t(k)));
    }
  });

  testWidgets('BI26120611: three tiles per row, each tinted with its app colour', (t) async {
    final launched = <Uri>[];
    await openGrid(t, launched: launched);
    final apps = gridApps();
    final first = t.getRect(find.byKey(ValueKey('kit-app-tile-${apps[0].id}')));
    final second = t.getRect(find.byKey(ValueKey('kit-app-tile-${apps[1].id}')));
    final third = t.getRect(find.byKey(ValueKey('kit-app-tile-${apps[2].id}')));
    final fourth = t.getRect(find.byKey(ValueKey('kit-app-tile-${apps[3].id}')));
    expect(first.top, second.top);
    expect(second.top, third.top, reason: 'three on the first row');
    expect(fourth.top, greaterThan(first.top), reason: 'the fourth wraps');
    expect(kitAppTints['deck'], isNotNull);
    expect(apps.map((a) => a.tint).toSet().length, greaterThan(1), reason: 'apps carry their own colours');
  });
}

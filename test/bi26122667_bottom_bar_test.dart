import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/shell.dart' show appTheme;
import 'package:isconl/ui/widgets/global_fab.dart';
import 'package:isconl/ui/widgets/nav_bar.dart';

/// BI26122667: the bottom bar is on every page but the full-screen viewers named here.
const fullScreen = {
  'lib/ui/nav_menu.dart': 1,
  'lib/ui/views/hold_gallery.dart': 2,
  'lib/ui/views/hold_videos_sheet.dart': 1,
  'lib/ui/widgets/console_faces.dart': 1,
  'lib/ui/widgets/pannable_table.dart': 1,
};

void main() {
  test('every route in the app is a page with the bar, or a full-screen viewer on the list', () {
    final own = <String, int>{};
    var pages = 0;
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final text = f.readAsStringSync();
      final n = RegExp(r'\b(PageRouteBuilder|CupertinoPageRoute|RawDialogRoute)\s*[<(]').allMatches(text).length;
      if (n > 0) own[f.path] = n;
      pages += RegExp(r'\bMaterialPageRoute\s*[<(]').allMatches(text).length;
    }
    expect(own, fullScreen, reason: 'a new route of its own kind has no bottom bar: use MaterialPageRoute, or name it here');
    expect(pages, greaterThan(90));
  });

  Future<NavigatorState> app(WidgetTester tester) async {
    GlobalFab.instance.shellUp = true;
    addTearDown(() => GlobalFab.instance.shellUp = false);
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(theme: appTheme, navigatorKey: nav, home: const Scaffold(body: Text('shell'))));
    return nav.currentState!;
  }

  for (final p in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('a plain page gets the bar, below its own content, on $p', (tester) async {
      final nav = await app(tester);
      expect(find.byType(PillNavBar), findsNothing);
      nav.push(MaterialPageRoute<void>(builder: (_) => Scaffold(appBar: AppBar(title: const Text('Courses')), body: const Text('list'))));
      await tester.pumpAndSettle();
      expect(find.byType(PillNavBar), findsOneWidget);
      final page = tester.getRect(find.ancestor(of: find.text('list'), matching: find.byType(Scaffold)).first);
      expect(page.bottom, closeTo(tester.getRect(find.byType(PillNavBar)).top, 0.5));
      await tester.tap(find.bySemanticsLabel('Work'));
      await tester.pumpAndSettle();
      expect(find.text('shell'), findsOneWidget, reason: 'a tap closes the pages above the shell');
      expect(find.text('list'), findsNothing);
    }, variant: TargetPlatformVariant.only(p));
  }

  testWidgets('typing hides the bar and keeps what was typed', (tester) async {
    final nav = await app(tester);
    nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: TextField())));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'half a note');
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    expect(find.byType(PillNavBar), findsNothing);
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(find.byType(PillNavBar), findsOneWidget);
    expect(find.text('half a note'), findsOneWidget);
  });

  testWidgets('a full-screen viewer has none, and neither does anything before sign-in', (tester) async {
    final nav = await app(tester);
    nav.push(PageRouteBuilder<void>(pageBuilder: (_, _, _) => const Scaffold(body: Text('video'))));
    await tester.pumpAndSettle();
    expect(find.byType(PillNavBar), findsNothing);
    nav.pop();
    await tester.pumpAndSettle();
    GlobalFab.instance.shellUp = false;
    nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('help'))));
    await tester.pumpAndSettle();
    expect(find.byType(PillNavBar), findsNothing);
  });
}

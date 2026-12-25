// BI26122543 (Sconl, 25 Dec 2026): "in the tide app view, we have a log fab, fold it into one of the secondary fabs".
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/ui/views/tide/tide_home.dart';
import 'package:isconl/ui/widgets/global_fab.dart';

import 'support/test_services.dart';

void main() {
  test('no tide view floats a button of its own', () {
    for (final f in Directory('lib/ui/views/tide').listSync().whereType<File>()) {
      expect(f.readAsStringSync(), isNot(contains('FloatingActionButton')), reason: f.path);
    }
  });

  testWidgets('Log is one labelled tap in the logo button\'s fan, with the note and the chat still there', (t) async {
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final nav = GlobalKey<NavigatorState>();
    final g = GlobalFab.instance;
    g.navigatorKey = nav;
    g.shellUp = true;
    addTearDown(() {
      g.shellUp = false;
      g.navigatorKey = null;
      g.fanOpen.value = false;
    });
    final services = (await t.runAsync(() => buildTestServices(ScriptedApi({
          '/api/tide/t/get_person': {'contact': {'id': 'c1', 'first': 'Jane', 'last': 'Sample', 'company': 'Sample Ltd'}, 'deals': [], 'interactions': []},
        }))))!;
    await t.pumpWidget(AppScope(
      services: services,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        navigatorKey: nav,
        navigatorObservers: [g.observer],
        builder: GlobalFab.wrap,
        home: const TidePersonScreen(id: 'c1'),
      ),
    ));
    await t.pump();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Jane Sample'), findsWidgets);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.byKey(const Key('tide-log')), findsNothing, reason: 'nothing until the logo is tapped');

    await t.tap(find.byKey(const Key('gfab-logo')));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('gfab-note')), findsOneWidget);
    expect(find.byKey(const Key('gfab-chat')), findsOneWidget);
    expect(find.text('Log a conversation'), findsOneWidget);
    expect(t.takeException(), isNull);

    await t.tap(find.byKey(const Key('tide-log')));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('tide-summary')), findsOneWidget, reason: 'the same log card as before');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 11));
  });
}

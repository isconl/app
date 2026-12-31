// BI26121108: iSocial is a full space (Overview, People, From chats, Publishing) and its people list never nests scrolls.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/ui/views/circle.dart';
import 'package:isconl/ui/views/isocial.dart';

import 'support/test_services.dart';

void main() {
  final people = <Map<String, dynamic>>[
    {'ID': 'p1', 'NAME': 'Ann', 'CIRCLE': 'family', 'lastTouch': '2026-01-01'},
    {'ID': 'p2', 'NAME': 'Ben', 'CIRCLE': 'family'},
    {'ID': 'p3', 'NAME': 'Cy', 'CIRCLE': 'work'},
    {'ID': 'p4', 'NAME': 'Dee', 'CIRCLE': '-'},
    {'ID': 'p5', 'NAME': 'Eve', 'CIRCLE': ''},
  ];

  test('rings are ordered by size with Unsorted last', () {
    final r = isocialRings(people);
    expect(r.map((e) => e.key), ['family', 'work', circleUnsorted]);
    expect(r.last.value, 2);
  });

  testWidgets('iSocial wears the space header and People filters to Unsorted', (t) async {
    t.view.physicalSize = const Size(900, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final services = (await t.runAsync(() => buildTestServices(ScriptedApi({}))))!;
    services.store.circle.value = {'people': people};
    await t.pumpWidget(AppScope(services: services, child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: ISocialView()))));
    await t.pump();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Search people'), findsOneWidget);
    for (final l in isocialTabLabels) {
      expect(find.text(l), findsWidgets, reason: l);
    }
    expect(t.takeException(), isNull);

    await t.pumpWidget(AppScope(services: services, child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: ISocialPeople()))));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Ann'), findsOneWidget);
    await t.tap(find.text('$circleUnsorted · 2'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Ann'), findsNothing);
    expect(find.text('Dee'), findsOneWidget);
    expect(find.text('Eve'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 11));
  });
}

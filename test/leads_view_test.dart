// BI26121307: leads per outreach stream, each lead's dossier, the empty state, and today's counts.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/ui/views/leads_view.dart';

import 'console/test_services.dart';

const _day = {
  'date': '2026-12-15',
  'streams': [
    {
      'id': 'wabba-uae', 'label': 'WABBA UAE', 'sent': 12, 'replied': 3, 'target': 20,
      'leads': [
        {
          'id': 'l1', 'name': 'Amira Haddad', 'role': 'Head of HR', 'company': 'Gulf Co', 'country': 'UAE',
          'fit': ['Hires abroad', 'Growing team'], 'whyNow': 'Opened a new office', 'angle': 'Pre-vetted candidates',
          'touches': [{'at': '2026-12-14T09:00:00Z', 'channel': 'LinkedIn', 'note': 'Connected'}],
        },
      ],
    },
  ],
};

void main() {
  setUpAll(initSqfliteForTests);

  test("today's line sums the streams", () {
    expect(outreachTodayLine(_day), '12 of 20 sent, 3 replies');
    expect(outreachTodayLine(const {'streams': []}), isNull);
  });

  testWidgets('the list shows each stream and lead, and a lead opens its dossier', (t) async {
    final s = (await t.runAsync(() => buildTestServices(online: true)))!;
    final snap = s.store.of('outreachDay', '/api/tide/outreach/day')..value = _day;
    await t.pumpWidget(AppScope(services: s, child: MaterialApp(home: Scaffold(body: ListView(children: [LeadsSection(snapshot: snap)])))));
    await t.pump();
    expect(find.textContaining('WABBA UAE'), findsOneWidget);
    await t.tap(find.text('Amira Haddad'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('lead-dossier')), findsOneWidget);
    expect(find.text('· Hires abroad'), findsOneWidget);
    expect(find.text('Opened a new office'), findsOneWidget);
    expect(find.text('LinkedIn: Connected'), findsOneWidget);
  });

  testWidgets('with nothing from tide yet, it says so and invents nothing', (t) async {
    final s = (await t.runAsync(() => buildTestServices(online: true)))!;
    final snap = s.store.of('outreachDay', '/api/tide/outreach/day')..notServed = true;
    await t.pumpWidget(AppScope(services: s, child: MaterialApp(home: Scaffold(body: ListView(children: [LeadsSection(snapshot: snap), OutreachTodayCard(snapshot: snap)])))));
    await t.pump();
    expect(find.byKey(const Key('leads-empty')), findsOneWidget);
    expect(find.byKey(const Key('outreach-today')), findsNothing);
  });
}

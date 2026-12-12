// BI26121216 (Sconl, 12 Dec 2026): one elegant, granular activity timeline across the app.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/data/analytics.dart';
import 'package:isconl/ui/widgets/activity_timeline.dart';
import 'package:isconl/ui/widgets/dashboard/space_overview.dart';

void main() {
  final today = DateTime(2026, 12, 12);
  final entries = [
    ActivityEntry(day: today, kind: 'visit', title: '3 visits', count: 3),
    ActivityEntry(day: today, kind: 'time', title: 'Time on screen', duration: const Duration(minutes: 42)),
    ActivityEntry(day: today.subtract(const Duration(days: 1)), kind: 'change', title: '2 changes made', count: 2),
  ];

  testWidgets('groups by day with labels and totals, and filters by kind', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ActivityTimeline(entries: entries, today: today))));
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('2 items · 42m'), findsOneWidget);
    await t.tap(find.byKey(const Key('activity-filter-change')));
    await t.pump();
    expect(find.text('Today'), findsNothing);
    expect(find.text('2 changes made'), findsOneWidget);
  });

  testWidgets('empty says so', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: ActivityTimeline(entries: [], emptyText: 'Nothing yet.'))));
    expect(find.text('Nothing yet.'), findsOneWidget);
  });

  test('space entries: visits, time with its destinations, changes with the offline share', () {
    final d = AnalyticsDay(today, counts: {'space.open:rhythm': 2, 'act:rhythm': 3, 'act.queued:rhythm': 1}, seconds: {
      'space.time:rhythm': 600,
      'tab.time:rhythm/Habits': 400,
      'tab.time:rhythm/Insights': 200,
    });
    final e = spaceActivityEntries('rhythm', AnalyticsWindow([d]));
    expect(e.map((x) => x.kind), ['visit', 'time', 'change']);
    expect(e[1].detail, contains('Habits 6m'));
    expect(e[2].detail, contains('1 waited offline'));
  });
}

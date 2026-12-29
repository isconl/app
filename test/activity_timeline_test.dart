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

  // BI26121240: iSpark's Activity layout, shared by every Activity destination.
  test('streaks: active days, current streak from yesterday when today is empty, best run', () {
    final days = [for (final n in [1, 2, 3, 7, 8, 9, 10, 11]) today.subtract(Duration(days: n))];
    final s = activityStreaks(days, today);
    expect(s.active, 8);
    expect(s.streak, 3);
    expect(s.best, 5);
  });

  testWidgets('ActivityPage: summary card with the caption and heat map, then the timeline', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: ActivityPage(title: 'Rhythm activity', entries: entries, today: today, weeks: 13, windowDays: 91)),
    ));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('activity-summary')), findsOneWidget);
    expect(find.text('RHYTHM ACTIVITY'), findsOneWidget);
    expect(find.text('2 active days in the last 91 days · streak 2 d (best 2)'), findsOneWidget);
    expect(find.byKey(const Key('activity-heatmap')), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('2 items · 42m'), findsOneWidget);
  });

  testWidgets('ActivityPage takes a view\'s own map, caption and top cards', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ActivityPage(
          title: 'Study activity',
          caption: 'custom caption',
          map: const SizedBox(key: Key('own-map'), height: 10),
          top: const [Text('now card')],
          entries: entries,
          today: today,
        ),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('now card'), findsOneWidget);
    expect(find.text('custom caption'), findsOneWidget);
    expect(find.byKey(const Key('own-map')), findsOneWidget);
    expect(find.byKey(const Key('activity-heatmap')), findsNothing);
  });
}

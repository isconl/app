import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/data/analytics.dart';
import 'package:isconl/ui/widgets/dashboard/space_dashboard.dart';
import 'package:isconl/ui/widgets/dashboard/space_overview.dart';

import '../console/fakes.dart';

void main() {
  group('BI26112930 analytics log', () {
    test('counts, timers and the hour profile land in the day and survive a flush', () async {
      var now = DateTime(2026, 11, 29, 9, 0);
      final kv = MemoryKv();
      final a = Analytics(clock: () => now);
      await a.attach(kv);
      a.viewSpace('calendar', 'Overview');
      now = now.add(const Duration(minutes: 3));
      a.viewSpace('calendar', 'Equicycle');
      now = now.add(const Duration(minutes: 2));
      a.viewSpace('study', 'Overview');
      a.action('calendar', 'Add event', queued: true);
      await a.flush();
      final b = Analytics(clock: () => now);
      await b.attach(kv);
      final w = await b.window(7);
      final d = w.today;
      expect(d.count('space.open:calendar'), 1);
      expect(d.secs('space.time:calendar'), 300);
      expect(d.secs('tab.time:calendar/Overview'), 180);
      expect(d.secs('tab.time:calendar/Equicycle'), 120);
      expect(d.count('act:calendar'), 1);
      expect(d.count('act.queued:calendar'), 1);
      expect(d.hours[9], greaterThan(0));
      expect(w.days.length, 7);
    });

    test('a timer is capped at four hours, and running timers show in today', () async {
      var now = DateTime(2026, 11, 29, 1);
      final a = Analytics(clock: () => now);
      await a.attach(MemoryKv());
      a.start('app.time');
      now = now.add(const Duration(minutes: 10));
      expect((await a.window(1)).today.secs('app.time'), 600);
      now = now.add(const Duration(hours: 9));
      a.stop('app.time');
      expect((await a.window(1)).today.secs('app.time'), 4 * 3600);
    });

    test('streaks count back from today, or yesterday when today is still empty', () {
      final days = [
        for (var i = 0; i < 5; i++)
          AnalyticsDay(DateTime(2026, 11, 25 + i), counts: {if (i != 1 && i != 4) 'space.open:x': 1}),
      ];
      expect(AnalyticsWindow(days).streak((d) => d.count('space.open:x') > 0), 2);
    });
  });

  group('BI26112930 the shared layout', () {
    testWidgets('a square hero, two rows beside it, a three-stat strip, then large cards and pairs; a card opens its detail',
        (tester) async {
      tester.view.physicalSize = const Size(420, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SpaceDashboard(
              hero: DashHero(
                main: const DashStat(label: 'Today', value: 42),
                second: const DashStat(label: 'day streak', value: 6),
              ),
              side: const [DashStat(label: 'A', value: 1), DashStat(label: 'B', value: 2)],
              tri: const [DashStat(label: 'x', value: 3), DashStat(label: 'y', value: 4), DashStat(label: 'z', value: 5)],
              blocks: [
                DashBlock(
                  title: 'Last 30 days',
                  child: const DashBars(values: [1, 2, 3]),
                  pair: [
                    DashStat(label: 'P', value: 7, detail: (_) => const Text('the detail')),
                    const DashStat(label: 'Q', value: 8),
                  ],
                ),
              ],
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final hero = tester.getSize(find.byKey(const ValueKey('dash-hero')));
      expect((hero.width - hero.height).abs(), lessThan(1), reason: 'the hero is square');
      expect(find.text('42'), findsOneWidget);
      expect(find.byType(VerticalDivider), findsNWidgets(2), reason: 'a thin line between the three stats');
      expect(find.text('LAST 30 DAYS'), findsOneWidget);
      await tester.tap(find.text('P'));
      await tester.pumpAndSettle();
      expect(find.text('the detail'), findsOneWidget);
    });

    test('a space overview reads its own numbers from the log', () {
      final w = AnalyticsWindow([
        for (var i = 0; i < 14; i++)
          AnalyticsDay(DateTime(2026, 11, 16 + i), counts: {'space.open:study': 1, 'tab.open:study/Campus': 1}, seconds: {
            'space.time:study': i < 7 ? 60 : 120,
            'tab.time:study/Campus': 100,
          }),
      ]);
      final u = SpaceUsage('study', w);
      expect(u.todaySecs, 120);
      expect(u.weekSecs, 840);
      expect(u.prevWeekSecs, 420);
      expect(u.streak, 14);
      expect(u.topTab, 'Campus');
    });
  });
}

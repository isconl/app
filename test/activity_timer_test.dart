// BI26121214: hub Today's timer adds hours up by where they went, and hub's Notices orders what needs Sconl.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/services/activity_timer.dart';
import 'package:isconl/ui/widgets/activity_timer_card.dart';
import 'package:isconl/ui/widgets/notices_panel.dart';

import 'support/test_services.dart';

void main() {
  final now = DateTime(2026, 12, 12, 15);

  test('hours add up by engagement for work and by label otherwise, clipped to the window', () {
    final runs = [
      TimedRun(id: 'a', label: 'calls', work: true, engagement: 'wabba', start: DateTime(2026, 12, 12, 9), end: DateTime(2026, 12, 12, 11)),
      TimedRun(id: 'b', label: 'site', work: true, engagement: 'viva', start: DateTime(2026, 12, 12, 11), end: DateTime(2026, 12, 12, 11, 30)),
      TimedRun(id: 'c', label: 'gym', work: false, start: DateTime(2026, 12, 11, 23), end: DateTime(2026, 12, 12, 0, 45)),
      TimedRun(id: 'd', label: 'reading', work: false, start: DateTime(2026, 12, 12, 14, 20)), // still running
    ];
    final today = hoursByBucket(runs, from: DateTime(2026, 12, 12), to: DateTime(2026, 12, 13), now: now);
    expect(today.keys.first, 'wabba');
    expect(today['wabba'], const Duration(hours: 2));
    expect(today['viva'], const Duration(minutes: 30));
    expect(today['gym'], const Duration(minutes: 45), reason: 'clipped at midnight');
    expect(today['reading'], const Duration(minutes: 40), reason: 'a running timer counts to now');
    expect(hoursWords(const Duration(minutes: 85)), '1 h 25 min');
  });

  testWidgets('start a work timer for an engagement, see it run, stop it, and it is in the summary', (t) async {
    t.view.physicalSize = const Size(400, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final services = (await t.runAsync(() => buildTestServices(ScriptedApi({}))))!;
    final timer = ActivityTimer(services.db);
    await t.pumpWidget(AppScope(
      services: services,
      child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: ActivityTimerCard(timer: timer)))),
    ));
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(find.byKey(const Key('timer-start')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('timer-label')), 'Candidate calls');
    await t.tap(find.byKey(const Key('timer-eng-viva')));
    await t.pump();
    await t.runAsync(() async {
      await t.tap(find.byKey(const Key('timer-go')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(timer.running?.engagement, 'viva');
    expect(find.byKey(const Key('timer-elapsed')), findsOneWidget);
    await t.runAsync(() async {
      await t.tap(find.byKey(const Key('timer-stop')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pump();
    expect(timer.running, isNull);
    expect(timer.runs.single.label, 'Candidate calls');
    expect(find.byKey(const Key('timer-total')), findsOneWidget);
  });

  test('notices put refusals and updates before routine ones', () {
    final ordered = orderNotices(const [
      Notice(key: 'n', icon: Icons.notifications, color: Colors.green, title: 'b note', rank: 5),
      Notice(key: 'waiting', icon: Icons.cloud, color: Colors.amber, title: 'waiting', rank: 3),
      Notice(key: 'refused', icon: Icons.error, color: Colors.red, title: 'refused', rank: 0),
    ]);
    expect(ordered.map((n) => n.key), ['refused', 'waiting', 'n']);
  });
}

// BI26122355: an engagement's workspace: the numbers behind it, what needs him, and its six views at phone width.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/data/hold_data.dart';
import 'package:isconl/services/engagement_stats.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/ui/views/corporate.dart';
import 'package:isconl/ui/views/docket_engagement.dart';
import 'package:isconl/ui/views/docket_workspace.dart';

import 'support/test_services.dart';

class _Hold implements HoldApi {
  @override
  Future<List<HoldEntry>> search(String q, {int limit = 60}) async => [
        HoldEntry(path: 'w/a.pdf', name: 'a.pdf', isFolder: false, size: 10, modified: DateTime(2026, 12, 1)),
        HoldEntry(path: 'w/b.png', name: 'b.png', isFolder: false, size: 10, modified: DateTime(2026, 12, 2)),
      ];
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

final overview = {
  'kpi': {'sent': 40, 'sent_before': 20, 'replies': 10, 'talks': 3, 'open_deals': 2, 'overdue': 1, 'followups': 4, 'mine_week': 5, 'cap': 25},
  'steps': ['sourced', 'contacted', 'replied', 'talked'],
  'total': {'sourced': 100, 'contacted': 50, 'replied': 10, 'talked': 4},
  'keys': ['2026-12-22', '2026-12-23'],
  'daily': {'sent': [20, 20], 'replies': [4, 6]},
  'needs_me': [
    {'kind': 'reply', 'contact': 'c1', 'first': 'Ann', 'last': 'Lee', 'what': 'Answer Ann'},
  ],
};
final circle = {
  'people': [
    {'ID': 'a', 'NAME': 'Ann Lee', 'GROUP': 'wabba', 'dueIn': -3},
    {'ID': 'b', 'NAME': 'Ben Oduor', 'GROUP': 'wabba', 'dueIn': 9},
  ],
};
final rows = {
  'rows': [
    {'id': 'WW1', 'project': 'wabba', 'type': 'work', 'title': 'Draft the sheet', 'status': 'ready'},
    {'id': 'WW2', 'project': 'wabba', 'type': 'plan', 'title': 'Pick the fee', 'status': 'blocked', 'blockedOn': ['sconl:decision']},
  ],
};

void main() {
  final now = DateTime(2026, 12, 24);

  test('contact cover buckets by age and gives the share in touch', () {
    final c = ContactCover.from([now, now.subtract(const Duration(days: 20)), now.subtract(const Duration(days: 90)), null], now);
    expect([c.week, c.month, c.older, c.never, c.warm], [1, 1, 1, 1, 50]);
    expect(const ContactCover().warm, isNull);
  });

  test('money adds up and names the open months', () {
    final m = EngagementMoney.from([
      {'month': 'Oct', 'fee': 100, 'paid': 100, 'currency': 'EUR'},
      {'month': 'Nov', 'fee': 100, 'paid': 40, 'currency': 'EUR'},
    ]);
    expect([m.billed, m.paid, m.owed], [200, 140, 60]);
    expect(m.unpaid, ['Nov']);
    expect(m.share, 0.7);
  });

  test('the funnel names its narrowest step after first contact', () {
    final o = OutreachStats.from(overview)!;
    expect(o.replyRate, 25);
    expect(o.conversion(1), 50);
    expect(o.steps[o.narrowest!].$1, 'replied');
    expect(OutreachStats.from({}), isNull);
  });

  test('what needs him comes urgent first, and the brief carries no name or amount', () {
    final o = OutreachStats.from(overview);
    final a = attentionFor(
        money: EngagementMoney.from([{'month': 'Nov', 'fee': 100, 'paid': 40}]), work: const WorkCount(mine: 1, ready: 2), overduePeople: 1, cover: const ContactCover(older: 3), outreach: o);
    expect(a.map((x) => x.tab), [EngagementTab.outreach, EngagementTab.record, EngagementTab.work, EngagementTab.outreach, EngagementTab.people, EngagementTab.people]);
    expect(a.takeWhile((x) => x.urgent).length, 3);
    final b = engagementBrief('WABBA', work: const WorkCount(mine: 1, ready: 2), cover: const ContactCover(week: 1), outreach: o, now: now);
    expect(b, contains('3 open'));
    expect(b, isNot(contains('Ann')));
    expect(b, isNot(contains('60')));
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> show(WidgetTester t, Widget child) async {
    t.view.physicalSize = const Size(400, 2600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final services = (await t.runAsync(() => buildTestServices(ScriptedApi({
          '/api/tide/t/overview': overview,
          '/api/circle': circle,
          '/api/slate/rows': rows,
        }))))!;
    await t.runAsync(() => services.store.circle.refresh());
    await t.pumpWidget(AppScope(services: services, child: MaterialApp(theme: buildTheme(), home: Scaffold(body: child))));
    await settle(t);
  }

  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 11));
  }

  final wabba = docketEngagements(null).firstWhere((e) => e.key == 'wabba');

  testWidgets('all six views draw at phone width, and a need opens its view', (t) async {
    await show(t, EngagementView(engagement: wabba, holdApi: _Hold()));
    expect(find.byKey(const Key('engagement-dashboard')), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(find.text('1 row waits on you'));
    await settle(t);
    expect(find.text('Draft the sheet'), findsOneWidget);
    await t.tap(find.byKey(const Key('work-waits on you')));
    await settle(t);
    expect(find.text('Draft the sheet'), findsNothing);
    expect(find.text('Pick the fee'), findsOneWidget);
    for (final (label, key) in [('outreach', 'engagement-outreach'), ('people', 'engagement-person-Ann Lee'), ('files', 'files-pdf')]) {
      await t.ensureVisible(find.byKey(ValueKey('engagement-tab-$label')));
      await t.tap(find.byKey(ValueKey('engagement-tab-$label')));
      await settle(t);
      expect(find.byKey(Key(key)), findsOneWidget, reason: label);
      expect(t.takeException(), isNull, reason: label);
    }
    await t.ensureVisible(find.byKey(const ValueKey('engagement-tab-record')));
    await t.tap(find.byKey(const ValueKey('engagement-tab-record')));
    await settle(t);
    expect(find.text('Nothing on record yet'), findsOneWidget);
    await end(t);
  });

  testWidgets('the overview leads with what needs him across engagements', (t) async {
    await show(t, const DocketDashboard());
    expect(find.text('ACROSS EVERY ENGAGEMENT'), findsOneWidget);
    expect(find.byKey(const Key('docket-need-0-wabba-outreach')), findsOneWidget);
    expect(t.takeException(), isNull);
    await end(t);
  });
}

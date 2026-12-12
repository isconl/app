// BI26121226: the current engagement's outreach funnel, from hub's outreach log or counted from circle.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/engagement_funnel.dart';
import 'package:isconl/ui/views/engagement_analytics.dart';

void main() {
  test('counted from circle: a later stage counts in every stage before it; response kinds tallied', () {
    final f = funnelFromCircle('wabba', [
      {'TAGS': 'wabba'},
      {'TAGS': 'wabba,responded,resp:interested'},
      {'TAGS': 'wabba,call,resp:interested'},
      {'TAGS': 'wabba,onboarding,resp:later'},
      {'TAGS': 'viva,responded'},
    ]);
    expect(f.of('reached'), 4);
    expect(f.of('responded'), 3);
    expect(f.of('call'), 2);
    expect(f.of('onboarding'), 1);
    expect(f.responseRate, 75);
    expect(f.responses, {'interested': 2, 'later': 1});
    expect(f.fromServer, isFalse);
  });

  test('the outreach log answer is read as is', () {
    final f = parseFunnel('wabba', {
      'stages': {'reached': 100, 'responded': 25, 'call': 5},
      'responses': {'interested': 10},
      'days': [
        {'date': '2026-12-12', 'reached': 20, 'responded': 4},
      ],
    });
    expect(f.fromServer, isTrue);
    expect(f.of('reached'), 100);
    expect(f.conversion(1), 25);
    expect(f.days.single.reached, 20);
  });

  testWidgets('the view shows the headline numbers, every funnel stage and the trend', (t) async {
    t.view.physicalSize = const Size(400, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final f = parseFunnel('wabba', {
      'stages': {'reached': 40, 'responded': 10, 'conversation': 6, 'call': 3, 'clicked': 2, 'candidate': 2, 'onboarding': 1},
      'responses': {'interested': 5, 'not now': 3},
      'days': [for (var i = 1; i <= 7; i++) {'date': '2026-12-0$i', 'reached': i * 2, 'responded': i}],
    });
    await t.pumpWidget(MaterialApp(home: Scaffold(body: EngagementAnalyticsView(funnel: f))));
    await t.pump();
    expect(find.text('WABBA outreach'), findsOneWidget);
    expect(find.text('25%'), findsWidgets);
    for (final (k, _) in funnelStages) {
      expect(find.byKey(Key('funnel-$k')), findsOneWidget);
    }
    expect(find.byKey(const Key('engagement-trend')), findsOneWidget);
    expect(find.text('interested · 5'), findsOneWidget);
  });
}

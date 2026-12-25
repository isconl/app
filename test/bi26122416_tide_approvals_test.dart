// BI26122416 and BI26122502: Approvals, campaign labels, the weekly winner and event changes in QTide, and one search
// control on People. The app never approves a draft: that is his act on tide's own page.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/api/client.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/ui/views/tide/tide_home.dart';

import 'support/test_services.dart';

class _Api extends ScriptedApi {
  _Api()
      : super({
          '/api/tide/t/list_drafts': {
            'drafts': [
              {'id': 'd1', 'contact': 'p1', 'first': 'Ada', 'last': 'Lark', 'channel': 'linkedin', 'purpose': 'first message', 'text': 'Hello Ada', 'status': 'draft', 'campaign': 'pilot', 'created': '2026-12-20'},
              {'id': 'd2', 'contact': 'p2', 'first': 'Ben', 'last': 'Moor', 'channel': 'email', 'purpose': 'reply', 'text': 'Thank you Ben', 'status': 'draft', 'campaign': '', 'created': '2026-12-22'},
              {'id': 'd3', 'contact': 'p3', 'first': 'Cy', 'last': 'Dunn', 'channel': 'email', 'purpose': 'follow-up', 'text': 'Any news?', 'status': 'approved', 'campaign': '', 'created': '2026-12-21'},
            ],
          },
          '/api/tide/t/campaigns': {
            'campaigns': [
              {'id': 'c', 'name': 'The long pilot name', 'label': 'Pilot Group', 'tag': 'pilot', 'counts': {}},
            ],
          },
          '/api/tide/t/find_people': {
            'contacts': [
              {'id': 'p1', 'first': 'Ada', 'last': 'Lark', 'tags': ['pilot', 'vip']},
            ],
            'matched': 1,
          },
          '/api/tide/t/free_times': {
            'free': ['2027-01-07 09:00', '2027-01-07 09:30'],
          },
        });
  final posted = <(String, Map<String, dynamic>)>[];
  @override
  Future<dynamic> postJson(String path, Map<String, dynamic> body, {bool cold = false, bool queueIfOffline = true}) async {
    posted.add((path, body));
    return {'ok': true};
  }
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  Future<_Api> show(WidgetTester t, Widget child, {bool online = true}) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    final api = _Api();
    final services = (await t.runAsync(() => buildTestServices(api as ApiClient)))!;
    services.sync.online = online;
    await t.pumpWidget(AppScope(services: services, child: MaterialApp(home: Scaffold(body: child))));
    await _settle(t);
    return api;
  }

  test('replies wait first, then first messages; approved ones stand apart', () {
    final s = sortDrafts([
      {'id': 'a', 'purpose': 'first message', 'status': 'draft'},
      {'id': 'b', 'purpose': 'reply', 'status': 'draft'},
      {'id': 'c', 'purpose': 'reply', 'status': 'approved'},
    ]);
    expect([for (final d in s.waiting) d['id']], ['b', 'a']);
    expect(s.ready.single['id'], 'c');
  });

  test('a campaign shows its short label, and other tags show nothing', () {
    final c = [
      {'tag': 'pilot', 'label': 'Pilot Group', 'name': 'Long'},
      {'tag': 'x', 'label': '', 'name': 'Named'},
    ];
    expect(campaignLabels(c, ['vip', 'pilot', 'x', '']), ['Pilot Group', 'Named']);
  });

  testWidgets('approvals lists what waits, opens a message, and posts nothing', (t) async {
    final api = await show(t, const TideApprovals());
    expect(find.text('Waiting for you · 2'), findsOneWidget);
    expect(find.text('Approved, ready to send · 1'), findsOneWidget);
    expect(find.text('Pilot Group'), findsOneWidget);
    expect(t.getTopLeft(find.byKey(const Key('tide-approval-d2'))).dy, lessThan(t.getTopLeft(find.byKey(const Key('tide-approval-d1'))).dy));
    await t.tap(find.byKey(const Key('tide-approval-d2')));
    await t.pump();
    expect(find.text('Open the conversation'), findsOneWidget);
    expect(api.posted, isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('offline, the last list still reads and approving says it needs a connection', (t) async {
    await show(t, const TideApprovals(), online: false);
    expect(find.textContaining('Approving needs a connection'), findsOneWidget);
    await t.tap(find.byKey(const Key('tide-approve')));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('You can still read the drafts here'), findsOneWidget);
  });

  testWidgets('People has no second search bar; the search screen has the one field', (t) async {
    await show(t, const TidePeople());
    expect(find.byKey(const Key('tide-search')), findsNothing);
    expect(find.text('Pilot Group'), findsOneWidget);
    await show(t, const TidePeople(autofocus: true));
    expect(find.byKey(const Key('tide-search')), findsOneWidget);
  });

  testWidgets('an event that waits for a yes can be made firm, or moved to an open time', (t) async {
    late BuildContext ctx;
    final api = await show(t, Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    }));
    final e = {'id': 'e1', 'title': 'Call with Ada', 'at': '2027-01-06 11:00', 'status': 'tentative', 'own': true};
    openTideEvent(ctx, e, onChanged: () {});
    await _settle(t);
    expect(find.byKey(const Key('tide-free-times')), findsOneWidget);
    await t.tap(find.byKey(const Key('tide-event-firm')));
    await _settle(t);
    expect(api.posted.single.$1, '/api/tide/t/update_event');
    expect(api.posted.single.$2, {'id': 'e1', 'status': 'firm'});
    openTideEvent(ctx, e, onChanged: () {});
    await _settle(t);
    await t.tap(find.textContaining('09:30'));
    await _settle(t);
    expect(api.posted.last.$2, {'id': 'e1', 'at': '2027-01-07 09:30'});
    expect(t.takeException(), isNull);
  });
}

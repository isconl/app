// BI26122353: the Home checkpoint and revenue actions follow the clock, with or without the engines.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/services/home_focus.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/ui/widgets/checkpoint_card.dart';
import 'package:isconl/ui/widgets/revenue_actions_card.dart';
import 'package:slate_ui/slate_ui.dart' show RowSummary;

import 'support/test_services.dart';

// 24 Dec 2026 is a Thursday; 06:00 UTC is 09:00 in Nairobi.
final morning = DateTime.utc(2026, 12, 24, 6);

const tide = {
  'needs_me': [
    {'kind': 'followup', 'contact': 'c9', 'first': 'Fay', 'last': '', 'what': 'Follow up: no reply yet', 'date': '2026-12-20'},
    {'kind': 'followup', 'contact': 'c8', 'first': 'Gus', 'last': '', 'what': 'Follow up: no reply yet', 'date': '2026-12-21'},
    {'kind': 'due', 'contact': 'c2', 'first': 'Ben', 'last': 'Oro', 'what': 'Send the terms', 'date': '2026-12-24', 'company': 'Acme'},
    {'kind': 'reply', 'contact': 'c1', 'first': 'Ann', 'last': 'Lee', 'what': 'Wrote on linkedin: answer them', 'date': '2026-12-22'},
  ],
};
const finance = {
  'incomes': {
    'streams': [
      {'ID': 'i1', 'NAME': 'Retainer', 'RECURS': 'monthly', 'STATUS': 'active', 'dueDay': 20, 'begun': true, 'received': 0, 'overdue': false},
      {'ID': 'i2', 'NAME': 'Paid one', 'RECURS': 'monthly', 'STATUS': 'active', 'dueDay': 5, 'begun': true, 'received': 100, 'overdue': false},
    ],
  },
};
Map<String, dynamic> day(String date) => {
      'date': date,
      'blocks': [
        {'id': 'b1', 'name': 'Creator', 'axis': 'creator', 'startClock': '08:00', 'endClock': '11:00', 'items': [
          {'id': 'X1', 'title': 'Write the offer page for the new clients', 'kind': 'slate', 'project': 'Sconl'},
        ]},
        {'id': 'b2', 'name': 'People', 'axis': 'connection', 'startClock': '11:00', 'endClock': '13:00', 'items': []},
      ],
    };

void main() {
  group('revenue actions', () {
    test('a waiting reply first, then late income, then the deal step; three at most', () {
      final a = revenueActions(tide: tide, finance: finance, now: morning);
      expect(a.map((x) => x.key), ['tide:c1:reply', 'income:i1', 'tide:c2:due']);
      expect(a.first.title, 'Ann Lee: wrote on linkedin: answer them');
      expect(a.first.line, 'waiting 2 d');
      expect(a[2].line, 'Acme · today');
    });

    test('with no connection, a step due at the last sync reads as late the day after', () {
      final a = revenueActions(tide: tide, now: morning.add(const Duration(days: 1)));
      expect(a[1].late, isTrue);
      expect(a[1].line, 'Acme · since yesterday');
    });

    test('follow-ups are one line, and slate rows fill what is left', () {
      final a = revenueActions(tide: {'needs_me': (tide['needs_me']! as List).take(2).toList()}, rows: const [
        RowSummary(id: 'W1', project: 'sconl', type: 'work', title: 'Publish the case', status: 'ready', subset: 'growth'),
        RowSummary(id: 'W2', project: 'sconl', type: 'work', title: 'Other', status: 'ready'),
      ], now: morning);
      expect(a.map((x) => x.title), ['Follow up 2 people', 'Publish the case']);
    });
  });

  group('the checkpoint', () {
    const server = {'label': 'FOCUS CHECKPOINT', 'heading': 'Write the offer', 'subhead': 'It opens the week', 'status': 's', 'route': 'task', 'taskId': 'T1'};

    test('the server speaks while its block is running', () {
      final cp = resolveCheckpoint(server: server, fetchedAt: morning, day: day('2026-12-24'), now: morning.add(const Duration(minutes: 90)))!;
      expect(cp.fromPhone, isFalse);
      expect(cp.heading, 'Write the offer');
    });

    test('once that block is over the phone says what is next', () {
      final later = morning.add(const Duration(hours: 3));
      final cp = resolveCheckpoint(server: server, fetchedAt: morning, day: day('2026-12-24'), actions: revenueActions(tide: tide, now: later), now: later)!;
      expect(cp.fromPhone, isTrue);
      expect(cp.label, 'PEOPLE CHECKPOINT');
      expect(cp.heading, 'Answer Ann Lee');
      expect(cp.route, 'tide');
    });

    test('yesterday\'s copy is never shown as today\'s; the block\'s first item leads', () {
      final cp = resolveCheckpoint(server: server, fetchedAt: morning.subtract(const Duration(days: 3)), day: day('2026-12-24'), now: morning)!;
      expect(cp.heading, 'Write the offer page for the');
      expect(cp.status, 'sconl · X1');
      expect(cp.route, 'slate');
    });

    test('an old plan is not used either; the hour names the label', () {
      final cp = resolveCheckpoint(server: server, fetchedAt: morning.subtract(const Duration(days: 3)), day: day('2026-12-21'), now: morning)!;
      expect(cp.label, 'MORNING CHECKPOINT');
      expect(cp.heading, 'Pick one thing');
    });

    test('a "clear day" gives way to a client who is waiting', () {
      const clear = {'label': 'MORNING CHECKPOINT', 'heading': 'A clear day ahead', 'route': 'tasks', 'taskId': null};
      expect(resolveCheckpoint(server: clear, fetchedAt: morning, day: null, actions: revenueActions(tide: tide, now: morning), now: morning)!.heading, 'Answer Ann Lee');
      expect(resolveCheckpoint(server: clear, fetchedAt: morning, day: null, now: morning)!.heading, 'A clear day ahead');
    });

    test('a phone that has never synced shows nothing', () => expect(resolveCheckpoint(now: morning), isNull));
  });

  testWidgets('offline, the cards draw from the phone and an unsynced list never says there is nothing to do', (t) async {
    t.view.physicalSize = const Size(400, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final services = (await t.runAsync(() => buildTestServices(ScriptedApi({}), online: false)))!;
    await t.pumpWidget(AppScope(
      services: services,
      child: MaterialApp(theme: buildTheme(), home: Scaffold(body: ListView(children: const [CheckpointCard(), RevenueActionsCard()]))),
    ));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump(const Duration(milliseconds: 100));
    services.store.of('tideOverview30', '/api/tide/t/overview?days=30')
      ..value = null
      ..notifyListeners();
    for (final r in ['all', 'sconl', 'wabba']) {
      services.store.detail('slaterows', r, '').value = null;
    }
    services.store.checkpoint.notifyListeners();
    await t.pump();
    expect(find.byKey(const Key('revenue-unsynced')), findsOneWidget);
    services.store.of('tideOverview30', '')
      ..value = tide
      ..fetchedAt = DateTime.now().subtract(const Duration(hours: 5))
      ..notifyListeners();
    await t.pump();
    expect(find.textContaining('Ann Lee'), findsOneWidget);
    expect(find.text('stale: 5 h'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 11));
  });
}

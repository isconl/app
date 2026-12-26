import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/api/client.dart';
import 'package:isconl/data/ai_seats.dart';
import 'package:isconl/ui/views/slate_seats.dart';

import 'support/test_services.dart';

void main() {
  final now = DateTime(2026, 12, 26, 9);
  int s(Duration d) => now.add(d).millisecondsSinceEpoch ~/ 1000;

  final slate = {
    'line': 'One is free now.',
    'seats': [
      {'id': 1, 'label': 'Claude, work', 'provider': 'claude', 'account': 'work', 'plan': 'Max', 'status': 'available', 'limits': [
        {'name': 'five_hour', 'words': '5-hour limit', 'usedPct': 42, 'resetsAt': s(const Duration(hours: 3, minutes: 20))},
      ]},
      {'id': 2, 'label': '', 'provider': 'agy', 'account': '', 'status': 'waiting', 'nextFreeAt': s(const Duration(hours: 30)), 'limits': [
        {'name': 'gemini-weekly', 'usedPct': 100, 'resetsAt': s(const Duration(hours: -1)), 'shouldBeFree': true},
      ]},
    ],
    'moved': {'matched': 1, 'added': 0, 'notMoved': [{'account': 'old', 'provider': 'x', 'reason': 'unknown provider'}]},
  };

  Future<ScriptedApi> pump(WidgetTester t, Map<String, Object> answers, {Object? kept}) async {
    t.view.physicalSize = const Size(400, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = ScriptedApi(answers);
    final services = (await t.runAsync(() => buildTestServices(api)))!;
    if (kept != null) await t.runAsync(() => services.db.putSnapshot('slate_seats', kept));
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SlateSeatsTab(source: AiSeatsSource(api, services.db), clock: () => now))));
    for (var i = 0; i < 10; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump();
    }
    return api;
  }

  testWidgets('each seat shows its limits, a countdown and the clock time, and what did not move', (t) async {
    final api = await pump(t, {'/api/slate/seats': slate});
    expect(find.text('One is free now.'), findsOneWidget);
    expect(find.text('work · Max'), findsOneWidget);
    expect(find.text('42% used'), findsOneWidget);
    expect(find.text('resets in 3h 20m (Sat 12:20)'), findsOneWidget);
    expect(find.text('should be free now'), findsOneWidget);
    expect(find.text('Free in 1d 6h (Sun 15:00)'), findsOneWidget);
    expect(find.textContaining('old did not move'), findsOneWidget);
    expect(api.asked.where((p) => p.startsWith('/api/accounts')), isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a hub without the new route still shows the seats, unread ones not called free', (t) async {
    await pump(t, {
      '/api/slate/seats': ApiException(404, 'Not found'),
      '/api/accounts/seats': {'items': [
        {'account': 'a', 'provider': 'claude', 'status': 'available', 'five_hour_pct': 10, 'seven_day_pct': 61},
        {'account': 'b', 'provider': 'agy', 'status': 'available'},
      ]},
    });
    expect(find.text('1 of 2 free now.'), findsOneWidget);
    expect(find.text('61% used'), findsOneWidget);
    expect(find.text('No reading'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('with no connection the last seats show, saying so', (t) async {
    await pump(t, {'/api/slate/seats': ApiException(0, 'offline')}, kept: slate);
    expect(find.text('42% used'), findsOneWidget);
    expect(find.byKey(const Key('seats-kept')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}

// BI26121522: the AI service view: the day's notes it sends, the provider and usage cards, and its state before the
// server has the routes.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/api/client.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/data/lesson_notes.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/ui/views/ai_service_view.dart';

import 'support/test_services.dart';

const _providers = {
  'active': {'provider': 'groq', 'model': 'openai/gpt-oss-120b', 'allowPaid': false, 'dailyTokenCap': 200000},
  'providers': [
    {'id': 'groq', 'label': 'Groq', 'defaultModel': 'openai/gpt-oss-120b', 'hasKey': true, 'free': 'every model'},
    {'id': 'openrouter', 'label': 'OpenRouter', 'defaultModel': '', 'hasKey': false, 'free': 'models ending :free'},
  ],
};
const _usage = {
  'persisted': true,
  'today': {'tokens': 1500, 'cap': 200000},
  'total': {'calls': 3, 'tokensIn': 12000, 'tokensOut': 345, 'failed': 1},
  'tasks': [{'task': 'notes.distil', 'calls': 3, 'tokensIn': 12000, 'tokensOut': 345}],
  'models': [{'model': 'groq openai/gpt-oss-120b', 'calls': 3, 'tokensIn': 12000, 'tokensOut': 345}],
};

void main() {
  test('a day\'s notes: only that day, oldest first, undated ones left out', () {
    final day = DateTime(2026, 12, 16);
    String mark(String id, DateTime at) => '<!-- note id=$id created=${at.toUtc().toIso8601String()} -->';
    final notes = [
      LessonNote(course: 'a', file: 'x.md', text: '${mark('late', day.add(const Duration(hours: 20)))}\nEvening\n${mark('old', day.subtract(const Duration(hours: 1)))}\nThe day before'),
      LessonNote(course: 'b', file: 'y.md', text: '${mark('early', day.add(const Duration(hours: 7, minutes: 5)))}\nMorning'),
      const LessonNote(course: 'c', file: 'z.md', text: 'No marker, no time'),
    ];
    expect(notesOfDay(notes, day), [
      {'id': 'early', 'at': '07:05', 'text': 'Morning'},
      {'id': 'late', 'at': '20:00', 'text': 'Evening'},
    ]);
    expect(tokenCount(999), '999');
    expect(tokenCount(12345), '12.3k');
  });

  Future<void> pump(WidgetTester t, Map<String, Object> answers) async {
    t.view.physicalSize = const Size(400, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final services = (await t.runAsync(() => buildTestServices(ScriptedApi(answers))))!;
    await t.pumpWidget(AppScope(services: services, child: MaterialApp(theme: buildTheme(), home: const AiServiceScreen())));
    for (var i = 0; i < 4; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 11));
  }

  testWidgets('provider, key state and usage at phone width; a day with no notes says so', (t) async {
    await pump(t, {'/api/ai/providers': _providers, '/api/ai/usage': _usage});
    expect(find.text('Key set on the server'), findsOneWidget);
    expect(find.text('3 calls, 12.3k tokens, 1 failed'), findsOneWidget);
    expect(find.text('Today: 1.5k of 200.0k tokens'), findsOneWidget);
    await t.tap(find.text('OpenRouter'));
    await t.pump();
    expect(find.text('No key on the server yet'), findsOneWidget);
    await t.tap(find.byKey(const Key('ai-distil')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('No notes on this phone for today.'), findsOneWidget);
    await end(t);
  });

  testWidgets('before the server has the routes it says so', (t) async {
    await pump(t, {'/api/ai': ApiException(501, 'not implemented', answered: true)});
    expect(find.text('Not on this server yet'), findsOneWidget);
    await end(t);
  });
}

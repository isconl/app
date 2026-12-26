import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/ui/views/codex.dart';
import 'package:isconl/ui/views/deck_new.dart';

import 'support/test_services.dart';

/// BI26100327: scans list, voice notes in the journal, and an idea drafted in Deck.
void main() {
  Future<void> show(WidgetTester t, Map<String, Object> answers, Widget child) async {
    late AppServices services;
    await t.runAsync(() async => services = await buildTestServices(ScriptedApi(answers)));
    await t.pumpWidget(AppScope(services: services, child: MaterialApp(home: Scaffold(body: child))));
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump();
    }
  }

  testWidgets('scans list with date, source and pages, and a tap opens the text', (t) async {
    await show(t, {
      '/api/codex/scans': {
        'scans': [
          {'id': 'S1', 'title': 'Notebook page', 'capturedAt': '2026-10-05', 'source': 'phone', 'pages': 2, 'text': 'What the page says.'},
          {'id': 'S2', 'title': '', 'capturedAt': '', 'source': '', 'pages': 1},
        ],
      },
    }, const CodexScansView());
    expect(find.text('Notebook page'), findsOneWidget);
    expect(find.textContaining('2 pages'), findsOneWidget);
    expect(find.text('Untitled scan'), findsOneWidget);
    await t.tap(find.text('Notebook page'));
    await t.pumpAndSettle();
    expect(find.text('What the page says.'), findsOneWidget);
  });

  testWidgets('no scans keeps the quiet empty page', (t) async {
    await show(t, {'/api/codex/scans': {'scans': <Object>[]}}, const CodexScansView());
    expect(find.text('No scans yet'), findsOneWidget);
  });

  testWidgets('an entry with a voice note offers it and shows the words; one without shows nothing', (t) async {
    await show(t, const {}, const Column(children: [
      EntryVoiceNote({'ID': 'J1', 'DATE': '2026-10-05', 'AUDIO_ID': 'rec-17', 'TRANSCRIPT': 'What was said.'}),
      EntryVoiceNote({'ID': 'J2', 'AUDIO_ID': '-', 'TRANSCRIPT': '-'}),
    ]));
    expect(find.byKey(const Key('entry-voice-play')), findsOneWidget);
    expect(find.text('What was said.'), findsOneWidget);
  });

  test('a take on this phone plays from the phone; anything that is not a recording id plays nothing', () {
    const entry = {'DATE': '2026-10-05', 'AUDIO_ID': 'rec-17'};
    final far = EntryVoiceNote.trackOf(entry, baseUrl: 'https://server.example/', token: 't')!;
    expect(far.uri, 'https://server.example/api/console/recordings/rec-17/audio');
    expect(far.headers, isNotEmpty);
    final near = EntryVoiceNote.trackOf(entry, baseUrl: 'https://server.example', token: 't', onPhone: '/takes/17.m4a')!;
    expect(near.isFile, isTrue);
    expect(near.headers, isNull);
    expect(EntryVoiceNote.trackOf({'AUDIO_ID': '../other'}, baseUrl: 'https://server.example', token: 't'), isNull);
  });

  testWidgets('an idea opens as a blank document with its title and words in place', (t) async {
    await show(t, const {}, const DeckFormScreen(startTitle: 'A small idea', startText: 'Why it matters.'));
    expect(find.text('A small idea'), findsOneWidget);
    expect(find.text('Why it matters.'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });
}

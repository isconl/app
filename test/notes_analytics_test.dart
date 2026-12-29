import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/data/note_time.dart';
import 'package:isconl/data/notes_analytics.dart';
import 'package:isconl/services/quick_nav.dart';
import 'package:isconl/ui/widgets/notes_analytics.dart';

NotePoint p(String id, DateTime at, {int words = 10, String space = 'iSpark', String course = '', String distilled = '', int ms = 0}) =>
    NotePoint(id: id, at: at, words: words, space: space, course: course, courseTitle: course, distilled: distilled, writeMs: ms);

void main() {
  final now = DateTime(2026, 12, 15, 20);

  test('counts, words, spaces, streaks and the previous period', () {
    final pts = [
      p('a', DateTime(2026, 12, 15, 10), words: 30, distilled: 'filed', ms: 120000),
      p('b', DateTime(2026, 12, 15, 11), words: 10, space: 'Rhythm'),
      p('c', DateTime(2026, 12, 14, 9), words: 20, course: 'wabba'),
      p('d', DateTime(2026, 12, 12, 9), words: 5),
      p('old', DateTime(2026, 12, 3, 9), words: 50), // previous 7-day window
    ];
    final s = NotesStats.compute(pts, NotesPeriod.presets[0], now: now);
    expect(s.days, 7);
    expect(s.notes, 4);
    expect(s.words, 65);
    expect(s.prevNotes, 1);
    expect(s.notesByDay.last, 2);
    expect(s.notesBySpace['Rhythm'], 1);
    expect(s.notesByCourse['wabba']!.$2, 1);
    expect(s.currentStreak, 2);
    expect(s.longestStreak, 2);
    expect(s.activeDays, 3);
    expect(s.pending, 3);
    expect(s.distilled['filed'], 1);
    expect(s.writeMinutes, 2);
    expect(s.peakHour, 9);
    expect(s.busiestDayNotes, 2);
    expect(s.pagesOn(pts, 6).map((e) => e.id), ['b', 'a']);
  });

  test('All starts at the first note, custom ranges are inclusive', () {
    final pts = [p('a', DateTime(2026, 1, 1)), p('b', DateTime(2026, 12, 15))];
    final all = NotesStats.compute(pts, NotesPeriod.presets.last, now: now);
    expect(all.start, DateTime(2026, 1, 1));
    expect(all.notes, 2);
    final custom = NotesStats.compute(pts, NotesPeriod('x', from: DateTime(2026, 1, 1), to: DateTime(2026, 1, 1)), now: now);
    expect(custom.days, 1);
    expect(custom.notes, 1);
  });

  test('bucket keeps sums and caps the bar count', () {
    final (v, per) = NotesStats.bucket(List.filled(365, 1));
    expect(v.length <= 31, isTrue);
    expect(v.fold<int>(0, (a, b) => a + b), 365);
    expect(per, 12);
  });

  test('writing time adds gaps, capped while idle', () {
    final t = NoteTime.instance..resetForTest();
    final t0 = DateTime(2026, 12, 15, 10);
    t.tick('n1', t0);
    t.tick('n1', t0.add(const Duration(seconds: 10)));
    t.tick('n1', t0.add(const Duration(minutes: 10)));
    expect(t.all['n1'], 10000 + NoteTime.idleCap.inMilliseconds);
    t.resetForTest();
  });

  testWidgets('the analytics draw for an empty and a busy period', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final pts = [
      for (var i = 0; i < 40; i++) p('n$i', now.subtract(Duration(hours: i * 7)), words: 5 + i, space: i.isEven ? 'iSpark' : 'Hub', course: i.isEven ? 'real-talk' : ''),
    ];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: NotesAnalytics(points: pts, now: now)))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('notes-analytics')), findsOneWidget);
    expect(find.text('NOTES PER DAY'), findsOneWidget);
    await tester.tap(find.text('Year'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: NotesAnalytics(points: const [], now: now)))));
    await tester.pumpAndSettle();
    expect(find.text('No notes in this period'), findsWidgets);
  });

  test('Revisit ranks by time on screen, not opens', () {
    final opens = [
      {'tab.open:rhythm/Overview': 10, 'tab.open:study/Tracks': 1},
    ];
    final secs = [
      {'tab.time:rhythm/Overview': 60, 'tab.time:study/Tracks': 1800},
    ];
    final r = rankQuickNav(opens, seconds: secs);
    expect(r.first.tab, 'Tracks');
    expect(rankQuickNav(opens).first.tab, 'Overview');
  });
}

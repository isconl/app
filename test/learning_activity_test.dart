import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/features/spark/data/learning_activity.dart';

void main() {
  group('LearningActivity (BI26112913)', () {
    late DateTime now;
    late MemoryActivityStore store;
    late LearningActivity a;

    setUp(() {
      now = DateTime(2026, 11, 29, 9);
      store = MemoryActivityStore();
      a = LearningActivity(store, clock: () => now, lifecycle: false);
    });

    void advance(Duration d, {bool read = true}) {
      // Ticks every 5 seconds, as the timer does, with a scroll each step when reading.
      final end = now.add(d);
      while (now.isBefore(end)) {
        now = now.add(const Duration(seconds: 5));
        if (read) {
          a.interact(fraction: 0.1, scrolled: true);
        } else {
          a.tick();
        }
      }
    }

    test('reading time counts, time left idle past two minutes does not', () async {
      a.start(course: 'wabba', file: '01.md', title: 'One', words: 1000);
      advance(const Duration(minutes: 5));
      advance(const Duration(minutes: 10), read: false);
      await a.end();
      final s = (await a.sessionsSince(DateTime(2026))).single;
      // 5 minutes read plus the two-minute grace after the last scroll.
      expect(s.active.inMinutes, inInclusiveRange(6, 7));
      expect(s.maxFraction, closeTo(0.1, 1e-9));
      expect(s.wordsRead, 100);
    });

    test('a running session is on disk while reading, and the dashboard sees it live', () async {
      a.start(course: 'c', file: 'f.md', title: 'F');
      advance(const Duration(seconds: 45));
      await a.settled;
      expect(store.rows, hasLength(1), reason: 'written after ten seconds');
      advance(const Duration(minutes: 2));
      await a.settled;
      final live = (await a.sessionsSince(DateTime(2026))).single;
      expect(live.active.inSeconds, greaterThanOrEqualTo(160));
      expect(a.version, greaterThan(1), reason: 'checkpoints every 30 seconds');
    });

    test('a glance under ten seconds is not kept; finishing marks the session done', () async {
      a.start(course: 'c', file: 'a.md', title: 'A');
      advance(const Duration(seconds: 5));
      await a.end();
      expect(store.rows, isEmpty);
      a.start(course: 'c', file: 'b.md', title: 'B');
      advance(const Duration(minutes: 1));
      a.markFinished();
      await a.end();
      final s = (await a.sessionsSince(DateTime(2026))).single;
      expect(s.finished, isTrue);
      expect(s.maxFraction, 1);
    });

    test('listening counts without scrolling', () async {
      a.start(course: 'c', file: 'l.md', title: 'L', kind: 'read');
      a.setListening(true);
      advance(const Duration(minutes: 6), read: false);
      await a.end();
      expect((await a.sessionsSince(DateTime(2026))).single.active.inMinutes, greaterThanOrEqualTo(5));
    });
  });

  group('LearningStats', () {
    ActivitySession sess(DateTime start, int minutes, {String course = 'c', double depth = 1, bool finished = false}) =>
        ActivitySession(
          course: course,
          file: '${start.millisecondsSinceEpoch}.md',
          title: 't',
          kind: 'read',
          started: start,
          ended: start.add(Duration(minutes: minutes)),
          activeMs: minutes * 60000,
          maxFraction: depth,
          finished: finished,
          words: 1000,
        );

    test('days, streaks, hours, tracks, depth and the server history', () {
      final now = DateTime(2026, 11, 29, 20);
      final s = LearningStats.compute(
        now: now,
        sessions: [
          sess(DateTime(2026, 11, 29, 8), 30, course: 'a', finished: true),
          sess(DateTime(2026, 11, 28, 8), 20, course: 'b', depth: 0.3),
          sess(DateTime(2026, 11, 27, 21), 10, course: 'a', depth: 0.6),
        ],
        serverDays: {'2026-11-26': 3, '2026-11-20': 1},
        modules: const [
          ModuleFact(course: 'a', file: 'x', track: 'T1', status: 'done'),
          ModuleFact(course: 'a', file: 'y', track: 'T1', status: 'learning'),
          ModuleFact(course: 'b', file: 'z', track: 'T2', status: 'new'),
        ],
        courseTrack: const {'a': 'T1', 'b': 'T2'},
      );
      expect(s.today, 30);
      expect(s.week, 60);
      expect(s.currentStreak, 4, reason: '26 from the server, then 27, 28, 29 on the phone');
      expect(s.longestStreak, 4);
      expect(s.hourByWeekday[DateTime.sunday - 1][8], 30);
      expect(s.peakHour, 8);
      expect(s.minutesByTrack['T1'], 40);
      expect(s.depthBuckets, [0, 1, 1, 1]);
      expect(s.statusCounts['done'], 1);
      expect(s.trackProgress['T1'], (1, 2));
      expect(s.finishedByWeek.last, 1);
      expect(s.wordsRead, 1000 + 300 + 600);
      expect(LearningStats.change(60, 30), 1.0);
    });
  });
}

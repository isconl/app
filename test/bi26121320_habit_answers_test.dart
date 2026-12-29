import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:isconl/services/habit_answers.dart';
import 'package:isconl/services/habit_plan.dart';

void main() {
  test('Done and Missed answers are read from the notification action', () {
    expect(habitAnswerOf('habit:read:2026-12-13', habitDoneActionConst)!.answer, 'done');
    final m = habitAnswerOf('habit:read:2026-12-13', habitMissedActionConst)!;
    expect((m.habitId, m.date, m.answer), ('read', '2026-12-13', 'missed'));
    expect(habitAnswerOf('habit:read:2026-12-13', null)!.answer, isNull);
    expect(habitAnswerOf('weather', habitDoneActionConst), isNull);
  });

  test('answers queued in the background are drained once, oldest first', () async {
    final dir = await Directory.systemTemp.createTemp('habit-q');
    await queueHabitAnswer(const HabitAnswer('read', '2026-12-13', 'done'), dir: dir);
    await queueHabitAnswer(const HabitAnswer('walk', '2026-12-13', 'missed'), dir: dir);
    final got = await drainHabitAnswers(dir: dir);
    expect(got.map((a) => '${a.habitId}:${a.answer}').toList(), ['read:done', 'walk:missed']);
    expect(await drainHabitAnswers(dir: dir), isEmpty);
    await dir.delete(recursive: true);
  });

  test('a Missed day stops the nudges and counts apart from open days', () {
    final day = DateTime(2026, 12, 13);
    final logs = {
      '2026-12-13': {'read': false},
      '2026-12-12': {'read': true},
    };
    expect(answeredOn(logs, 'read', day), isTrue);
    expect(missedOn(logs, 'read', day), isTrue);
    expect(missedOn(logs, 'read', DateTime(2026, 12, 12)), isFalse);
    expect(missedOn(logs, 'read', DateTime(2026, 12, 11)), isFalse);
    final h = {'id': 'read', 'title': 'Read'};
    final st = habitStats(h, DateTime(2026, 12, 14), (d) => loggedOn(logs, 'read', d), missed: (d) => missedOn(logs, 'read', d));
    expect(st.missed30, 1);
  });
}

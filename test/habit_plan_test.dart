import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/habit_plan.dart';

// BI26121102: the habit model, evidence judging, the reminder plan and the analytics.
void main() {
  final wake = {'id': 'h-wake5', 'title': 'Up at 5:00', 'source': 'wake', 'target': 300, 'remind': ['21:30', '05:10']};
  final read = {'id': 'h-read', 'title': 'Read 30 minutes', 'source': 'study', 'target': 30, 'remind': ['20:30']};
  final plan = {'id': 'h-plan-week', 'title': 'Plan the week', 'source': 'manual', 'days': [1], 'remind': ['08:00']};

  test('parseHm and hm round-trip, bad times refused', () {
    expect(parseHm('05:10'), 310);
    expect(parseHm('24:00'), isNull);
    expect(parseHm('5am'), isNull);
    expect(hm(310), '05:10');
    expect(hm(-10), '23:50');
  });

  test('due days and archive', () {
    final monday = DateTime(2026, 12, 14);
    expect(dueOn(plan, monday), isTrue);
    expect(dueOn(plan, monday.add(const Duration(days: 1))), isFalse);
    expect(dueOn({...read, 'archived': true}, monday), isFalse);
  });

  test('evidence judges a habit', () {
    expect(judged(wake, const DayEvidence(wakeMin: 290)), isTrue);
    expect(judged(wake, const DayEvidence(wakeMin: 330)), isFalse);
    expect(judged(read, const DayEvidence(studySecs: 31 * 60)), isTrue);
    expect(judged(read, const DayEvidence(studySecs: 60)), isNull, reason: 'reading is judged done, never failed mid-day');
  });

  test('reminder plan: soonest first, skips done and past, the night nudge books tomorrow', () {
    final now = DateTime(2026, 12, 14, 20, 0);
    final nudges = planHabitNudges([wake, read, plan], {}, now);
    expect(nudges, isNotEmpty);
    for (var i = 1; i < nudges.length; i++) {
      expect(nudges[i].at.isBefore(nudges[i - 1].at), isFalse);
    }
    expect(nudges.every((n) => n.at.isAfter(now)), isTrue);
    expect(nudges.any((n) => n.habitId == 'h-plan-week' && n.date == '2026-12-14'), isFalse, reason: '08:00 has passed');
    final night = nudges.firstWhere((n) => n.habitId == 'h-wake5' && n.at.hour == 21);
    expect(night.date, '2026-12-15');
    expect(night.ask, isFalse);
    final logged = planHabitNudges([read], {'2026-12-14': {'h-read': true}}, now);
    expect(logged.where((n) => n.date == '2026-12-14'), isEmpty);
    final met = planHabitNudges([read], {}, now, evidence: {'2026-12-14': const DayEvidence(studySecs: 3600)});
    expect(met.where((n) => n.date == '2026-12-14'), isEmpty);
  });

  test('stats: streak, rates and consistency', () {
    final today = DateTime(2026, 12, 14);
    final s = habitStats(read, today, (d) => today.difference(d).inDays < 5);
    expect(s.streak, 5);
    expect(s.rate7, closeTo(5 / 7, 0.01));
    expect(consistencyScore([s]), inInclusiveRange(0, 100));
    expect(consistencyScore([]), 0);
  });

  test('suggestions are offered once', () {
    expect(suggestedHabits().map((h) => h['id']), contains('h-wake5'));
    expect(missingSuggestions([wake]).any((h) => h['id'] == 'h-wake5'), isFalse);
  });
}

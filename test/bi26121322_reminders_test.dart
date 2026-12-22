import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:isconl/services/habit_answers.dart';
import 'package:isconl/services/reminders.dart';
import 'package:isconl/ui/widgets/reminders_card.dart';

void main() {
  test('the two seeds: Friday newsletter at 09:00 and the weekly review with six questions', () {
    final s = seedReminders();
    expect(s.map((r) => r.title), contains("Write Tuesday's Before You Decide issue"));
    final review = s.firstWhere((r) => r.id == 'seed-leverage-review');
    expect(review.weekdays, [DateTime.friday]);
    expect(review.checklist.length, 6);
  });

  test('a reminder nags every 90 minutes until 20:00, and stops once checked off or switched off', () {
    final r = ReminderItem(id: 'a', title: 'Write', hour: 9, minute: 0, weekdays: const [DateTime.friday]);
    final fri = DateTime(2026, 12, 18, 7);
    final fires = planReminderFires([r], fri, horizon: const Duration(hours: 16));
    expect(fires.first.at, DateTime(2026, 12, 18, 9));
    expect(fires[1].at, DateTime(2026, 12, 18, 10, 30));
    expect(fires.last.at.isAfter(DateTime(2026, 12, 18, 20)), isFalse);
    r.done.add('2026-12-18');
    expect(planReminderFires([r], fri, horizon: const Duration(hours: 16)), isEmpty);
    r.done.clear();
    r.active = false;
    expect(planReminderFires([r], fri, horizon: const Duration(hours: 16)), isEmpty);
  });

  test('a checklist occurrence is done once every item is ticked; json keeps it all', () {
    final r = ReminderItem(id: 'b', title: 'Review', hour: 16, minute: 0, checklist: const ['1', '2']);
    final d = DateTime(2026, 12, 18);
    r.tick(d, 0, true);
    expect(r.doneOn(d), isFalse);
    r.tick(d, 1, true);
    expect(r.doneOn(d), isTrue);
    final back = ReminderItem.fromJson(r.toJson());
    expect(back.doneOn(d), isTrue);
    expect(back.tickedOn(d, 1), isTrue);
    expect(back.active, isTrue);
  });

  test('a reminder notification Done is read as a queued answer', () {
    final a = habitAnswerOf('reminder:seed-byd-issue:2026-12-18', reminderDoneActionConst)!;
    expect(a.habitId, '${reminderQueuePrefix}seed-byd-issue');
    expect(a.answer, 'done');
  });

  testWidgets('the card shows today\'s reminders as chips; a tap checks one off', (t) async {
    final r = ReminderItem(id: 'c', title: 'Call the bank', hour: 9, minute: 0);
    ReminderStore.instance.useForTest([r]);
    final now = DateTime(2026, 12, 13, 10);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: RemindersCard(now: now))));
    expect(find.text('Call the bank'), findsOneWidget);
    await t.tap(find.byKey(const Key('reminder-c')));
    await t.pump();
    expect(r.doneOn(now), isTrue);
  });
}

// BI26121402: a phone with no local sessions shows the same streak as the other phone, from the server's library.
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/features/spark/data/learning_activity.dart';

void main() {
  final now = DateTime(2026, 12, 14, 20);

  test('days a module moved in the library count toward the streak, with no local sessions', () {
    final s = LearningStats.compute(sessions: const [], now: now, modules: [
      for (var d = 0; d < 4; d++)
        ModuleFact(course: 'c', file: 'm$d.md', track: 't', status: 'done', touched: now.subtract(Duration(days: d))),
      ModuleFact(course: 'c', file: 'new.md', track: 't', status: 'new', touched: now.subtract(const Duration(days: 6))),
    ]);
    expect(s.currentStreak, 4);
    expect(s.activeDays365, 4, reason: 'an untouched module does not count');
  });

  test('yesterday still holds the streak before today is read', () {
    final s = LearningStats.compute(sessions: const [], now: now, modules: [
      ModuleFact(course: 'c', file: 'a.md', track: 't', status: 'learning', touched: now.subtract(const Duration(days: 1))),
      ModuleFact(course: 'c', file: 'b.md', track: 't', status: 'learning', touched: now.subtract(const Duration(days: 2))),
    ]);
    expect(s.currentStreak, 2);
  });
}

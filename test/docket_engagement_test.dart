// BI26120613: an engagement's workspace sorts its people into follow up now, this week and everyone else, and lists
// only the open tasks that name it, soonest first.
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/views/docket_engagement.dart';

void main() {
  final now = DateTime(2026, 12, 11, 9);
  final circle = {
    'people': [
      {'ID': 'a', 'NAME': 'Ann', 'GROUP': 'wabba', 'dueIn': -3},
      {'ID': 'b', 'NAME': 'Ben', 'GROUP': 'wabba prospects', 'dueIn': 0},
      {'ID': 'c', 'NAME': 'Cy', 'ORG': 'WABBA Global', 'dueIn': 4},
      {'ID': 'd', 'NAME': 'Di', 'CIRCLE': 'wabba', 'dueIn': 30},
      {'ID': 'e', 'NAME': 'Ed', 'GROUP': 'viva', 'dueIn': -1},
      {'ID': 'f', 'NAME': 'Fay', 'GROUP': 'family'},
    ],
  };
  final state = {
    'tasks': [
      {'ID': 't1', 'TITLE': 'Send wabba offer sheet', 'DUE_DATE': '2026-12-13', 'STATUS': 'todo'},
      {'ID': 't2', 'TITLE': 'wabba fees call', 'DUE_DATE': '2026-12-09', 'STATUS': 'todo'},
      {'ID': 't3', 'TITLE': 'Old wabba thing', 'STATUS': 'done'},
      {'ID': 't4', 'TITLE': 'Viva page brief', 'STATUS': 'todo'},
      {'ID': 't5', 'TITLE': 'Undated', 'TAG': 'wabba', 'STATUS': 'todo'},
    ],
  };

  test('wabba people are split by due and sorted, others ignored', () {
    final d = EngagementDigest.from('wabba', circle: circle, state: state, now: now);
    expect(d.overdue.map((p) => p.name), ['Ann', 'Ben']);
    expect(d.thisWeek.map((p) => p.name), ['Cy']);
    expect(d.others.map((p) => p.name), ['Di']);
    expect(d.people, 4);
  });

  test('only open wabba tasks, overdue first, undated last', () {
    final d = EngagementDigest.from('wabba', circle: circle, state: state, now: now);
    expect(d.tasks.map((t) => t['ID']), ['t2', 't1', 't5']);
    expect(dueWords(-2), '2 d overdue');
    expect(dueWords(0), 'due today');
    expect(dueWords(null), 'no date');
  });

  test('viva has its own people and tasks; the docket always lists wabba and viva', () {
    final d = EngagementDigest.from('viva', circle: circle, state: state, now: now);
    expect(d.overdue.map((p) => p.name), ['Ed']);
    expect(d.tasks.map((t) => t['ID']), ['t4']);
    final list = docketEngagements({
      'engagements': [
        {'id': 'viva-valentia', 'name': 'Viva Valentia', 'role': 'Web lead'},
        {'id': 'acme', 'name': 'Acme'},
      ],
    });
    expect(list.map((e) => e.key), ['wabba', 'viva', 'acme']);
    expect(list[1].role, 'Web lead');
    expect(docketEngagements(null).map((e) => e.key), ['wabba', 'viva']);
  });
}

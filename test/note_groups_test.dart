import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/data/note_entries.dart';
import 'package:isconl/util/equicycle.dart';
import 'package:isconl/util/note_groups.dart';

// BI26121103: long note dates, and the notes list folded so it scales.
void main() {
  test('long dates read "Friday, December 11 2026"', () {
    expect(noteLongDate(DateTime(2026, 12, 11, 19, 40)), 'Friday, December 11 2026');
    expect(noteLongStamp(DateTime(2026, 12, 11, 9, 5)), 'Friday, December 11 2026 · 09:05');
  });

  final years = [
    EqYear(year: 2025, start: DateTime(2025, 6, 8), length: 364),
    EqYear(year: 2026, start: DateTime(2026, 6, 7), length: 364),
  ];
  final now = DateTime(2026, 12, 12, 8);

  test('last seven days by day, then weeks of this cycle, earlier cycles, earlier years', () {
    final dates = <DateTime?>[
      DateTime(2026, 12, 12, 7), // today
      DateTime(2026, 12, 6, 22), // six days back: still a day
      DateTime(2026, 12, 1), // this cycle (7 starts 22 Nov), week of Monday 30 Nov
      DateTime(2026, 11, 30),
      DateTime(2026, 11, 23), // same cycle, an earlier week
      DateTime(2026, 11, 1), // cycle 6
      DateTime(2026, 1, 10), // Equicycle year 2025
      null,
    ];
    final g = groupNotes<DateTime?>(dates, (d) => d, now: now, years: years);
    expect(g.map((x) => x.label).toList(), [
      'Saturday, December 12 2026',
      'Sunday, December 6 2026',
      'Week of Monday, November 30 2026',
      'Week of Monday, November 23 2026',
      'Cycle 6',
      'Equicycle year 2025',
      'Earlier',
    ]);
    expect(g.map((x) => x.fold).toList(), [
      NoteFold.day,
      NoteFold.day,
      NoteFold.week,
      NoteFold.week,
      NoteFold.cycle,
      NoteFold.year,
      NoteFold.year,
    ]);
    expect(g[2].items.length, 2);
    expect(g[2].range, 'Monday, November 30 2026 to Tuesday, December 1 2026');
    expect(g.where((x) => x.startsOpen).length, 2);
  });

  test('without an Equicycle table it folds by week this month, then month, then year', () {
    final g = groupNotes<DateTime>(
      [DateTime(2026, 12, 2), DateTime(2026, 9, 14), DateTime(2025, 3, 1)],
      (d) => d,
      now: now,
    );
    expect(g.map((x) => x.label).toList(), ['Week of Monday, November 30 2026', 'September 2026', '2025']);
  });

  test('two thousand notes group in one pass into a handful of folders', () {
    final many = [for (var i = 0; i < 2000; i++) now.subtract(Duration(hours: i * 6))];
    final g = groupNotes<DateTime>(many, (d) => d, now: now, years: years);
    expect(g.fold<int>(0, (a, x) => a + x.items.length), 2000);
    expect(g.length, lessThan(40));
  });
}

// BI26121219 (Sconl, 12 Dec 2026): the mental state lines, the range picker, and the empty state.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/widgets/rhythm_charts.dart';

void main() {
  final today = DateTime(2026, 12, 12);
  final rows = [
    {'date': '2026-12-10', 'mood': 6, 'energy': 5, 'stress': 7, 'focus': 6, 'rest': 4},
    {'date': '2026-12-11', 'mood': 7, 'energy': 6, 'stress': 5, 'focus': 7, 'rest': 5},
    {'date': '2026-12-12', 'mood': 5.5, 'energy': '4', 'stress': 8},
    {'date': '2025-01-01', 'mood': 9},
  ];

  test('series keep days in range, parse strings, and leave gaps', () {
    final s = moodSeries(rows, today, 7);
    expect(s['mood']!.length, 3);
    expect(s['energy']!.last.y, 4);
    expect(s['focus']!.length, 2); // 12 Dec has no focus reading: a gap, not a zero
    expect(s['mood']!.last.x, 6);
    expect(moodSeries(rows, today, 365)['mood']!.length, 3); // Jan 2025 is outside a year back from 12 Dec 2026
  });

  testWidgets('chart draws with readings and switches range', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: MentalStateChart(rows: rows, today: today))));
    expect(find.byKey(const Key('mood-chart')), findsOneWidget);
    await t.tap(find.byKey(const Key('mood-range-7d')));
    await t.pump();
    expect(find.byKey(const Key('mood-chart')), findsOneWidget);
    await t.tap(find.byKey(const Key('mood-legend-stress')));
    await t.pump();
  });

  testWidgets('no readings: says so plainly', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: MentalStateChart(rows: [], unavailable: true))));
    expect(find.byKey(const Key('mood-empty')), findsOneWidget);
    expect(find.textContaining('notes analysis'), findsOneWidget);
  });

  testWidgets('trend line and weekday bars render', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [
      TrendLine(values: const [10, 50, 80, 60]),
      WeekdayBars(shares: const [10, 20, 90, 40, 50, 0, 30]),
    ]))));
    expect(find.text('90'), findsOneWidget);
  });
}

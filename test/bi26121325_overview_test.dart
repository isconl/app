import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:isconl/ui/widgets/dashboard/space_dashboard.dart';
import 'package:isconl/ui/widgets/rhythm_charts.dart';

Widget _dash({String? glance = 'At a glance', String? section}) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SpaceDashboard(
            glance: glance,
            hero: DashHero(main: const DashStat(label: 'Today', value: 1), second: const DashStat(label: 'two', value: 2)),
            side: const [DashStat(label: 'A', value: 1), DashStat(label: 'B', value: 2)],
            tri: const [DashStat(label: 'x', value: 3), DashStat(label: 'y', value: 4), DashStat(label: 'z', value: 5)],
            blocks: [DashBlock(title: 'Block', section: section, child: const SizedBox(height: 20))],
          ),
        ),
      ),
    );

void main() {
  testWidgets('every overview heads its grid "At a glance" and its blocks "In depth"', (t) async {
    await t.pumpWidget(_dash());
    await t.pumpAndSettle();
    expect(find.text('At a glance'), findsOneWidget);
    expect(find.text('In depth'), findsOneWidget);
  });

  testWidgets('a block that names its section heads it instead; glance null draws no head', (t) async {
    await t.pumpWidget(_dash(glance: null, section: 'Mind'));
    await t.pumpAndSettle();
    expect(find.text('At a glance'), findsNothing);
    expect(find.text('In depth'), findsNothing);
    expect(find.text('Mind'), findsOneWidget);
  });

  test('mood ranges are 7d, 28d, 84d, 1y and 10y', () {
    expect(moodRanges.map((r) => r.$1).toList(), ['7d', '28d', '84d', '1y', '10y']);
    expect(moodRanges[1].$2, 28);
    expect(moodRanges[2].$2, 84);
    expect(moodRanges[4].$2, 3650);
  });
}

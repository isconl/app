import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/widgets/dashboard/space_dashboard.dart';

Widget _dash(DashLayout layout) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SpaceDashboard(
            layout: layout,
            hero: const DashHero(
              main: DashStat(label: 'drafts', value: 3, sub: '2 boards'),
              second: DashStat(label: 'staged', value: 4, sub: 'on 1 board'),
            ),
            side: const [DashStat(label: 'Sent', value: 9), DashStat(label: 'Boards', value: 2)],
            tri: const [DashStat(label: 'a', value: 1), DashStat(label: 'b', value: 2), DashStat(label: 'c', value: 3)],
            blocks: const [
              DashBlock(title: 'Latest', child: Text('latest body')),
              DashBlock(section: 'Needs you', title: 'Waiting on you', lead: true, child: Text('lead body')),
            ],
          ),
        ),
      ),
    );

void main() {
  for (final l in DashLayout.values) {
    testWidgets('the $l layout draws without overflow and opens on what waits on him', (t) async {
      t.view.physicalSize = const Size(400, 2000);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      await t.pumpWidget(_dash(l));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      final lead = t.getTopLeft(find.text('lead body')).dy;
      final hero = t.getTopLeft(find.byKey(const ValueKey('dash-hero'))).dy;
      expect(lead < hero, true);
      expect(t.getTopLeft(find.text('latest body')).dy > hero, true);
      final heroX = t.getTopLeft(find.byKey(const ValueKey('dash-hero'))).dx;
      final sentX = t.getTopLeft(find.text('Sent').first).dx;
      switch (l) {
        case DashLayout.square:
          expect(heroX < sentX, true);
        case DashLayout.mirror:
          expect(heroX > sentX, true);
        case DashLayout.banner:
          expect(find.byKey(const Key('dash-banner')), findsOneWidget);
      }
    });
  }
}

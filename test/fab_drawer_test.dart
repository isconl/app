// BI26121212: a view's own small buttons fold into the logo button's fan (one drawer), and the rail steps aside
// while the fan is open.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/widgets/common.dart';
import 'package:isconl/ui/widgets/global_fab.dart';
import 'package:isconl/ui/widgets/space_header.dart';

void main() {
  tearDown(() {
    GlobalFab.instance.shellUp = false;
    GlobalFab.instance.fanOpen.value = false;
  });

  testWidgets('with the logo button up, a ViewFab joins the fan instead of floating, and leaves it when gone', (t) async {
    GlobalFab.instance.shellUp = true;
    var tapped = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Stack(children: [
          ViewFab(icon: Icons.add_rounded, tooltip: 'Add an event', onPressed: () => tapped++),
          ViewFab(icon: Icons.today_rounded, tooltip: 'Today', slot: 1, onPressed: () {}),
        ]),
      ),
    ));
    await t.pump();
    expect(find.byType(FloatingActionButton), findsNothing, reason: 'no button floats over the others');
    final tips = GlobalFab.instance.extras.map((e) => e.tip).toList();
    expect(tips, ['Add an event', 'Today'], reason: 'in slot order, in the one fan');
    GlobalFab.instance.extras.first.onTap();
    expect(tapped, 1);

    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
    await t.pump();
    expect(GlobalFab.instance.extras, isEmpty, reason: 'a view that leaves takes its buttons with it');
  });

  testWidgets('without the logo button (desktop, tests) a ViewFab still floats', (t) async {
    GlobalFab.instance.shellUp = false;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: Stack(children: [ViewFab(icon: Icons.add_rounded, tooltip: 'Add', onPressed: () {})])),
    ));
    expect(find.byType(FloatingActionButton), findsOneWidget);
  });

  testWidgets('the rail fades and steps aside while the fan is open', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SpaceRail(
            space: 'demo',
            tabs: const [SpaceTab('Map', SizedBox()), SpaceTab('Campus', SizedBox())],
            index: 0,
            onSelect: (_) {},
          ),
        ),
      ),
    ));
    double opacity() => t.widget<AnimatedOpacity>(find.ancestor(of: find.byKey(const ValueKey('demo-rail')), matching: find.byType(AnimatedOpacity))).opacity;
    expect(opacity(), 1);
    GlobalFab.instance.fanOpen.value = true;
    await t.pumpAndSettle();
    expect(opacity(), 0);
  });
}

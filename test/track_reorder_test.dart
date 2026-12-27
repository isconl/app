// BI26121502: long press and drag to reorder the tracks; the order is kept.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/features/spark/screens/learning.dart';
import 'package:isconl/ui/widgets/track_grid.dart';

LearningGroup _g(int i) => LearningGroup.fromApi({
      'id': 't$i', 'label': 'Track $i', 'description': '', 'color': '#10B981', 'sortOrder': i,
      'courseCount': 1, 'moduleCount': 1, 'progressPct': 0,
    });

void main() {
  test('a saved order leads, new tracks follow in server order, gone ones drop out', () {
    expect(applyTrackOrder(['a', 'b', 'c', 'd'], (x) => x, ['c', 'x', 'a']), ['c', 'a', 'b', 'd']);
    expect(applyTrackOrder(['a', 'b'], (x) => x, const []), ['a', 'b']);
  });

  testWidgets('dragging the first track onto the third puts it third and saves the order', (t) async {
    final order = TrackOrder.forTesting();
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(width: 360, child: TrackGrid(groups: [for (var i = 0; i < 4; i++) _g(i)], coursesFor: (_) => const [], order: order)),
        ),
      ),
    ));
    final from = t.getCenter(find.text('Track 0'));
    final to = t.getCenter(find.text('Track 2'));
    final g = await t.startGesture(from);
    await t.pump(const Duration(milliseconds: 700)); // the long press lifts it
    await g.moveTo(Offset(to.dx, to.dy - 10));
    await t.pump();
    await g.moveTo(to);
    await t.pump();
    await g.up();
    await t.pumpAndSettle();
    expect(order.ids, ['t1', 't2', 't0', 't3']);
    expect(t.takeException(), isNull);
  });
}

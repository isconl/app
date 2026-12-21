import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/views/tide/tide_home.dart';

void main() {
  test('do next restates tide\'s own counts, most urgent first', () {
    final s = doNext({'overdue': 5, 'followups': 0, 'cap': 30, 'mine_week': 15}, 3);
    expect(s.map((e) => e.$1).toList(), ['Clear 5 overdue next steps', 'Reach 15 new people this week']);
    expect(doNext({'cap': 10, 'mine_week': 10}, 2).single.$1, 'Prepare the next 2 steps');
    expect(doNext({}, 0), isEmpty);
  });

  test('the smooth curve passes through every point', () {
    final p = smoothPath(const [Offset(0, 10), Offset(10, 0), Offset(20, 5)]);
    expect(p.getBounds().left, 0);
    expect(p.getBounds().right, 20);
  });
}

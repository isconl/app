// BI26113001: the reader's header carries the module number beside the course name, as the module list prints it.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/features/spark/screens/learning.dart';
import 'package:isconl/ui/widgets/reader.dart';

void main() {
  const f2 = 'x_sconl_leverage_plan_module_02_the_interviewer_seat_v4_9_0.md';

  test('the module_NN in the file name wins, then the list position', () {
    expect(moduleDisplayNumber(f2, const {}, [const {'file': 'a.md', 'position': 0}, const {'file': f2, 'position': 2}]), '02');
    expect(moduleDisplayNumber(f2, const {'order': 99000}, const []), '02', reason: 'never the sort key when the file names it');
    expect(moduleDisplayNumber('intro.md', const {}, [const {'file': 'intro.md', 'position': 0}]), '00');
    expect(moduleDisplayNumber('intro.md', const {}, const []), isNull);
    // BI26120912: a list position that disagrees with the file's own number never wins.
    expect(moduleDisplayNumber(f2, const {}, [const {'file': f2, 'position': 5}]), '02');
  });

  testWidgets('the number follows the course name, in a lighter grey', (t) async {
    await t.pumpWidget(const MaterialApp(home: Material(child: ReadingHeader(title: 'The Interviewer Seat', kicker: 'sconl-leverage-plan', kickerNumber: '02'))));
    final rich = t.widget<Text>(find.byKey(const Key('reading-kicker')));
    final spans = (rich.textSpan! as TextSpan).children!.cast<TextSpan>();
    expect(spans.first.text, 'SCONL-LEVERAGE-PLAN');
    expect(spans.last.text, '  02');
    expect(spans.last.style!.color, isNot(spans.first.style!.color));
    expect(spans.last.style!.fontWeight, FontWeight.w400);
  });
}

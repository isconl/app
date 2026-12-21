// BI26121329: the compass shows the shape of the day from the blocks, and checks an edit the way the server does.
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/widgets/compass_shape.dart';

void main() {
  test('blocks come in clock order, falling back to the default day', () {
    final b = shapeBlocks({'blocks': [
      {'id': 'b2', 'name': 'Creator', 'axis': 'creator', 'start': 840, 'end': 960},
      {'id': 'b1', 'name': 'Study', 'axis': 'learning', 'start': 360, 'end': 420},
    ]});
    expect(b.map((x) => x.id), ['b1', 'b2']);
    expect(b.first.span, '06:00 to 07:00');
    expect(shapeBlocks(null), isNotEmpty);
  });

  test('the block at a minute follows midnight for Rest', () {
    final b = shapeBlocks({'blocks': [
      {'id': 'r', 'name': 'Rest', 'axis': 'rest', 'start': 1260, 'end': 300},
      {'id': 'w', 'name': 'Work', 'axis': 'innovator', 'start': 480, 'end': 600},
    ]});
    expect(blockAt(b, 30)?.id, 'r');
    expect(blockAt(b, 1300)?.id, 'r');
    expect(blockAt(b, 500)?.id, 'w');
    expect(blockAt(b, 700), isNull);
  });

  test('an edit is checked like the server checks it', () {
    final work = ShapeBlock.from({'id': 'w', 'name': 'Work', 'axis': 'innovator', 'start': 480, 'end': 600})!;
    final rest = ShapeBlock.from({'id': 'r', 'name': 'Rest', 'axis': 'rest', 'start': 1260, 'end': 300})!;
    expect(blockEditProblem(work, '08:00', '10:00'), isNull);
    expect(blockEditProblem(work, '8am', '10:00'), contains('HH:MM'));
    expect(blockEditProblem(work, '10:00', '09:00'), contains('end after'));
    expect(blockEditProblem(rest, '21:00', '05:00'), isNull);
  });
}

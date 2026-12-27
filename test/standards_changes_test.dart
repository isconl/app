import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/features/spark/data/course_standard.dart';
import 'package:isconl/features/spark/screens/course_standards_view.dart' show coursesUsingArchetype;

void main() {
  test('lineDiff marks kept, removed and added lines in order', () {
    final d = lineDiff('a\nb\nc', 'a\nB\nc\nd');
    expect(d, [(0, 'a'), (-1, 'b'), (1, 'B'), (0, 'c'), (1, 'd')]);
  });

  test('courses using an archetype, most modules first', () {
    final learning = {
      'courses': [
        {'ID': 'x', 'TITLE': 'Real Talk', 'lessons': [{'archetype': 'Real-Talk'}, {'archetype': 'real talk'}]},
        {'ID': 'y', 'TITLE': 'Dubai', 'lessons': [{'archetype': 'Real-Talk'}, {'archetype': 'Document'}]},
        {'ID': 'z', 'TITLE': 'None', 'lessons': [{'archetype': 'Chronicle'}]},
      ],
    };
    expect(coursesUsingArchetype(learning, 'Real-Talk'), [('Real Talk', 2), ('Dubai', 1)]);
  });
}

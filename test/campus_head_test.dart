import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/features/spark/screens/campus_view.dart';
import 'package:isconl/features/spark/screens/learning.dart' show LearningGroup;

// BI26122364 (Sconl, 23 Dec 2026): Campus opens on where he left off, track progress and search.
void main() {
  final courses = [
    {'ID': 'c1', 'TITLE': 'Leverage', 'GROUP_ID': 'g1', 'lessons': [
      {'file': 'm1.md', 'title': 'One', 'status': 'done'},
      {'file': 'm2.md', 'title': 'Two', 'status': 'learning', 'updated': '2026-12-23'},
      {'file': 'm3.md', 'title': 'Three', 'status': 'new'},
    ]},
    {'ID': 'c2', 'TITLE': 'Sourcing', 'GROUP_ID': 'g1', 'lessons': [
      {'file': 'a.md', 'title': 'Broker pitch', 'status': 'new'},
    ]},
  ];

  test('continue is the module in progress', () {
    final p = continuePoint(courses)!;
    expect(p.lesson['file'], 'm2.md');
    expect(courseProgress(p.course), (1, 3));
  });

  testWidgets('the head shows continue, tracks and finds a module by search', (t) async {
    String? opened;
    final g = LearningGroup.fromApi({'id': 'g1', 'label': 'Work', 'color': '#3fb950', 'progressPct': 25});
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: CampusHead(
            courses: courses,
            tracks: [g],
            coursesForTrack: {'g1': courses},
            onOpen: (c, l) => opened = '$c/$l',
          ),
        ),
      ),
    ));
    expect(find.byKey(const Key('campus-continue')), findsOneWidget);
    expect(find.byKey(const Key('campus-track-g1')), findsOneWidget);
    await t.enterText(find.byKey(const Key('campus-search')), 'broker');
    await t.pump();
    await t.tap(find.byKey(const Key('campus-hit-c2-a.md')));
    expect(opened, 'c2/a.md');
  });
}

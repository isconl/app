import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/views/ispark_dashboard.dart';
import 'package:isconl/ui/widgets/space_header.dart';

/// BI26121104 (Sconl, 11 Dec 2026): in rail mode every space names the view it is in, and the iSpark dashboard says
/// where its numbers came from.
void main() {
  tearDown(() => SpaceNavMode.mode.value = SpaceNav.tabs);

  Future<void> pump(WidgetTester t) async {
    t.view.physicalSize = const Size(400, 800);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SpaceView(
          space: 'demo',
          tabs: const [SpaceTab('Map', Text('map body')), SpaceTab('Campus', Text('campus body'))],
        ),
      ),
    ));
    await t.pumpAndSettle();
  }

  testWidgets('rail mode shows the space and the open destination, and follows the rail', (t) async {
    SpaceNavMode.mode.value = SpaceNav.rail;
    await pump(t);
    final label = find.byKey(const Key('space-view-label'));
    expect(label, findsOneWidget);
    expect(find.descendant(of: label, matching: find.text('Demo')), findsOneWidget);
    expect(find.descendant(of: label, matching: find.text('Map')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('demo-rail-campus')));
    await t.pumpAndSettle();
    expect(find.descendant(of: label, matching: find.text('Campus')), findsOneWidget);
  });

  testWidgets('tabs mode keeps its tabs and shows no extra label', (t) async {
    SpaceNavMode.mode.value = SpaceNav.tabs;
    await pump(t);
    expect(find.byKey(const Key('space-view-label')), findsNothing);
  });

  testWidgets('sources line names the server failure and offers a retry', (t) async {
    var retried = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LearningSourcesLine(sessions: 3, serverDays: 0, serverError: 'no connection to the server', onRetry: () => retried++),
      ),
    ));
    expect(find.textContaining('3 sessions from your phones'), findsOneWidget);
    expect(find.textContaining('server: no connection to the server'), findsOneWidget);
    await t.tap(find.byKey(const Key('ispark-sources-retry')));
    expect(retried, 1);
  });

  testWidgets('sources line counts server days when the server answered', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: LearningSourcesLine(sessions: 1, serverDays: 42))));
    expect(find.textContaining('1 session from your phones'), findsOneWidget);
    expect(find.textContaining('42 active days from the server'), findsOneWidget);
    expect(find.byKey(const Key('ispark-sources-retry')), findsNothing);
  });
}

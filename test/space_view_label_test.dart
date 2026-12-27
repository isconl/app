import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/features/spark/screens/ispark_dashboard.dart';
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
    expect(find.descendant(of: label, matching: find.textContaining('Demo', findRichText: true)), findsOneWidget);
    expect(find.descendant(of: label, matching: find.textContaining('Map', findRichText: true)), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('demo-rail-campus')));
    await t.pumpAndSettle();
    expect(find.descendant(of: label, matching: find.textContaining('Campus', findRichText: true)), findsOneWidget);
  });

  testWidgets('BI26121210: label and search share one row, space in light green, view in bold white', (t) async {
    SpaceNavMode.mode.value = SpaceNav.rail;
    t.view.physicalSize = const Size(400, 800);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SpaceView(
          space: 'demo',
          searchHint: 'Search demo',
          tabs: const [SpaceTab('Map', Text('map body')), SpaceTab('Campus', Text('campus body'))],
        ),
      ),
    ));
    await t.pumpAndSettle();
    final label = find.byKey(const Key('space-view-label'));
    final search = find.byKey(const Key('demo-search-entry'));
    expect(find.descendant(of: label, matching: search), findsOneWidget, reason: 'the search sits in the label row');
    expect(find.byType(SpaceSearchButton), findsOneWidget);
    expect(find.byType(SpaceSearchEntry), findsNothing, reason: 'no full-width search bar in rail mode');
    expect(t.getCenter(search).dx, greaterThan(300), reason: 'search on the right');
    final rich = t.widget<RichText>(find.descendant(of: label, matching: find.byType(RichText)).first);
    final spans = <TextSpan>[];
    rich.text.visitChildren((sp) {
      if (sp is TextSpan && (sp.text ?? '').trim().isNotEmpty) spans.add(sp);
      return true;
    });
    expect(spans.first.text, 'Demo');
    expect(spans.last.text, 'Map');
    expect(spans.last.style!.fontWeight, FontWeight.w700);
    expect(spans.last.style!.color, Colors.white);
  });

  testWidgets('BI26121210: a space can hide the label (hub Commander shows its date instead)', (t) async {
    SpaceNavMode.mode.value = SpaceNav.rail;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SpaceView(
          space: 'hub',
          showSearch: false,
          showViewLabel: false,
          tabs: const [SpaceTab('Now', Text('now')), SpaceTab('Today', Text('today'))],
        ),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('space-view-label')), findsNothing);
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

  testWidgets('BI26121237: the label reads Space · View, Overview included', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SpaceViewLabel(space: 'Docket', destination: 'Overview'))));
    expect(find.textContaining('Docket · Overview', findRichText: true), findsOneWidget);
  });
}

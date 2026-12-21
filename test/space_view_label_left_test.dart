// BI26121305 (Sconl, 13 Dec 2026): the rail view label ("Rhythm · Overview") starts at the left, never centred.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/widgets/space_header.dart';

void main() {
  testWidgets('the space and view label is aligned left', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(body: SizedBox(width: 400, child: SpaceViewLabel(space: 'Rhythm', destination: 'Overview'))),
    ));
    await t.pumpAndSettle();
    final label = t.getRect(find.byKey(const ValueKey('Rhythm/Overview')));
    expect(label.left, closeTo(18, 0.5), reason: 'starts at the row padding');
  });

  testWidgets('a short label hugs the left instead of filling and centring', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(body: SizedBox(width: 400, child: SpaceViewLabel(space: 'A', destination: 'B'))),
    ));
    await t.pumpAndSettle();
    final label = t.getRect(find.byKey(const ValueKey('A/B')));
    expect(label.left, closeTo(18, 0.5));
    expect(label.right, lessThan(200), reason: 'centred, a 5-glyph label would sit around the middle of 400 px');
  });
}

// BI26112939: a bare [[term]] opens the same definition pop-up as a defined term, resolved from the module itself or
// any module saved on the phone.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/util/markdown.dart';
import 'package:isconl/features/spark/data/study_search.dart';

void main() {
  test('lookup: own module first, then saved modules, case and plural do not matter', () {
    final other = indexModule('c', 'b.md', 'The [[Proliferation|rapid spread of something]] of offers.');
    expect(glossaryLookup('proliferations', docs: [other])!.definition, 'rapid spread of something');
    expect(glossaryLookup('Proliferation', source: 'A [[proliferation|own meaning]].', docs: [other])!.definition, 'own meaning');
    expect(glossaryLookup('unknown', docs: [other]), isNull);
  });

  testWidgets('a bare term defined in the same module opens the pop-up on tap', (t) async {
    const md = 'First the [[escrow|money held by a third party until a deal closes]] idea.\n\nLater, [[escrow]] again.';
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: Markdown(md)))));
    await t.pumpAndSettle();
    final chips = find.text('escrow');
    expect(chips, findsNWidgets(2));
    await t.tap(chips.last);
    await t.pumpAndSettle();
    expect(find.textContaining('money held by a third party'), findsWidgets);
  });
}

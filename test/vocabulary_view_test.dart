// BI26121331: the Words view, built from the jargon of the modules on this phone.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/views/vocabulary_view.dart';
import 'package:isconl/features/spark/data/study_search.dart';

void main() {
  final docs = [
    ModuleDoc('c1', 'm1.md', 'Leverage', [Para(0, '', 'Leverage multiplies effort. Margin is what you keep.')], [GlossTerm('Margin', 'What is left after costs'), GlossTerm('Leverage', 'Output beyond input')], 1),
    ModuleDoc('c2', 'm2.md', 'Pricing', const [], [GlossTerm('margin', 'A later meaning, ignored')], 0),
  ];

  test('one word per term, A to Z, the first meaning wins, the sentence that uses it is kept', () {
    final w = vocabularyFrom(docs);
    expect(w.map((x) => x.term), ['Leverage', 'Margin']);
    expect(w[1].meaning, 'What is left after costs');
    expect(w[1].usage, 'Margin is what you keep.');
    expect(w[1].module, 'Leverage');
  });

  test('the word of the day holds all day and moves the next', () {
    final w = vocabularyFrom(docs);
    final a = wordOfTheDay(w, DateTime(2026, 12, 15, 8));
    expect(wordOfTheDay(w, DateTime(2026, 12, 15, 23))!.term, a!.term);
    expect(wordOfTheDay(w, DateTime(2026, 12, 16))!.term, isNot(a.term));
  });

  testWidgets('the view shows the word of the day and every word', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: VocabularyView(docs: docs, now: DateTime(2026, 12, 15)))));
    await t.pump();
    expect(find.byKey(const Key('vocab-word-of-the-day')), findsOneWidget);
    expect(find.text('All 2'), findsOneWidget);
  });
}

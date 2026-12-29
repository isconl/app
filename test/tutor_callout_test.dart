import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/util/markdown.dart';

void main() {
  testWidgets('a written tutor callout shows open, labelled Tutor', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Markdown('Intro.\n\n**{tutor} Your Note:** You can land a first call without the offer sheet.\n\nAfter.', variant: MarkdownVariant.reading),
        ),
      ),
    ));
    await t.pumpAndSettle();
    final labels = t.widgetList<Text>(find.byKey(const Key('callout-label'))).map((x) => x.data ?? '').toList();
    expect(labels.any((l) => l.toUpperCase().contains('YOUR NOTE') || l.toUpperCase().contains('TUTOR')), isTrue, reason: '$labels');
    final text = t.widgetList<RichText>(find.byType(RichText)).map((r) => r.text.toPlainText()).join('\n');
    expect(text, contains('first call'));
    expect(text, isNot(contains('{tutor}')));
  });
}

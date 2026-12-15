import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/views/codex_books.dart';

void main() {
  const book = CodexBook(id: 'memoir', title: 'Leverage', subtitle: 'A memoir', chapters: [
    CodexChapter(n: 1, title: 'The Squeeze', part: 'Part One', status: 'draft', file: 'memoir/02.md'),
    CodexChapter(n: 2, title: 'Later', part: 'Part One'),
  ]);

  testWidgets('a book is a tinted card with how much is written, and opens its contents', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: BookTile(book: book, color: Color(0xFFBC8CFF)))));
    expect(find.text('Leverage'), findsOneWidget);
    expect(find.textContaining('1 of 2 chapters'), findsOneWidget);
    expect(find.textContaining('1 in draft'), findsOneWidget);
    await t.tap(find.byKey(const Key('codex-book-memoir')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('codex-book-screen')), findsOneWidget);
    expect(find.text('PART ONE'), findsOneWidget);
    expect(find.text('The Squeeze'), findsOneWidget);
    expect(find.text('planned'), findsOneWidget);
  });

  test('gaps: on their own line a callout, inside a sentence a quiet aside, and every one listed', () {
    const raw = 'She left in [GAP: which year?] for Dubai.\n`[GAP: the name of the school]`\n';
    expect(chapterGaps(raw), ['which year?', 'the name of the school']);
    final body = chapterBody(raw);
    expect(body, contains('*(waiting for your memory: which year?)*'));
    expect(body, contains('> *Waiting for your memory:* the name of the school'));
  });

  test('a book carries its plan', () {
    final b = CodexBook.listFrom({'books': [{'id': 'before-you-decide', 'title': 'Before You Decide', 'plan': 'before-you-decide/_book.md', 'chapters': []}]});
    expect(b.single.plan, 'before-you-decide/_book.md');
  });
}

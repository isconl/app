// BI26121330: the Codex books read like modules; planned chapters greyed; gaps as a quiet callout.
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/views/codex_books.dart';

void main() {
  test('the index lists books with chapters in order; planned ones are not readable', () {
    final books = CodexBook.listFrom({
      'books': [
        {
          'id': 'autobiography',
          'title': 'Autobiography',
          'chapters': [
            {'n': 9, 'title': 'The living chapter', 'status': 'living', 'file': 'autobiography/09_the_living_chapter.md'},
            {'n': 1, 'part': 'Origins', 'title': 'Where it starts', 'status': 'planned'},
          ],
        },
      ],
    });
    expect(books.single.chapters.map((c) => c.n), [1, 9]);
    expect(books.single.chapters.first.readable, isFalse);
    expect(books.single.written, 1);
  });

  test('front matter goes, and a gap line becomes a quiet callout', () {
    const raw = '---\ntitle: The squeeze\nstatus: draft\n---\n\nFirst line.\n[gap: the name of the school]\nLast line.';
    final body = chapterBody(raw);
    expect(body.startsWith('First line.'), isTrue);
    expect(body, contains('> *Waiting for your memory:* the name of the school'));
    expect(body, isNot(contains('status: draft')));
  });
}

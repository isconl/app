/// BI26121330 (Sconl, 13 Dec 2026: "ispark codex, where we have notes, the autobiography and the memoir (both should be
/// ... readable like how our modules are readable, rendered well on mobile)"; 14 Dec: "the view for reading the
/// autobiography and memoir" in this release).
///
/// The books come from hub `/api/codex` (the index: books, their chapters, status living, draft or planned, and the
/// chapter file) and `/api/codex/chapter?file=` (markdown with front matter). Both are kept on the phone once read, so
/// a book reads offline. Planned chapters show greyed; a "[gap: ...]" line in the text is a quiet callout, a place
/// waiting for his memory. Private: the whole space sits inside the privacy veil.
library;

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../../util/markdown.dart';
import '../widgets/common.dart';
import '../note_spot.dart';
import '../widgets/note_card.dart' show showNoteCard;
import '../widgets/privacy_veil.dart';

class CodexChapter {
  const CodexChapter({required this.n, required this.title, this.part = '', this.subtitle = '', this.status = 'planned', this.file = '', this.updated = ''});
  final int n;
  final String title, part, subtitle, status, file, updated;
  bool get readable => file.isNotEmpty && status != 'planned';

  static CodexChapter from(Map<String, dynamic> m) => CodexChapter(
        n: fmt.i(m['n']),
        title: fmt.s(m['title']),
        part: fmt.s(m['part']),
        subtitle: fmt.s(m['subtitle']),
        status: fmt.s(m['status']).isEmpty ? 'planned' : fmt.s(m['status']).toLowerCase(),
        file: fmt.s(m['file']),
        updated: fmt.s(m['updated']),
      );
}

class CodexBook {
  const CodexBook({required this.id, required this.title, this.subtitle = '', this.chapters = const []});
  final String id, title, subtitle;
  final List<CodexChapter> chapters;
  int get written => chapters.where((c) => c.readable).length;

  static List<CodexBook> listFrom(dynamic index) => [
        for (final b in fmt.lm(fmt.m(index)['books']))
          CodexBook(
            id: fmt.s(b['id']),
            title: fmt.s(b['title']),
            subtitle: fmt.s(b['subtitle']),
            chapters: [for (final c in fmt.lm(b['chapters'])) CodexChapter.from(c)]..sort((a, b) => a.n.compareTo(b.n)),
          ),
      ];
}

/// A chapter's markdown without its front matter, with every "[gap: ...]" line made a callout the reader draws
/// quietly. Pure, so it is tested.
String chapterBody(String raw) {
  var t = raw.replaceAll('\r\n', '\n');
  if (t.startsWith('---\n')) {
    final end = t.indexOf('\n---', 4);
    if (end > 0) t = t.substring(t.indexOf('\n', end + 1) + 1);
  }
  return t.split('\n').map((l) {
    final m = RegExp(r'^\s*\[gap:\s*(.*?)\]\s*$', caseSensitive: false).firstMatch(l);
    return m == null ? l : '> *Waiting for your memory:* ${m.group(1)}';
  }).join('\n').trim();
}

/// The Books tab of Codex: each book with its chapters.
class CodexBooksView extends StatelessWidget {
  const CodexBooksView({super.key});

  @override
  Widget build(BuildContext context) {
    final snap = AppScope.of(context).store.detail('codex', 'index', '/api/codex');
    return Veiled(
      child: SnapshotView(
        snapshot: snap,
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 96),
        empty: const EmptyState('No books yet', 'The autobiography and the memoir appear here as they are written.', icon: Icons.auto_stories_rounded),
        builder: (context, data) {
          final books = CodexBook.listFrom(data);
          if (books.isEmpty) {
            return const EmptyState('No books yet', 'The autobiography and the memoir appear here as they are written.', icon: Icons.auto_stories_rounded);
          }
          return Column(key: const Key('codex-books'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < books.length; i++) BookTile(book: books[i], color: bookColor(i)),
          ]);
        },
      ),
    );
  }
}

/// BI26121504: each book wears its own colour, the way each iSpark track does.
Color bookColor(int i) => const [Color(0xFFBC8CFF), Color(0xFFD9A259), Color(0xFF6EA6D9), Color(0xFF4FB0A5)][i % 4];

/// BI26121504 (Sconl, 14 Dec 2026: "their uis as elegant and aesthetic as the ispark tracks"): a book as a track card,
/// tinted in its colour, with the title, the line under it, how much is written as a bar, and the counts.
class BookTile extends StatelessWidget {
  const BookTile({super.key, required this.book, required this.color});
  final CodexBook book;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final total = book.chapters.length;
    final drafts = book.chapters.where((c) => c.status == 'draft').length;
    final living = book.chapters.where((c) => c.status == 'living').length;
    final tint = Color.alphaBlend(color.withValues(alpha: 0.08), C.panel);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        key: Key('codex-book-${book.id}'),
        color: tint,
        padding: EdgeInsets.zero,
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => BookScreen(book: book, color: color))),
        child: Stack(children: [
          Positioned(left: 0, top: 0, bottom: 0, child: Container(width: 4, color: color.withValues(alpha: 0.85))),
          Padding(
            padding: const EdgeInsets.fromLTRB(Sz.pad + 6, Sz.pad, Sz.pad, Sz.pad),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Icons.auto_stories_rounded, size: 18, color: color),
                const SizedBox(width: 8),
                Expanded(child: Text(book.title, style: T.title.copyWith(color: C.text), maxLines: 1, overflow: TextOverflow.ellipsis)),
                const Icon(Icons.chevron_right_rounded, size: 18, color: C.text3),
              ]),
              if (book.subtitle.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(book.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text3, fontStyle: FontStyle.italic)),
              ],
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: total == 0 ? 0 : book.written / total,
                  minHeight: 4,
                  backgroundColor: C.border,
                  valueColor: AlwaysStoppedAnimation(color),
                ),
              ),
              const SizedBox(height: 9),
              Text.rich(TextSpan(style: T.small.copyWith(color: C.text2), children: [
                TextSpan(text: '${book.written} of $total chapters', style: T.small.copyWith(color: C.text, fontWeight: FontWeight.w700)),
                if (living > 0) TextSpan(text: ' · $living living'),
                if (drafts > 0) TextSpan(text: ' · $drafts in draft'),
              ])),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// A book's contents: parts as quiet headings, each chapter numbered, its state on the right.
class BookScreen extends StatelessWidget {
  const BookScreen({super.key, required this.book, required this.color});
  final CodexBook book;
  final Color color;

  @override
  Widget build(BuildContext context) {
    String? lastPart;
    final rows = <Widget>[];
    for (final c in book.chapters) {
      if (c.part.isNotEmpty && c.part != lastPart) {
        lastPart = c.part;
        rows.add(Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 6),
          child: Text(c.part.toUpperCase(), style: T.monoSmall.copyWith(fontSize: 10, color: color, letterSpacing: 1.1)),
        ));
      }
      rows.add(InkWell(
        key: Key('codex-chapter-${book.id}-${c.n}'),
        borderRadius: BorderRadius.circular(12),
        onTap: c.readable ? () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CodexReader(book: book, chapter: c))) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              width: 34,
              child: Text(c.n.toString().padLeft(2, '0'), style: T.monoSmall.copyWith(fontSize: 13, color: c.readable ? color : C.text3)),
            ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.title, style: T.body2.copyWith(color: c.readable ? C.text : C.text3, fontWeight: c.readable ? FontWeight.w600 : null)),
                if (c.subtitle.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(c.subtitle, style: T.tiny.copyWith(color: C.text3))),
              ]),
            ),
            chapterStatus(c.status),
          ]),
        ),
      ));
    }
    return Scaffold(
      appBar: AppBar(title: Text(book.title, style: T.body2)),
      body: Veiled(
        hint: false,
        child: ListView(
          key: const Key('codex-book-screen'),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
          children: [
            Text(book.title, style: T.headline),
            if (book.subtitle.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(book.subtitle, style: T.body2.copyWith(color: C.text3, fontStyle: FontStyle.italic))),
            const SizedBox(height: 14),
            Container(height: 1, color: C.border),
            ...rows,
          ],
        ),
      ),
    );
  }
}

Widget chapterStatus(String s) {
  final (label, color) = switch (s) {
    'living' => ('living', C.greenBright),
    'draft' => ('draft', C.amber),
    _ => ('planned', C.text3),
  };
  return Container(
    margin: const EdgeInsets.only(left: 8, top: 2),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(20)),
    child: Text(label, style: T.tiny.copyWith(color: color)),
  );
}

/// One chapter, read like a module: the book and chapter on top, the text, then the next chapter.
class CodexReader extends StatelessWidget {
  const CodexReader({super.key, required this.book, required this.chapter});
  final CodexBook book;
  final CodexChapter chapter;

  @override
  Widget build(BuildContext context) {
    final snap = AppScope.of(context).store.detail('codex-ch', chapter.file, '/api/codex/chapter?file=${Uri.encodeQueryComponent(chapter.file)}');
    final readable = book.chapters.where((c) => c.readable).toList();
    final i = readable.indexWhere((c) => c.file == chapter.file);
    final next = i >= 0 && i + 1 < readable.length ? readable[i + 1] : null;
    // BI26121504 (Sconl, 14 Dec 2026: "I need to be able to take notes to correct the entries or chapters"): a note
    // taken here, from the logo or the pen, is filed under Codex with the book and chapter, and the next notes pull
    // reads it and revises the chapter.
    final spot = NoteSpot(space: 'Codex', title: book.title, where: 'Chapter ${chapter.n} · ${chapter.title}');
    NoteSpots.instance.set(context, spot);
    return Scaffold(
      appBar: AppBar(title: Text(book.title, style: T.body2), actions: [
        IconButton(
          key: const Key('codex-note'),
          tooltip: 'Note on this chapter',
          icon: const Icon(Icons.edit_note_rounded),
          onPressed: () => showNoteCard(context, spot: spot),
        ),
      ]),
      body: Veiled(
        child: SnapshotView(
          snapshot: snap,
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 96),
          builder: (context, data) => Column(key: const Key('codex-reader'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('CHAPTER ${chapter.n}${chapter.part.isEmpty ? '' : ' · ${chapter.part.toUpperCase()}'}',
                style: T.monoSmall.copyWith(fontSize: 10, color: const Color(0xFFBC8CFF), letterSpacing: 1)),
            const SizedBox(height: 6),
            Text(chapter.title, style: T.headline),
            if (chapter.subtitle.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(chapter.subtitle, style: T.body2.copyWith(color: C.text3))),
            if (chapter.updated.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${chapter.status} · ${chapter.updated}', style: T.tiny.copyWith(color: C.text3))),
            const SizedBox(height: 18),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: VeilValue(child: Markdown(chapterBody(fmt.s(fmt.m(data)['text'])), variant: MarkdownVariant.reading)),
              ),
            ),
            if (next != null) ...[
              const SizedBox(height: 28),
              OutlinedButton.icon(
                key: const Key('codex-next'),
                onPressed: () => Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => CodexReader(book: book, chapter: next))),
                icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                label: Text('Chapter ${next.n}: ${next.title}'),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

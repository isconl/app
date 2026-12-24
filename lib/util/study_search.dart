import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/db.dart';
import 'fmt.dart' as fmt;

/// BI26100156: search across the modules on the device. The index is built in
/// memory from the downloaded module bodies (already stored on the device), so
/// it works with no signal. Paragraph numbering matches the reader's own
/// (blank-line split, non-empty chunks), so a result can jump to its place.
class Para {
  Para(this.index, this.heading, this.text);
  final int index;
  final String heading;
  final String text;
}

class GlossTerm {
  GlossTerm(this.term, this.definition, {this.usage});
  final String term;
  final String definition;

  /// BI26122415: the sentence that uses it, found while the module is indexed (off the screen's thread). Null when
  /// it was not looked for.
  final String? usage;
}

class ModuleDoc {
  ModuleDoc(this.course, this.file, this.title, this.paras, this.terms, this.paraCount);
  final String course;
  final String file;
  final String title;
  final List<Para> paras;
  final List<GlossTerm> terms;

  /// How many chunks the reader counts, headings and all.
  final int paraCount;
  String get key => '$course/$file';
}

final _jargon = RegExp(r'\[\[(?!link:)([^\]|]+)\|([^\]]+)\]\]');

final _linkMark = RegExp(r'\[\[link:([^\]|]*)\|?([^\]]*)\]\]');
final _mdLink = RegExp(r'!?\[([^\]]*)\]\([^)]*\)');
final _marks = RegExp(r'[*_`>#]+');
final _listMark = RegExp(r'^\s*(?:[-+]|\d+[.)])\s+', multiLine: true);
final _spaces = RegExp(r'\s+');
final _blank = RegExp(r'\n\s*\n');
final _headingLine = RegExp(r'^(#{1,6})\s+(.*)$');
final _sentenceEnd = RegExp(r'(?<=[.!?])\s+');

/// Markdown to plain words: no emphasis marks, link targets or jargon markers.
String plain(String md) {
  var t = md;
  t = t.replaceAllMapped(_jargon, (m) => m[1]!);
  t = t.replaceAllMapped(_linkMark, (m) => m[2]!.isNotEmpty ? m[2]! : m[1]!);
  t = t.replaceAllMapped(_mdLink, (m) => m[1]!);
  t = t.replaceAll(_marks, '');
  t = t.replaceAll(_listMark, '');
  return t.replaceAll(_spaces, ' ').trim();
}

ModuleDoc indexModule(String course, String file, String markdown, {String? title}) {
  final chunks = markdown.split(_blank).where((p) => p.trim().isNotEmpty).toList();
  var heading = '';
  var docTitle = title ?? '';
  final paras = <Para>[];
  final terms = <GlossTerm>[];
  final seen = <String>{};
  for (var i = 0; i < chunks.length; i++) {
    final raw = chunks[i].trim();
    final firstLine = raw.split('\n').first;
    final h = _headingLine.firstMatch(firstLine);
    if (h != null) {
      heading = plain(h[2]!);
      if (docTitle.isEmpty && h[1] == '#') docTitle = heading;
    }
    for (final m in _jargon.allMatches(raw)) {
      final term = m[1]!.trim();
      if (seen.add(term.toLowerCase())) terms.add(GlossTerm(term, plain(m[2]!)));
    }
    final text = plain(raw);
    if (text.isNotEmpty) paras.add(Para(i, heading, text));
  }
  final used = [for (final t in terms) GlossTerm(t.term, t.definition, usage: sentenceUsing(paras, t.term))];
  return ModuleDoc(course, file, docTitle.isEmpty ? file : docTitle, paras, used, chunks.length);
}

/// The first sentence in [paras] that uses [term], or ''.
String sentenceUsing(List<Para> paras, String term) {
  final t = term.toLowerCase();
  for (final p in paras) {
    if (!p.text.toLowerCase().contains(t)) continue;
    for (final s in p.text.split(_sentenceEnd)) {
      if (s.toLowerCase().contains(t)) return s.trim().length > 240 ? '${s.trim().substring(0, 239)}…' : s.trim();
    }
  }
  return '';
}

/// BI26122415: indexes saved module bodies (snapshot key, stored JSON). Top level so it runs in another isolate; one
/// unreadable body is skipped and never stops the rest. The answer lines up with [rows]; null means nothing to index.
List<ModuleDoc?> indexSnapshots(List<(String, String)> rows) => [for (final r in rows) _indexSnapshot(r.$1, r.$2)];

ModuleDoc? _indexSnapshot(String key, String json) {
  try {
    final id = key.substring('lesson:'.length);
    final slash = id.indexOf('/');
    if (slash < 0) return null;
    final m = fmt.m(jsonDecode(json));
    final content = fmt.s(m['content']);
    if (content.isEmpty) return null;
    final title = fmt.s(m['title']);
    return indexModule(id.substring(0, slash), id.substring(slash + 1), content, title: title.isEmpty ? null : title);
  } catch (_) {
    return null;
  }
}

class ModuleHit {
  ModuleHit(this.doc);
  final ModuleDoc doc;
}

class GlossaryHit {
  GlossaryHit(this.doc, this.term);
  final ModuleDoc doc;
  final GlossTerm term;
}

class TextHit {
  TextHit(this.doc, this.para, this.snippet, this.marks);
  final ModuleDoc doc;
  final Para para;

  /// About two lines around the first match.
  final String snippet;

  /// Character ranges in [snippet] to highlight.
  final List<(int, int)> marks;
}

class SearchResults {
  SearchResults(this.modules, this.glossary, this.text);
  final List<ModuleHit> modules;
  final List<GlossaryHit> glossary;
  final List<TextHit> text;
  bool get isEmpty => modules.isEmpty && glossary.isEmpty && text.isEmpty;
  static final empty = SearchResults(const [], const [], const []);
}

List<String> queryTerms(String q) => [for (final t in q.toLowerCase().split(RegExp(r'\s+'))) if (t.isNotEmpty) t];

const minQueryLength = 2;

/// Modules whose title matches, glossary terms that match, and paragraphs that
/// contain every word of the query. [textLimit] bounds the paragraph list.
SearchResults searchDocs(List<ModuleDoc> docs, String query, {int textLimit = 30, int snippetChars = 150}) {
  final q = query.trim();
  if (q.length < minQueryLength) return SearchResults.empty;
  final terms = queryTerms(q);
  final modules = <ModuleHit>[];
  final gloss = <GlossaryHit>[];
  final text = <TextHit>[];
  for (final d in docs) {
    final title = d.title.toLowerCase();
    if (terms.every(title.contains)) modules.add(ModuleHit(d));
    for (final t in d.terms) {
      final low = t.term.toLowerCase();
      if (terms.every(low.contains)) gloss.add(GlossaryHit(d, t));
    }
    if (text.length >= textLimit) continue;
    for (final p in d.paras) {
      final low = p.text.toLowerCase();
      if (!terms.every(low.contains)) continue;
      final (snippet, marks) = _snippet(p.text, terms, snippetChars);
      text.add(TextHit(d, p, snippet, marks));
      if (text.length >= textLimit) break;
    }
  }
  return SearchResults(modules, gloss, text);
}

(String, List<(int, int)>) _snippet(String full, List<String> terms, int width) {
  final low = full.toLowerCase();
  var first = low.length;
  for (final t in terms) {
    final i = low.indexOf(t);
    if (i >= 0 && i < first) first = i;
  }
  var start = (first - width ~/ 3).clamp(0, full.length);
  if (start > 0) {
    final sp = full.indexOf(' ', start);
    if (sp >= 0 && sp < first) start = sp + 1;
  }
  final end = (start + width).clamp(0, full.length);
  var s = full.substring(start, end);
  final prefix = start > 0 ? '…' : '';
  final suffix = end < full.length ? '…' : '';
  final marks = <(int, int)>[];
  final sLow = s.toLowerCase();
  for (final t in terms) {
    var from = 0;
    while (true) {
      final i = sLow.indexOf(t, from);
      if (i < 0) break;
      marks.add((i + prefix.length, i + t.length + prefix.length));
      from = i + t.length;
    }
  }
  marks.sort((a, b) => a.$1.compareTo(b.$1));
  return ('$prefix$s$suffix', marks);
}

/// Index of every module body on the device, built on first use.
///
/// BI26122415 (Sconl, 24 Dec 2026: Words "seems to load slow"): the parsing used to run on the screen's own thread,
/// one module after another, and nothing showed until all were done. It now runs in another isolate, in batches, and
/// only for modules saved since the last look, so a refreshed module is picked up too.
class StudyIndex extends ChangeNotifier {
  StudyIndex._() : _frozen = false;
  static final StudyIndex instance = StudyIndex._();

  /// A fixed index that never rescans the database.
  @visibleForTesting
  StudyIndex.forTesting(this.docs) : _frozen = true;

  /// An empty index that does scan.
  @visibleForTesting
  StudyIndex.live() : _frozen = false;

  static const _batch = 60;

  final bool _frozen;
  List<ModuleDoc> docs = const [];

  /// snapshot key -> when its copy was saved, and what it indexed to.
  final Map<String, (int, ModuleDoc?)> _known = {};
  bool building = false;

  /// True once a full look at the device has finished.
  bool ready = false;

  Future<void> ensureBuilt(AppDb db) async {
    if (building || _frozen) return;
    building = true;
    try {
      final stamps = await db.snapshotStampsWithPrefix('lesson:');
      final before = _known.length;
      _known.removeWhere((k, _) => !stamps.containsKey(k));
      var changed = _known.length != before;
      final todo = [for (final e in stamps.entries) if (_known[e.key]?.$1 != e.value) e.key];
      for (var i = 0; i < todo.length; i += _batch) {
        final rows = <(String, String)>[];
        for (final key in todo.skip(i).take(_batch)) {
          final json = await db.getSnapshotJson(key);
          if (json != null) rows.add((key, json));
        }
        final indexed = await compute(indexSnapshots, rows);
        for (var j = 0; j < rows.length; j++) {
          _known[rows[j].$1] = (stamps[rows[j].$1]!, indexed[j]);
        }
        changed = true;
      }
      if (changed) docs = [for (final k in stamps.keys) if (_known[k]?.$2 != null) _known[k]!.$2!];
      if (changed || !ready) {
        ready = true;
        notifyListeners();
      }
    } catch (_) {
      // A failed scan leaves the old index in place.
    } finally {
      building = false;
    }
  }
}

/// BI26112939: the definition for a bare `[[term]]` marker (course standard §12.1: a term defined elsewhere). The module's
/// own `[[term|definition]]` markers first, then every module saved on this phone (the study index). Case and a plain
/// plural do not matter ("Proliferation", "proliferations"). Null when no module defines it.
GlossTerm? glossaryLookup(String term, {String? source, List<ModuleDoc>? docs}) {
  String key(String t) {
    var k = t.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (k.endsWith('ies') && k.length > 4) return '${k.substring(0, k.length - 3)}y';
    if (k.endsWith('es') && RegExp(r'(s|x|z|ch|sh)es$').hasMatch(k)) return k.substring(0, k.length - 2);
    if (k.endsWith('s') && !k.endsWith('ss') && k.length > 3) return k.substring(0, k.length - 1);
    return k;
  }

  final want = key(term);
  if (want.isEmpty) return null;
  if (source != null && source.isNotEmpty) {
    for (final m in _jargon.allMatches(source)) {
      if (key(m[1]!) == want) return GlossTerm(m[1]!.trim(), plain(m[2]!));
    }
  }
  for (final d in docs ?? StudyIndex.instance.docs) {
    for (final t in d.terms) {
      if (key(t.term) == want) return t;
    }
  }
  // BI26122363: offline, a word kept on the phone still has its meaning, even when no saved module defines it now.
  if (docs == null && glossaryFallback != null) return glossaryFallback!(term);
  return null;
}

/// BI26122363: set by the vocabulary cache; the meaning of a word kept on the phone, or null.
GlossTerm? Function(String term)? glossaryFallback;


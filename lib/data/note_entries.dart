/// BI26112301: several notes per module, each anchored to its paragraph, each entry with its own time.
///
/// The server keeps one text per module (`/api/learning/notes`, spark), and the web console shows that text as
/// markdown. So the entries live inside that one text, each opened by a one-line HTML comment that markdown never
/// shows:
///
/// ```text
/// <!-- note id=n1k2 anchor=3 created=2026-11-26T18:30:00Z edited=2026-11-26T18:41:00Z quote="Ship the base phrase" -->
/// the entry's own text
/// ```
///
/// A note written before this (plain text, no markers) reads as one entry with no anchor and no time, and is
/// written back unchanged until it is edited. Old clients keep working: they see readable text.
library;

class NoteEntry {
  const NoteEntry({required this.id, required this.text, this.anchor, this.quote = '', this.created, this.edited, this.where = '', this.lat, this.lon, this.distilled = '', this.row = '', this.attachments = const [], this.tags = const [], this.locked = false, this.released = false});
  final String id;
  final String text;
  final int? anchor;
  final String quote;
  final DateTime? created;
  final DateTime? edited;

  /// 5 Dec 2026: where in the app a note was taken when it is not on a module paragraph ("Calendar · December").
  final String where;

  /// BI26120611 (Sconl, 6 Dec): where the phone was when the note was started, to six decimals, for a later heatmap of
  /// where he is active. Null when location is off or no fix came.
  final double? lat, lon;

  /// BI26121001 (Sconl, 10 Dec): whether a session has distilled this note, and how. The notes tooling stamps
  /// `distilled=<status>` (acted, filed, read or dropped, from the notes ledger) on the note's marker; only the status
  /// travels, never the outcome text. Empty means not yet distilled.
  final String distilled;
  bool get isDistilled => distilled.isNotEmpty;

  /// BI26121010: the slate row that holds the action this note became (`row=BI26120910`), stamped beside
  /// `distilled=` from the notes ledger. Only the id travels; empty when none was filed.
  final String row;

  /// BI26121516 (Sconl, 15 Dec 2026): photos and files attached to this page, as hold paths (`notes/attachments/...`).
  /// The files live in hold, so they travel with his login to any phone; the marker carries only the paths.
  final List<String> attachments;

  /// BI26122351 (Sconl, 23 Dec 2026): rough categories picked on the tag row above the formatting buttons (slate,
  /// ideas, journals; more than one allowed). Written on the marker as `tags=slate|ideas`.
  final List<String> tags;

  /// BI26122540: the padlock. A locked entry never carries words here: only which note it is and when ([PrivateNotes] has the
  /// rest, behind his fingerprint). [released] travels once (`locked=0`), to tell the server he unlocked it.
  final bool locked, released;

  /// This entry with its words, place, quote, files and tags taken out.
  NoteEntry toLocked({String? id}) => NoteEntry(id: id ?? this.id, text: privateNoteStub, anchor: anchor, created: created, edited: edited, distilled: distilled, row: row, locked: true);

  NoteEntry copyWith({String? text, DateTime? edited, List<String>? attachments, List<String>? tags}) => NoteEntry(
      id: id, text: text ?? this.text, anchor: anchor, quote: quote, created: created, edited: edited ?? this.edited, where: where, lat: lat, lon: lon, distilled: distilled, row: row,
      attachments: attachments ?? this.attachments, tags: tags ?? this.tags, locked: locked, released: released);
}

/// All a locked note says in the module's text, on the server's file and in any export.
const privateNoteStub = '[private note]';

final _marker = RegExp(r'^<!-- note ([^\n]*?) -->[ \t]*$', multiLine: true);
final _attr = RegExp(r'(\w+)=("((?:[^"\\]|\\.)*)"|\S+)');

String _esc(String v) => v.replaceAll(r'\', r'\\').replaceAll('"', r'\"').replaceAll('\n', ' ').replaceAll('-->', '- ->');
String _unesc(String v) => v.replaceAllMapped(RegExp(r'\\(.)'), (m) => m.group(1)!);

/// The entries in a module's note text, in the order written.
List<NoteEntry> parseNoteEntries(String text) {
  final marks = _marker.allMatches(text).toList();
  if (marks.isEmpty) {
    final t = text.trim();
    return t.isEmpty ? const [] : [NoteEntry(id: 'legacy', text: t)];
  }
  final out = <NoteEntry>[];
  final lead = text.substring(0, marks.first.start).trim();
  if (lead.isNotEmpty) out.add(NoteEntry(id: 'legacy', text: lead));
  for (var i = 0; i < marks.length; i++) {
    final m = marks[i];
    final end = i + 1 < marks.length ? marks[i + 1].start : text.length;
    final attrs = <String, String>{};
    for (final a in _attr.allMatches(m.group(1)!)) {
      attrs[a.group(1)!] = a.group(3) != null ? _unesc(a.group(3)!) : a.group(2)!;
    }
    final body = text.substring(m.end, end).trim();
    if (attrs['locked'] == '1' || body == privateNoteStub) {
      out.add(NoteEntry(
        id: attrs['id'] ?? 'e$i',
        text: privateNoteStub,
        anchor: int.tryParse(attrs['anchor'] ?? ''),
        created: DateTime.tryParse(attrs['created'] ?? ''),
        edited: DateTime.tryParse(attrs['edited'] ?? ''),
        distilled: RegExp(r'^[a-z]{1,12}$').hasMatch(attrs['distilled'] ?? '') ? attrs['distilled']! : '',
        row: RegExp(r'^[A-Z]{1,3}\d{6,10}[a-z]?$').hasMatch(attrs['row'] ?? '') ? attrs['row']! : '',
        locked: true,
      ));
      continue;
    }
    out.add(NoteEntry(
      id: attrs['id'] ?? 'e$i',
      text: body,
      anchor: int.tryParse(attrs['anchor'] ?? ''),
      quote: attrs['quote'] ?? '',
      created: DateTime.tryParse(attrs['created'] ?? ''),
      edited: DateTime.tryParse(attrs['edited'] ?? ''),
      where: attrs['where'] ?? '',
      lat: double.tryParse(attrs['lat'] ?? ''),
      lon: double.tryParse(attrs['lon'] ?? ''),
      distilled: RegExp(r'^[a-z]{1,12}$').hasMatch(attrs['distilled'] ?? '') ? attrs['distilled']! : '',
      row: RegExp(r'^[A-Z]{1,3}\d{6,10}[a-z]?$').hasMatch(attrs['row'] ?? '') ? attrs['row']! : '',
      attachments: (attrs['att'] ?? '').split('|').where((x) => x.trim().isNotEmpty).toList(),
      released: attrs['locked'] == '0',
      tags: (attrs['tags'] ?? '').split('|').where((x) => RegExp(r'^[a-z][a-z0-9-]{0,23}$').hasMatch(x)).toList(),
    ));
  }
  return out;
}

String _iso(DateTime t) => '${t.toUtc().toIso8601String().substring(0, 19)}Z';

/// The module's note text for [entries]. A lone legacy entry is written back as the plain text it was.
String serializeNoteEntries(List<NoteEntry> entries) {
  final kept = entries.where((e) => e.text.trim().isNotEmpty).toList();
  if (kept.length == 1 && kept.first.id == 'legacy') return kept.first.text.trim();
  final b = StringBuffer();
  for (final e in kept) {
    if (b.isNotEmpty) b.write('\n\n');
    // A locked entry is written as its stub whatever the caller put in it.
    final open = !e.locked;
    b.write('<!-- note id=${e.id}');
    if (e.anchor != null) b.write(' anchor=${e.anchor}');
    if (e.created != null) b.write(' created=${_iso(e.created!)}');
    if (e.edited != null) b.write(' edited=${_iso(e.edited!)}');
    if (open && e.quote.isNotEmpty) b.write(' quote="${_esc(e.quote)}"');
    if (open && e.where.isNotEmpty) b.write(' where="${_esc(e.where)}"');
    if (open && e.lat != null && e.lon != null) b.write(' lat=${e.lat!.toStringAsFixed(6)} lon=${e.lon!.toStringAsFixed(6)}');
    if (e.distilled.isNotEmpty) b.write(' distilled=${e.distilled}');
    if (e.row.isNotEmpty) b.write(' row=${e.row}');
    if (open && e.attachments.isNotEmpty) b.write(' att="${_esc(e.attachments.join('|'))}"');
    if (open && e.tags.isNotEmpty) b.write(' tags=${e.tags.join('|')}');
    if (e.locked) b.write(' locked=1');
    if (open && e.released) b.write(' locked=0');
    b.write(' -->\n');
    b.write(open ? e.text.trim() : privateNoteStub);
  }
  return b.toString();
}

/// Readable text for display, export and copying: each entry under a small time line, no markers.
String readableNoteText(String text) {
  final es = parseNoteEntries(text);
  if (es.length == 1 && es.first.id == 'legacy') return es.first.text;
  return es.map((e) {
    if (e.locked) return [if (e.created != null) noteTime(e.created!), 'Private note'].join(' · ');
    final head = [
      if (e.created != null) noteTime(e.created!),
      if (e.edited != null) 'edited',
      if (e.where.isNotEmpty) e.where,
      if (e.quote.isNotEmpty) '"${e.quote}"',
    ].join(' · ');
    return head.isEmpty ? e.text : '$head\n${e.text}';
  }).join('\n\n');
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "23 Nov, 08:41" in the phone's own time.
String noteTime(DateTime t) {
  final l = t.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${l.day} ${_months[l.month - 1]}, ${two(l.hour)}:${two(l.minute)}';
}

/// The first few words of a paragraph, so an anchor still reads right after the module is edited.
String quoteOf(String paragraph, {int words = 6}) {
  final clean = paragraph
      .replaceAll(RegExp(r'\{[a-z]+\}'), '')
      .replaceAll(RegExp(r'[*_#>`\[\]]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final w = clean.split(' ').where((x) => x.isNotEmpty).take(words).toList();
  return w.join(' ');
}

/// A short id that is unique enough inside one module's note.
String newNoteId(DateTime now) => 'n${now.microsecondsSinceEpoch.toRadixString(36)}';

/// 5 Dec 2026: "20261205 · 19:40", the note card's date and time line.
String noteStamp(DateTime t) {
  final l = t.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${l.year}${two(l.month)}${two(l.day)} · ${two(l.hour)}:${two(l.minute)}';
}

/// Words in a note, markdown markers left out.
int noteWordCount(String text) =>
    RegExp(r"[A-Za-z0-9\u00C0-\u024F'’]+").allMatches(text.replaceAll(RegExp(r'[*=#_`>-]'), ' ')).length;

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _monthsLong = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// BI26121103: a note's day the way Sconl reads it, "Friday, December 11 2026".
String noteLongDate(DateTime t) {
  final l = t.toLocal();
  return '${_weekdays[l.weekday - 1]}, ${_monthsLong[l.month - 1]} ${l.day} ${l.year}';
}

/// BI26121103: the long date with the time, "Friday, December 11 2026 · 19:40".
String noteLongStamp(DateTime t) {
  final l = t.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${noteLongDate(l)} · ${two(l.hour)}:${two(l.minute)}';
}

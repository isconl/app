/// BI26121332 (Sconl, 13 Dec 2026: "The DIA profile here is what I mean when I talk about dossier, let us just call it
/// their dossier... Design it better, render it more elegantly"; "each person in my isocial, I need to be able to put
/// profile images, each person should have files linked to them, the files stored in hold... even their stylus file is
/// to be linked to them... a change log"). Architecture: PI26121323.
///
/// A dossier is markdown served by `/api/circle/dia?id=`. This reads its parts:
///
/// ```text
///   photo: hold:<path>          optional header lines (key: value) before the first heading
///   stylus: <card or doc key>
///   updated: YYYY-MM-DD
///   ## Carrot                   what draws them (wants)
///   ## Stick                    what they avoid or fear (needs, pressure points)
///   ## Inferences               the read that is not obvious
///   ## Files                    - <title>: hold:<path>   (one copy in hold, referenced, never stored again)
///   ## Change log               - YYYY-MM-DD: what changed and why
///   ## <anything else>          a prose section, in order
/// ```
///
/// Both openings read the same: the current `# Dossier: <name>` / `Format: dossier 3.0`, and the older framework
/// heading still in some files.
///
/// Pure, so it is tested.
library;

import 'dart:convert';

/// One evidence tag in a line: `[OBSERVED: source]`, `[INFERRED: reason]` or a bare `[INFERRED]`.
class Evidence {
  const Evidence(this.kind, this.detail);

  /// observed or inferred.
  final String kind;
  final String detail;
}

final _evidenceRe = RegExp(r'\s*[\u2014\-]?\s*\[(OBSERVED|INFERRED)(?::\s*([^\]]*))?\]', caseSensitive: false);

/// The line without its evidence tags, and the tags, so the view can draw them as quiet chips.
(String, List<Evidence>) splitEvidence(String line) {
  final tags = [
    for (final m in _evidenceRe.allMatches(line)) Evidence(m.group(1)!.toLowerCase(), (m.group(2) ?? '').trim()),
  ];
  return (line.replaceAll(_evidenceRe, '').trim(), tags);
}

/// Prose with its evidence tags turned into short inline marks the markdown reader draws quietly.
String quietEvidence(String md) =>
    md.replaceAllMapped(_evidenceRe, (m) => ' `${m.group(1)!.toLowerCase()}${(m.group(2) ?? '').trim().isEmpty ? '' : ': ${m.group(2)!.trim()}'}`');

class DossierFile {
  const DossierFile(this.title, this.path);
  final String title;

  /// The path inside hold.
  final String path;
}

class DossierChange {
  const DossierChange(this.date, this.text);
  final String date, text;
}

/// BI26121506: one step of a career, from a `## Career` section bullet. Written as
/// `- 2019 – 2022 · Role · Organisation · Place`, or `- 2019–present: Role, Organisation (Place)`; `to` is empty while
/// the role is current.
class CareerStep {
  const CareerStep({required this.from, this.to = '', required this.role, this.org = '', this.place = '', this.note = '', bool? current})
      : _current = current;
  final String from, to, role, org, place, note;
  final bool? _current;

  /// The JSON block's own flag wins; otherwise an empty or "present" end means current.
  bool get current => _current ?? (to.isEmpty || RegExp(r'^(now|present|current|today)$', caseSensitive: false).hasMatch(to));

  /// No start date on record (the coordinator's null): drawn softly as "date not on record", never hidden.
  bool get undated => !RegExp(r'\d{4}').hasMatch(from);

  /// The year the step starts, for the rail (the last four digits found), or the raw text.
  String get fromYear => RegExp(r'\d{4}').allMatches(from).map((m) => m.group(0)!).lastOrNull ?? from;
  String get toYear => current ? 'now' : (RegExp(r'\d{4}').allMatches(to).map((m) => m.group(0)!).lastOrNull ?? to);
}

final _rangeRe = RegExp(
  r'^((?:[A-Za-z]{3,9}\.?\s+)?\d{4})\s*(?:[\u2013\u2014\-]|to)?\s*((?:[A-Za-z]{3,9}\.?\s+)?\d{4}|now|present|current|today)?\s*[:\u00b7|,]?\s*(.*)$',
  caseSensitive: false,
);

/// Parses one career bullet; null when it does not start with a year.
CareerStep? parseCareerLine(String raw) {
  final line = raw.replaceAll('**', '').trim();
  final m = _rangeRe.firstMatch(line);
  if (m == null || (m.group(3) ?? '').trim().isEmpty) return null;
  var rest = m.group(3)!.trim();
  var note = '';
  final dash = RegExp(r'\s+[\u2014]\s+|\s+-\s+(?=[a-z])').firstMatch(rest);
  if (dash != null) {
    note = rest.substring(dash.end).trim();
    rest = rest.substring(0, dash.start).trim();
  }
  var place = '';
  final paren = RegExp(r'\(([^)]*)\)\s*$').firstMatch(rest);
  if (paren != null) {
    place = paren.group(1)!.trim();
    rest = rest.substring(0, paren.start).trim();
  }
  List<String> parts;
  if (rest.contains('\u00b7')) {
    parts = rest.split('\u00b7');
  } else if (RegExp(r'\s+at\s+').hasMatch(rest)) {
    parts = rest.split(RegExp(r'\s+at\s+'));
  } else {
    parts = rest.split(RegExp(r',\s+'));
  }
  parts = parts.map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
  if (parts.isEmpty) return null;
  if (place.isEmpty && parts.length > 2) place = parts.sublist(2).join(', ');
  return CareerStep(
    from: m.group(1)!.trim(),
    to: (m.group(2) ?? '').trim(),
    role: parts[0],
    org: parts.length > 1 ? parts[1] : '',
    place: place,
    note: note,
  );
}

class DossierSection {
  const DossierSection(this.title, this.body);
  final String title, body;
}

class Dossier {
  const Dossier({
    this.photo = '',
    this.stylus = '',
    this.updated = '',
    this.carrot = const [],
    this.stick = const [],
    this.inferences = const [],
    this.files = const [],
    this.changes = const [],
    this.sections = const [],
    this.glance = const [],
    this.revision = '',
    this.career = const [],
    this.summary = '',
  });

  /// BI26121506: the career, newest first.
  final List<CareerStep> career;

  /// One line under the name, from a `summary:` header line.
  final String summary;

  /// "2, 14 Dec 2026" from a `Dossier revision:` header line, or empty.
  final String revision;

  /// The rest of an "At a glance" card (seat, channel, register), one line each.
  final List<String> glance;

  /// hold path of the profile photo, or empty.
  final String photo;
  final String stylus, updated;
  final List<String> carrot, stick, inferences;
  final List<DossierFile> files;

  /// Newest first.
  final List<DossierChange> changes;
  final List<DossierSection> sections;

  bool get isEmpty =>
      glance.isEmpty &&
      career.isEmpty &&
      carrot.isEmpty && stick.isEmpty && inferences.isEmpty && files.isEmpty && changes.isEmpty && sections.isEmpty;
}

String _holdPath(String v) {
  final t = v.trim();
  return t.startsWith('hold:') ? t.substring(5).trim() : t;
}

List<String> _bullets(String body) => [
      for (final l in body.split('\n'))
        if (RegExp(r'^\s*[-*]\s+').hasMatch(l)) l.replaceFirst(RegExp(r'^\s*[-*]\s+'), '').trim(),
    ].where((s) => s.isNotEmpty).toList();

Dossier parseDossier(String md) {
  final lines = md.replaceAll('\r\n', '\n').split('\n');
  final header = <String, String>{};
  var i = 0;
  // Header lines before the first heading. A leading `# Title` line is skipped (the view already names the person).
  for (; i < lines.length; i++) {
    final l = lines[i].trim();
    if (l.startsWith('## ')) break;
    if (l.startsWith('# ') || l.isEmpty || l == '---') continue;
    final m = RegExp(r'^([A-Za-z][A-Za-z _-]{0,20}):\s*(.+)$').firstMatch(l);
    if (m != null) header[m.group(1)!.trim().toLowerCase()] = m.group(2)!.trim();
  }
  final parts = <(String, String)>[];
  String? title;
  final buf = StringBuffer();
  void flush() {
    final t = title;
    if (t != null) parts.add((t, buf.toString().trim()));
    buf.clear();
  }

  for (; i < lines.length; i++) {
    final l = lines[i];
    if (l.startsWith('## ')) {
      flush();
      title = l.substring(3).trim();
    } else {
      buf.writeln(l);
    }
  }
  flush();

  final carrot = <String>[], stick = <String>[], inferences = <String>[];
  final files = <DossierFile>[];
  final changes = <DossierChange>[];
  final sections = <DossierSection>[];
  final glance = <String>[];
  final career = <CareerStep>[];
  for (final (rawTitle, rawBody) in parts) {
    // The dossier standard numbers its sections ("2. AT A GLANCE (CARD)"); the number and a trailing "(...)" are not the name.
    final t = rawTitle.replaceFirst(RegExp(r'^\d+[a-z]?(\.\d+)*\.?\s+'), '').trim();
    final body = rawBody.split('\n').where((l) => l.trim() != '---').join('\n').trim();
    final k = t.toLowerCase().replaceAll(RegExp(r'\s*\(.*\)\s*$'), '').trim();
    if (k.startsWith('at a glance') || k == 'card') {
      for (final b in _bullets(body)) {
        final m = RegExp(r'^\*\*(.+?):?\*\*:?\s*(.*)$').firstMatch(b);
        final label = (m?.group(1) ?? '').toLowerCase();
        final rest = (m?.group(2) ?? b).trim();
        if (label.contains('carrot') || label.startsWith('wants')) {
          carrot.addAll(rest.split(RegExp(r';\s+')).map((x) => x.trim()).where((x) => x.isNotEmpty));
        } else if (label.contains('stick') || label.contains('pressure') || label.startsWith('fears') || label.startsWith('needs')) {
          stick.addAll(rest.split(RegExp(r';\s+')).map((x) => x.trim()).where((x) => x.isNotEmpty));
        } else {
          glance.add(m == null ? b : '${m.group(1)!.replaceAll(RegExp(r':$'), '')}: $rest');
        }
      }
      continue;
    }
    if (k == 'career' || k.startsWith('career ') || k == 'timeline' || k == 'work history') {
      // The coordinator's form (15 Dec 2026): a fenced ```career block holding a JSON array of
      // {role, org, from, to, place, current?, note}, dates ISO or null.
      final fence = RegExp(r'```career\s*\n([\s\S]*?)```').firstMatch(rawBody);
      if (fence != null) {
        try {
          final list = jsonDecode(fence.group(1)!) as List;
          for (final x in list.whereType<Map>()) {
            String str(Object? v) => v == null ? '' : v.toString().trim();
            final role = str(x['role']);
            if (role.isEmpty) continue;
            final to = str(x['to']);
            career.add(CareerStep(
              from: str(x['from']),
              to: to,
              role: role,
              org: str(x['org']),
              place: str(x['place']),
              note: str(x['note']),
              // In the JSON block a null end means unknown, not ongoing: only `current: true` lights a role.
              current: x['current'] == true,
            ));
          }
        } catch (_) {}
        final rest = rawBody.replaceFirst(fence.group(0)!, '').trim();
        final lines = _bullets(rest);
        for (final b in lines) {
          final c = parseCareerLine(b);
          if (c != null) career.add(c);
        }
        continue;
      }
      final unparsed = <String>[];
      for (final b in _bullets(body)) {
        final c = parseCareerLine(b);
        c == null ? unparsed.add(b) : career.add(c);
      }
      if (unparsed.isNotEmpty) sections.add(DossierSection(t, unparsed.map((u) => '- $u').join('\n')));
      continue;
    }
    if (k.startsWith('carrot') || k == 'wants') {
      carrot.addAll(_bullets(body));
    } else if (k.startsWith('stick') || k == 'needs') {
      stick.addAll(_bullets(body));
    } else if (k.startsWith('inference')) {
      inferences.addAll(_bullets(body));
    } else if (k == 'files' || k == 'linked files') {
      for (final b in _bullets(body)) {
        final at = b.indexOf('hold:');
        if (at < 0) continue;
        final name = b.substring(0, at).replaceAll(RegExp(r'[:\-\s]+$'), '').trim();
        final path = _holdPath(b.substring(at));
        if (path.isNotEmpty) files.add(DossierFile(name.isEmpty ? path.split('/').last : name, path));
      }
    } else if (k.startsWith('change log') || k == 'changelog' || k == 'changes') {
      for (final b in _bullets(body)) {
        final m = RegExp(r'^(\d{4}-\d{2}-\d{2})\s*[:,\-]?\s*(.*)$').firstMatch(b);
        changes.add(m == null ? DossierChange('', b) : DossierChange(m.group(1)!, m.group(2)!.trim()));
      }
    } else if (body.isNotEmpty) {
      sections.add(DossierSection(t, body));
    }
  }
  changes.sort((a, b) => b.date.compareTo(a.date));
  // Newest first; a current role leads.
  // Undated steps keep their written order, after the dated ones.
  final order = {for (var i = 0; i < career.length; i++) career[i]: i};
  career.sort((a, b) {
    if (a.current != b.current) return a.current ? -1 : 1;
    if (a.undated != b.undated) return a.undated ? 1 : -1;
    final c = b.from.compareTo(a.from);
    return c != 0 ? c : order[a]!.compareTo(order[b]!);
  });
  return Dossier(
    career: career,
    summary: header['summary'] ?? header['headline'] ?? '',
    photo: _holdPath(header['photo'] ?? ''),
    stylus: header['stylus'] ?? '',
    updated: header['updated'] ?? (changes.isEmpty ? '' : changes.first.date),
    carrot: carrot,
    stick: stick,
    inferences: inferences,
    files: files,
    changes: changes,
    sections: sections,
    glance: glance,
    revision: (header['dossier revision'] ?? header['revision'] ?? '').split('.').first.trim(),
  );
}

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
/// Pure, so it is tested.
library;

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
  });

  /// hold path of the profile photo, or empty.
  final String photo;
  final String stylus, updated;
  final List<String> carrot, stick, inferences;
  final List<DossierFile> files;

  /// Newest first.
  final List<DossierChange> changes;
  final List<DossierSection> sections;

  bool get isEmpty =>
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
  for (final (t, body) in parts) {
    final k = t.toLowerCase();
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
        final m = RegExp(r'^(\d{4}-\d{2}-\d{2})\s*[:\-]?\s*(.*)$').firstMatch(b);
        changes.add(m == null ? DossierChange('', b) : DossierChange(m.group(1)!, m.group(2)!.trim()));
      }
    } else if (body.isNotEmpty) {
      sections.add(DossierSection(t, body));
    }
  }
  changes.sort((a, b) => b.date.compareTo(a.date));
  return Dossier(
    photo: _holdPath(header['photo'] ?? ''),
    stylus: header['stylus'] ?? '',
    updated: header['updated'] ?? (changes.isEmpty ? '' : changes.first.date),
    carrot: carrot,
    stick: stick,
    inferences: inferences,
    files: files,
    changes: changes,
    sections: sections,
  );
}

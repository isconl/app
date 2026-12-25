/// BI26122541: a new deck document from a template, as a form. Pure: hub's answer in, the content deck fills in out.
library;

import 'dart:math';

import '../util/fmt.dart' as fmt;

class DeckTemplate {
  const DeckTemplate(this.id, this.title, {this.own = false});
  final String id, title;

  /// Made in his own tenant, so it is listed first.
  final bool own;

  static List<DeckTemplate> parse(dynamic json) => [
        for (final t in fmt.lm(fmt.m(json)['templates']))
          if (fmt.s(t['id']).isNotEmpty) DeckTemplate(fmt.s(t['id']), fmt.s(t['title']), own: t['own'] == true),
      ];

  static List<String> spaces(dynamic json) => [for (final s in fmt.m(json)['spaces'] is List ? fmt.m(json)['spaces'] as List : const []) '$s'];
}

class DeckField {
  const DeckField({required this.name, required this.label, this.type = 'text', this.section = '', this.required = false, this.keys = const [], this.options = const []});

  factory DeckField.from(dynamic json) {
    final m = fmt.m(json);
    List<String> strings(dynamic v) => [for (final x in v is List ? v : const []) '$x'];
    return DeckField(
      name: fmt.s(m['name']),
      label: fmt.s(m['label']),
      type: fmt.s(m['type']),
      section: fmt.s(m['section']),
      required: m['required'] == true,
      keys: strings(m['keys']),
      options: strings(m['options']),
    );
  }

  final String name, label, type, section;
  final bool required;
  final List<String> keys, options;

  /// Rows of named parts: a quotation's lines, a meeting's actions.
  bool get rows => (type == 'table-list' || type == 'reasoned-list') && keys.isNotEmpty;
  bool get list => type == 'list';
  bool get select => type == 'select' && options.isNotEmpty;

  /// Deck's labels say how to type a list into one box ("one per line", "action | owner"). The form has its own rows.
  String get plainLabel {
    final s = label.replaceAll(RegExp(r'\s*\([^)]*(\||per line|line each)[^)]*\)'), '').replaceAll(RegExp(r'\s*\(optional\)'), '').trim();
    return s.isEmpty ? name : s;
  }
}

/// "unit_price" as a heading: "Unit price".
String deckKeyLabel(String k) {
  final s = k.replaceAll(RegExp(r'[_-]+'), ' ').trim();
  return s.isEmpty ? k : s[0].toUpperCase() + s.substring(1);
}

class DeckForm {
  const DeckForm({required this.id, required this.title, required this.fields, this.numbered = false});

  factory DeckForm.parse(dynamic json) {
    final m = fmt.m(json);
    return DeckForm(
      id: fmt.s(m['id']),
      title: fmt.s(m['title']),
      numbered: m['numbered'] == true,
      fields: [for (final f in fmt.lm(m['fields'])) if (fmt.s(f['name']).isNotEmpty) DeckField.from(f)],
    );
  }

  final String id, title;

  /// Deck gives it the next number of its space, and that number is its title.
  final bool numbered;
  final List<DeckField> fields;

  /// What he typed, in the shapes deck reads. Empty answers are left out, so deck's own defaults stand.
  /// [values] holds a String per plain field and a list of maps per field of rows.
  Map<String, dynamic> content(Map<String, dynamic> values) {
    final out = <String, dynamic>{};
    for (final f in fields) {
      final v = values[f.name];
      if (f.rows) {
        final rows = [
          for (final r in v is List ? v : const [])
            if (r is Map && r.values.any((x) => '$x'.trim().isNotEmpty)) {for (final k in f.keys) k: '${r[k] ?? ''}'.trim()},
        ];
        if (rows.isNotEmpty) out[f.name] = rows;
      } else if (f.list) {
        final lines = [for (final l in '${v ?? ''}'.split('\n')) if (l.trim().isNotEmpty) l.trim()];
        if (lines.isNotEmpty) out[f.name] = lines;
      } else {
        final s = '${v ?? ''}'.trim();
        if (s.isNotEmpty) out[f.name] = s;
      }
    }
    return out;
  }

  /// The fields deck will ask for that are still empty.
  List<DeckField> missing(Map<String, dynamic> values) {
    final c = content(values);
    return [for (final f in fields) if (f.required && !c.containsKey(f.name)) f];
  }

  /// The choices from fixed lists. Deck may act on one without printing it, so hub does not look for it in the text.
  List<String> chosen(Map<String, dynamic> values) => [for (final f in fields) if (f.select && '${values[f.name] ?? ''}'.isNotEmpty) '${values[f.name]}'];
}

/// Made once per form and kept with it: a second tap, or a retry after a dropped line, finds the first document.
String deckFormRef([Random? r]) {
  final rnd = r ?? Random.secure();
  return [for (var i = 0; i < 12; i++) '0123456789abcdefghijklmnopqrstuvwxyz'[rnd.nextInt(36)]].join();
}

/// A form not finished yet, kept on the phone.
String deckFormKey(String template) => 'deck.form.$template';

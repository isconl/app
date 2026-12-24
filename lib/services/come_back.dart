/// BI26121524 (Sconl, 15 Dec 2026: "each module with a 'come back' clause at the end, let us automate it, let us have
/// them as actually functioning triggers that work to resurface such modules"). The Come Back line of every module on
/// this phone, read into a date, a weekday that repeats, or something only he can see happen. A dated one comes back on
/// its day with a card and one notification; the others wait for his tap. Worked out on the phone, so it needs no
/// connection.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../console/console_mode.dart' show ConsoleKeyValue;
import '../util/fmt.dart' as fmt;
import 'reminders.dart' show ReminderItem;

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// What a Come Back line asks for.
class ComeBackWhen {
  const ComeBackWhen({this.date, this.weekday, this.from, this.until});
  final DateTime? date;

  /// Repeats on this weekday (1 Monday .. 7 Sunday), from [from] until [until].
  final int? weekday;
  final DateTime? from, until;

  /// Neither a date nor a weekday: only he knows when it happens.
  bool get event => date == null && weekday == null;
}

const _days = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];
const _months = ['january', 'february', 'march', 'april', 'may', 'june', 'july', 'august', 'september', 'october', 'november', 'december'];
final _lineRe = RegExp(r'\{return\}\s*Come Back:\s*\**\s*(.+)$', multiLine: true, caseSensitive: false);
final _dateRe = RegExp('\\b(\\d{1,2})(?:st|nd|rd|th)? (${_months.join('|')})(?: (\\d{4}))?', caseSensitive: false);
final _dayRe = RegExp('\\b(${_days.join('|')})\\b', caseSensitive: false);
final _openRe = RegExp(r'\b(whenever|every time|any|each time|the first|if)\b', caseSensitive: false);

/// The line itself, or '' when the module has none.
String comeBackLine(String markdown) => (_lineRe.firstMatch(markdown)?.group(1) ?? '').replaceAll('*', '').trim();

/// The day a module was written, from the date its file name starts with.
DateTime? moduleWritten(String file) {
  final m = RegExp(r'^(\d{4})(\d{2})(\d{2})_').firstMatch(file.split('/').last);
  return m == null ? null : DateTime.tryParse('${m[1]}-${m[2]}-${m[3]}');
}

/// Reads [line]; [written] anchors "Monday" and "tonight" to the week the module was written in.
ComeBackWhen parseComeBack(String line, {DateTime? written}) {
  final low = line.toLowerCase();
  final base = written == null ? null : _day(written);
  final every = RegExp('\\bevery (${_days.join('|')})\\b').firstMatch(low);
  if (every != null) {
    final u = RegExp('\\buntil (?:(\\d{1,2}) )?(${_months.join('|')})').firstMatch(low);
    DateTime? until;
    if (u != null) {
      final from = base ?? _day(DateTime.now());
      final month = _months.indexOf(u[2]!) + 1;
      until = DateTime(month < from.month ? from.year + 1 : from.year, month, int.parse(u[1] ?? '1'));
    }
    return ComeBackWhen(weekday: _days.indexOf(every[1]!) + 1, from: base, until: until);
  }
  final d = _dateRe.firstMatch(low);
  if (d != null) {
    final from = base ?? _day(DateTime.now());
    final month = _months.indexOf(d[2]!) + 1, day = int.parse(d[1]!);
    var date = DateTime(d[3] == null ? from.year : int.parse(d[3]!), month, day);
    if (d[3] == null && from.difference(date).inDays > 60) date = DateTime(from.year + 1, month, day);
    return ComeBackWhen(date: date);
  }
  if (base == null || _openRe.hasMatch(low)) return const ComeBackWhen();
  if (RegExp(r'\b(tonight|today)\b').hasMatch(low)) return ComeBackWhen(date: base);
  if (low.contains('tomorrow')) return ComeBackWhen(date: base.add(const Duration(days: 1)));
  final w = _dayRe.firstMatch(low);
  if (w != null) {
    final want = _days.indexOf(w[1]!) + 1;
    final ahead = (want - base.weekday + 7) % 7;
    return ComeBackWhen(date: DateTime(base.year, base.month, base.day + (ahead == 0 ? 7 : ahead)));
  }
  return const ComeBackWhen();
}

class ComeBackItem {
  ComeBackItem({required this.course, required this.file, required this.title, required this.line, required this.rev}) : when = parseComeBack(line, written: moduleWritten(file));
  final String course, file, title, line, rev;
  final ComeBackWhen when;
  String get key => '$course/$file';

  Map<String, dynamic> toJson() => {'course': course, 'file': file, 'title': title, 'line': line, 'rev': rev};
  static ComeBackItem fromJson(Map<String, dynamic> j) =>
      ComeBackItem(course: fmt.s(j['course']), file: fmt.s(j['file']), title: fmt.s(j['title']), line: fmt.s(j['line']), rev: fmt.s(j['rev']));

  /// The latest day it was asked for on or before [today], or null: one-offs stay up a week, weekly ones two days.
  DateTime? occurrence(DateTime today) {
    final t = _day(today);
    final d = when.date;
    if (d != null) return d.isAfter(t) || t.difference(d).inDays > 7 ? null : d;
    final w = when.weekday;
    if (w == null) return null;
    final at = DateTime(t.year, t.month, t.day - (t.weekday - w + 7) % 7);
    if (t.difference(at).inDays > 2 || (when.until != null && !at.isBefore(when.until!)) || (when.from != null && !at.isAfter(when.from!))) return null;
    return at;
  }
}

class ComeBackStore extends ChangeNotifier {
  ComeBackStore();
  static final instance = ComeBackStore();
  static const _key = 'comeback.v1';
  static const idPrefix = 'comeback:';

  ConsoleKeyValue? _kv;

  /// Every module looked at: those without a line are kept with an empty one, so they are not read again.
  final Map<String, ComeBackItem> _seen = {};

  /// The day each was last answered, and the day he said an event happened.
  final Map<String, String> _done = {}, _happened = {};
  bool _scanning = false;

  Iterable<ComeBackItem> get items => _seen.values.where((i) => i.line.isNotEmpty);

  Future<void> attach(ConsoleKeyValue kv) async {
    _kv = kv;
    try {
      final j = jsonDecode(await kv.read(_key) ?? '{}') as Map;
      for (final x in fmt.lm(j['items'])) {
        final i = ComeBackItem.fromJson(x);
        _seen[i.key] = i;
      }
      fmt.m(j['done']).forEach((k, v) => _done[k] = '$v');
      fmt.m(j['happened']).forEach((k, v) => _happened[k] = '$v');
    } catch (_) {
      // A damaged list is rebuilt by the next scan.
    }
    notifyListeners();
  }

  Future<void> _save() async =>
      _kv?.write(_key, jsonEncode({'items': [for (final i in _seen.values) i.toJson()], 'done': _done, 'happened': _happened}));

  /// Reads the modules on this phone ([local]: "course/file" to its revision) that are new or changed.
  Future<void> scan(Map<String, String> local, Future<String> Function(String course, String file) read) async {
    if (_scanning) return;
    _scanning = true;
    var changed = false;
    try {
      for (final e in Map.of(local).entries) {
        if (_seen[e.key]?.rev == e.value) continue;
        final cut = e.key.indexOf('/');
        if (cut <= 0) continue;
        final course = e.key.substring(0, cut), file = e.key.substring(cut + 1);
        final md = await read(course, file);
        if (md.isEmpty) continue;
        final title = RegExp(r'^# (.+)$', multiLine: true).firstMatch(md)?.group(1)?.trim() ?? '';
        _seen[e.key] = ComeBackItem(course: course, file: file, title: title, line: comeBackLine(md), rev: e.value);
        changed = true;
      }
    } finally {
      _scanning = false;
    }
    if (changed) {
      notifyListeners();
      await _save();
    }
  }

  DateTime? _dueSince(ComeBackItem i, DateTime now) {
    final h = _happened[i.key];
    final at = h != null ? DateTime.tryParse(h) : i.occurrence(now);
    if (at == null) return null;
    final done = _done[i.key];
    return done != null && done.compareTo(fmt.isoDate(at)) >= 0 ? null : at;
  }

  /// What comes back now, the most recent day first.
  List<ComeBackItem> due(DateTime now) {
    final l = [for (final i in items) if (_dueSince(i, now) != null) i];
    return l..sort((a, b) => _dueSince(b, now)!.compareTo(_dueSince(a, now)!));
  }

  /// The ones waiting for something to happen, newest module first.
  List<ComeBackItem> waiting(DateTime now) =>
      [for (final i in items) if (i.when.event && _dueSince(i, now) == null) i]..sort((a, b) => b.file.compareTo(a.file));

  /// Opened or set aside: gone until it is asked for again.
  Future<void> answer(String key, DateTime now) async {
    _done[key] = fmt.isoDate(now);
    _happened.remove(key);
    notifyListeners();
    await _save();
  }

  /// He says the event happened.
  Future<void> happened(String key, DateTime now) async {
    _happened[key] = fmt.isoDate(now);
    _done.remove(key);
    notifyListeners();
    await _save();
  }

  /// One notification on the day, at eight, through the reminders channel.
  List<ReminderItem> reminders(DateTime now) => [
        for (var d = 0; d < 3; d++)
          for (final i in items)
            if (_dueOn(i, DateTime(now.year, now.month, now.day + d)))
              ReminderItem(id: '$idPrefix${i.key}', title: 'Come back to ${i.title}', hour: 8, minute: 0, once: DateTime(now.year, now.month, now.day + d), nagMinutes: 1440),
      ];

  bool _dueOn(ComeBackItem i, DateTime day) => i.occurrence(day) == day && (_done[i.key] ?? '').compareTo(fmt.isoDate(day)) < 0;
}

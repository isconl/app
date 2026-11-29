/// BI26111595: key dates worked out on the phone, so the calendar, the key-date cards and the hub's reminders are
/// right every day and offline, from the dates list alone (pulse `dates.tsv`: ID, TITLE, DATE, KIND, WHO, RECURS,
/// COLOR). Nothing here reads the server's day counts, which go stale on a phone that has been offline.
library;

import 'dart:ui' show Color;

import '../theme.dart';
import 'fmt.dart' as fmt;

const _monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// One key date with its next occurrence worked out against [today].
class KeyDate {
  KeyDate._(this.raw, this.id, this.title, this.kind, this.origin, this.yearKnown, this.recurs, this.next, this.daysAway,
      this.daysSince, this.what);

  final Map<String, dynamic> raw;
  final String id;
  final String title;

  /// Lowercase kind: birthday, anniversary, deadline, first job, ...
  final String kind;
  final DateTime origin;

  /// False when the year is a placeholder (Sconl, 15 Nov 2026: a birthday's year is never assumed to be 2000).
  final bool yearKnown;
  final bool recurs;

  /// The next day this date matters, today or later.
  final DateTime next;
  final int daysAway;

  /// Days since a past one-off date, else null.
  final int? daysSince;

  /// What happens on [next]: "turns 34", "8 years", "1,000 days", or the title's own day.
  final String what;

  bool get isBirthday => kind == 'birthday';

  /// "15 Nov", or "15 Nov 1992" when the year is real and asked for.
  String dayMonth({bool withYear = false}) =>
      '${origin.day} ${_monthNames[origin.month - 1]}${withYear && yearKnown ? ' ${origin.year}' : ''}';
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// The same month and day in [year]; 29 Feb falls on 28 Feb in a common year.
DateTime _inYear(DateTime origin, int year) {
  if (origin.month == 2 && origin.day == 29) {
    final leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0;
    return DateTime(year, 2, leap ? 29 : 28);
  }
  return DateTime(year, origin.month, origin.day);
}

/// A year written as a stand-in for "unknown": 2000 on a birthday (how undated birthdays were stored), or anything
/// before 1901.
bool placeholderYear(int year, String kind) => year <= 1900 || (kind == 'birthday' && year == 2000);

const _dayMilestones = [100, 365, 500, 1000];

KeyDate? keyDateFrom(Map<String, dynamic> d, DateTime today) {
  final iso = fmt.s(d['DATE']);
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(iso);
  if (m == null) return null;
  final kind = fmt.s(d['KIND']).toLowerCase().trim();
  final origin = DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  final t = _day(today);
  final yearKnown = !placeholderYear(origin.year, kind);
  // Read raw: the store writes '-' for a one-off, and fmt.s reads '-' as empty.
  final r = '${d['RECURS'] ?? ''}'.trim().toLowerCase();
  final recurs = r == 'yearly' || r == 'yes' || r == 'true';
  final title = fmt.s(d['TITLE']);
  DateTime next;
  int? since;
  String what;
  if (recurs || kind == 'birthday' || kind == 'anniversary') {
    next = _inYear(origin, t.year);
    if (next.isBefore(t)) next = _inYear(origin, t.year + 1);
    final years = next.year - origin.year;
    what = !yearKnown || years <= 0
        ? (kind == 'birthday' ? 'birthday' : title)
        : kind == 'birthday'
            ? 'turns $years'
            : '$years year${years == 1 ? '' : 's'}';
  } else if (!origin.isBefore(t)) {
    next = origin;
    what = kind == 'deadline' ? 'due' : 'on the day';
  } else {
    // A past one-off: the next round count of days since it.
    since = t.difference(origin).inDays;
    final target = _dayMilestones.firstWhere((x) => x > since!, orElse: () => ((since! ~/ 1000) + 1) * 1000);
    next = origin.add(Duration(days: target));
    what = '${_thousands(target)} days';
  }
  final away = next.difference(t).inDays;
  return KeyDate._(d, fmt.s(d['ID']), title, kind, origin, yearKnown, recurs, next, away, since, what);
}

String _thousands(int n) => n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// How much a kind matters when picking what to show: a higher weight pulls a date forward. People first.
double kindWeight(String kind) => switch (kind) {
      'birthday' => 1.6,
      'deadline' => 1.5,
      'anniversary' => 1.3,
      _ => 1.0,
    };

/// The relevance score; lower shows first. Today beats everything; then days away, shortened by the kind's weight,
/// so a birthday in 20 days (12.5) comes before a work first in 15 (15). A one-off that has passed counts only toward
/// its next round number of days, at half weight, so it shows when nothing nearer matters.
double relevance(KeyDate k) {
  if (k.daysAway == 0) return -1;
  final base = k.daysAway / kindWeight(k.kind);
  return k.daysSince != null ? base * 2 : base;
}

/// BI26111595: the three key dates to show, most relevant first: one wide card and two side by side. Ties go to the
/// heavier kind, then the title, so the pick is stable from one day to the next.
List<KeyDate> pickKeyDates(List<Map<String, dynamic>> dates, DateTime today, {int count = 3}) {
  final all = [for (final d in dates) ?keyDateFrom(d, today)];
  all.sort((a, b) {
    final r = relevance(a).compareTo(relevance(b));
    if (r != 0) return r;
    final w = kindWeight(b.kind).compareTo(kindWeight(a.kind));
    return w != 0 ? w : a.title.compareTo(b.title);
  });
  return all.take(count).toList();
}

/// Every key date that falls between [from] and [to] (inclusive), as calendar events, so the grids and the day list
/// show them. Each carries `source: keydate` and its kind, for the dot colour.
Map<String, List<Map<String, dynamic>>> keyDateEvents(List<Map<String, dynamic>> dates, DateTime from, DateTime to) {
  final out = <String, List<Map<String, dynamic>>>{};
  final f = _day(from), t = _day(to);
  for (final d in dates) {
    final k = keyDateFrom(d, f);
    if (k == null) continue;
    final days = <DateTime>[];
    if (k.recurs || k.kind == 'birthday' || k.kind == 'anniversary') {
      for (var y = f.year; y <= t.year; y++) {
        final x = _inYear(k.origin, y);
        if (!x.isBefore(f) && !x.isAfter(t)) days.add(x);
      }
    } else if (!k.origin.isBefore(f) && !k.origin.isAfter(t)) {
      days.add(k.origin);
    }
    for (final x in days) {
      final kx = keyDateFrom(d, x)!;
      out.putIfAbsent(fmt.isoDate(x), () => []).add({
        'title': kx.isBirthday ? '${k.title}${kx.what.startsWith('turns') ? ' (${kx.what})' : ''}' : k.title,
        'date': fmt.isoDate(x),
        'source': 'keydate',
        'kind': k.kind,
        'id': k.id,
      });
    }
  }
  return out;
}

/// Birthdays in the next [within] days, soonest first, for the hub's reminders.
List<KeyDate> upcomingBirthdays(List<Map<String, dynamic>> dates, DateTime today, {int within = 14}) {
  final b = [
    for (final d in dates)
      if (keyDateFrom(d, today) case final k? when k.isBirthday && k.daysAway <= within) k
  ];
  b.sort((a, c) => a.daysAway.compareTo(c.daysAway));
  return b;
}

/// "today", "tomorrow", "in 12 days".
String daysAwayWords(int n) => n == 0 ? 'today' : n == 1 ? 'tomorrow' : 'in $n days';

/// The colour each kind wears, on its card, its calendar dot and the day list (ported from the web's kindColor map).
const keyDateKindColors = <String, Color>{
  'birthday': C.violet,
  'anniversary': C.green,
  'graduation': C.green,
  'first graduation': C.green,
  'first job': C.blue,
  'first': C.blue,
  'deadline': C.amber,
};
Color keyDateColor(String kind) => keyDateKindColors[kind.toLowerCase()] ?? C.text3;


/// BI26112918: the next round milestone of days since a date began, when it is near: "1,000 days in 11 days" (or
/// "1,000 days today"). Counts from the original date (a birthday counts days alive), so a recurring date and a one-off
/// both have one. Null when the next milestone is more than [within] days away or the date is still to come.
String? keyDateMilestone(KeyDate k, DateTime today, {int within = 45}) {
  final t = DateTime(today.year, today.month, today.day);
  final o = DateTime(k.origin.year, k.origin.month, k.origin.day);
  final elapsed = DateTime.utc(t.year, t.month, t.day).difference(DateTime.utc(o.year, o.month, o.day)).inDays;
  if (elapsed < 0 || (!k.yearKnown && k.recurs)) return null;
  int next(int e) {
    for (final m in const [100, 200, 300, 500, 1000, 1500, 2000, 2500, 3000, 4000, 5000]) {
      if (m >= e) return m;
    }
    return ((e + 999) ~/ 1000) * 1000;
  }
  final m = next(elapsed);
  final left = m - elapsed;
  if (left > within) return null;
  final ms = m.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return left == 0 ? '$ms days today' : '$ms days in $left ${left == 1 ? 'day' : 'days'}';
}

/// BI26112935: what a key date is, in a sentence or two, for the line under its name. The date's own NOTE wins; the
/// major public dates carry a written description so the card is never bare.
const Map<String, String> keyDateDescriptions = {
  "new year's day": 'The first day of the Gregorian year, a public holiday in Kenya.',
  'good friday': 'The Friday before Easter, marking the crucifixion; a public holiday in Kenya.',
  'easter monday': 'The day after Easter Sunday, a public holiday in Kenya.',
  'labour day': "International Workers' Day, honouring workers and the labour movement.",
  'madaraka day': 'Kenya gained internal self-rule on 1 June 1963, the first step to independence.',
  'eid al-fitr': 'The end of Ramadan, the month of fasting; a public holiday in Kenya.',
  'idd ul-fitr': 'The end of Ramadan, the month of fasting; a public holiday in Kenya.',
  'utamaduni day': "A day for Kenya's many cultures and heritage, once Moi Day.",
  'mashujaa day': "Heroes' Day: honouring those who fought for Kenya's independence.",
  'jamhuri day': 'Kenya became independent on 12 December 1963 and a republic a year later, on the same day.',
  'christmas day': 'The Christian feast of the birth of Jesus, a public holiday.',
  'boxing day': 'The day after Christmas, a public holiday in Kenya.',
  "valentine's day": 'A day for the people you love.',
  "mother's day": 'A day to honour mothers, the second Sunday of May.',
  "father's day": 'A day to honour fathers, the third Sunday of June.',
};

/// The description shown under a key date's name: its NOTE, else the written one for a major date, else empty.
String keyDateDescription(Map<String, dynamic> d) {
  final note = fmt.s(d['NOTE']).trim();
  if (note.isNotEmpty && note != '-') return note;
  return keyDateDescriptions[fmt.s(d['TITLE']).trim().toLowerCase()] ?? '';
}

/// BI26112935 (Sconl, 29 Nov 2026: "when i click the x to stop counting, it should actually stop counting"): the ids
/// stopped on this phone. A stopped date is hidden at once and stays hidden across restarts, even while the server
/// has not yet answered (offline) or still lists it; it is dropped from the set once the server no longer has it.
class StoppedKeyDates {
  StoppedKeyDates(this._read, this._write);
  final Future<String?> Function() _read;
  final Future<void> Function(String) _write;
  final Set<String> ids = {};
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = await _read();
      if (raw != null && raw.isNotEmpty) ids.addAll(raw.split(',').where((x) => x.isNotEmpty));
    } catch (_) {}
  }

  Future<void> stop(String id) async {
    ids.add(id);
    await _write(ids.join(','));
  }

  /// The dates still counted. Ids the server no longer lists are forgotten, so the set never grows without end.
  List<Map<String, dynamic>> visible(List<Map<String, dynamic>> dates) {
    final present = {for (final d in dates) fmt.s(d['ID'])};
    final gone = ids.where((i) => !present.contains(i)).toList();
    if (gone.isNotEmpty) {
      ids.removeAll(gone);
      _write(ids.join(','));
    }
    return [for (final d in dates) if (!ids.contains(fmt.s(d['ID']))) d];
  }
}

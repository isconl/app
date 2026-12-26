/// BI26122576 (Sconl, 25 Dec 2026): "i need a quick accurate way for doing time conversions on the fly".
///
/// The arithmetic behind the converter, on the phone's own zone database: a wall clock time in a city becomes an instant,
/// and an instant a time in every other city, with the offsets of the day chosen. A time that a clock change skips has no
/// instant and one it repeats has two; both are said, never guessed. [readTime] turns "3pm Dubai" or "14:00 GMT Tuesday"
/// into the readings it could have, so a phrase with more than one meaning is asked about.
library;

import 'package:timezone/timezone.dart' as tz;

import 'world_clock.dart';

/// Places people name that are not on the world clock.
WorldCity _place(String id, String city, String country, String zone, String std, String summer) =>
    WorldCity(id: id, city: city, country: country, zone: zone, std: std, summer: summer, about: '', group: 'convert');

final gmtPlace = _place('gmt', 'GMT', 'GMT', 'Europe/London', 'GMT', 'GMT');
final convertPlaces = <WorldCity>[
  homeCity,
  ...worldCities,
  _place('london', 'London', 'United Kingdom', 'Europe/London', 'GMT', 'BST'),
  _place('newyork', 'New York', 'United States', 'America/New_York', 'EST', 'EDT'),
  _place('chicago', 'Chicago', 'United States', 'America/Chicago', 'CST', 'CDT'),
  _place('losangeles', 'Los Angeles', 'United States', 'America/Los_Angeles', 'PST', 'PDT'),
  _place('halifax', 'Halifax', 'Canada', 'America/Halifax', 'AST', 'ADT'),
  _place('mumbai', 'Mumbai', 'India', 'Asia/Kolkata', 'IST', 'IST'),
  _place('telaviv', 'Tel Aviv', 'Israel', 'Asia/Jerusalem', 'IST', 'IDT'),
  _place('dublin', 'Dublin', 'Ireland', 'Europe/Dublin', 'GMT', 'IST'),
  _place('dhaka', 'Dhaka', 'Bangladesh', 'Asia/Dhaka', 'BST', 'BST'),
  _place('shanghai', 'Shanghai', 'China', 'Asia/Shanghai', 'CST', 'CST'),
  _place('singapore', 'Singapore', 'Singapore', 'Asia/Singapore', 'SGT', 'SGT'),
  _place('sydney', 'Sydney', 'Australia', 'Australia/Sydney', 'AEST', 'AEDT'),
  gmtPlace,
];

WorldCity placeOf(String id) => convertPlaces.firstWhere((c) => c.id == id);

/// The city's wall clock at an instant (a UTC-flagged DateTime whose fields read as local), its offset and zone name.
({DateTime wall, Duration offset, String zone}) wallAt(WorldCity c, DateTime instant) {
  final u = instant.toUtc();
  if (c.id == 'gmt') return (wall: u, offset: Duration.zero, zone: 'GMT');
  ensureWorldClockZones();
  final t = tz.TZDateTime.from(u, tz.getLocation(c.zone));
  // Dublin's data calls winter the exception; the offset itself says which name applies there.
  final summer = c.id == 'dublin' ? t.timeZoneOffset > Duration.zero : t.timeZone.isDst;
  return (wall: u.add(t.timeZoneOffset), offset: t.timeZoneOffset, zone: summer ? c.summer : c.std);
}

/// Every instant at which [c]'s clocks read [wall]: one on nearly every day, none in the hour a change skips, two in the
/// hour it repeats (earliest first).
List<DateTime> instantsOf(WorldCity c, DateTime wall) {
  final w = DateTime.utc(wall.year, wall.month, wall.day, wall.hour, wall.minute);
  final offsets = {for (final d in const [-1, 1]) wallAt(c, w.add(Duration(days: d))).offset};
  final out = [
    for (final o in offsets)
      if (wallAt(c, w.subtract(o)).wall == w) w.subtract(o),
  ];
  return out..sort();
}

/// Why a time has no instant, in words: the clocks jump over it.
String skippedLine(WorldCity c, DateTime wall) {
  final w = DateTime.utc(wall.year, wall.month, wall.day, wall.hour, wall.minute);
  final before = wallAt(c, w.subtract(const Duration(days: 1))).offset, after = wallAt(c, w.add(const Duration(days: 1))).offset;
  // The change happens where the old offset stops applying: walk back in the old offset to the last minute that exists.
  var t = w.subtract(before);
  while (wallAt(c, t).offset == after) {
    t = t.subtract(const Duration(minutes: 1));
  }
  final from = wallAt(c, t).wall.add(const Duration(minutes: 1)), to = wallAt(c, t.add(const Duration(minutes: 1))).wall;
  return '${clock12(w)} does not exist in ${c.city} on ${dayLine(w)}: the clocks go from ${clock12(from)} straight to ${clock12(to)}.';
}

const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "2:05 pm".
String clock12(DateTime t) => '${t.hour % 12 == 0 ? 12 : t.hour % 12}:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'am' : 'pm'}';

/// "Wed 6 Jan".
String dayLine(DateTime d) => '${_wd[d.weekday - 1]} ${d.day} ${_mo[d.month - 1]}';

int _dayGap(DateTime a, DateTime b) => DateTime.utc(a.year, a.month, a.day).difference(DateTime.utc(b.year, b.month, b.day)).inDays;

/// Empty on the same day as [from]; else "tomorrow, Wed 6 Jan", or "the next day, …" when [from] is not [today].
String dayWord(DateTime wall, DateTime from, DateTime today) {
  final gap = _dayGap(wall, from);
  if (gap == 0) return '';
  final word = switch (_dayGap(wall, today)) {
    0 => 'today',
    1 => 'tomorrow',
    -1 => 'yesterday',
    _ => gap > 0 ? 'the next day' : 'the day before',
  };
  return '$word, ${dayLine(wall)}';
}

enum PartOfDay {
  working('working hours'),
  weekend('weekend'),
  early('early morning'),
  evening('evening'),
  night('night');

  const PartOfDay(this.word);
  final String word;
}

/// Friday and Saturday are the weekend in these.
const _friSat = {'cairo', 'kuwait', 'doha', 'riyadh', 'telaviv', 'dhaka'};

PartOfDay partOfDay(WorldCity c, DateTime wall) {
  final h = wall.hour;
  if (h < 6 || h >= 22) return PartOfDay.night;
  if (h < 9) return PartOfDay.early;
  if (h >= 17) return PartOfDay.evening;
  final off = _friSat.contains(c.id) ? const {DateTime.friday, DateTime.saturday} : const {DateTime.saturday, DateTime.sunday};
  return off.contains(wall.weekday) ? PartOfDay.weekend : PartOfDay.working;
}

/// One plain line for a message: "Tue 5 Jan, 2:00 pm Nairobi / 3:00 pm Dubai / 1:00 pm Sofia". A place on another day
/// carries it: "1:00 am Dubai (Wed 6 Jan)".
String copyLine(DateTime instant, List<WorldCity> cities) {
  final first = wallAt(cities.first, instant).wall;
  return '${dayLine(first)}, ${[
    for (final c in cities)
      if (wallAt(c, instant).wall case final w) '${clock12(w)} ${c.city}${_dayGap(w, first) == 0 ? '' : ' (${dayLine(w)})'}',
  ].join(' / ')}';
}

/// One way a phrase can be read.
class TimeReading {
  const TimeReading(this.place, this.wall, {this.note = '', this.sayYear = false});
  final bool sayYear;
  final WorldCity place;
  final DateTime wall;

  /// Something he should know, such as a zone name that does not apply on that day.
  final String note;
  String get label => '${clock12(wall)} ${place.city}, ${dayLine(wall)}${sayYear ? ' ${wall.year}' : ''}';
}

/// [readings] has one entry when the phrase is clear, several when it must be asked, none when [problem] says why.
class ReadResult {
  const ReadResult(this.readings, [this.problem = '']);
  final List<TimeReading> readings;
  final String problem;
}

const _names = <String, List<String>>{
  'emirates': ['dubai'], 'abu dhabi': ['dubai'], 'uae': ['dubai'], 'turkey': ['istanbul'], 'johburg': ['johannesburg'], 'joburg': ['johannesburg'],
  'kuwait': ['kuwait'], 'saudi': ['riyadh'], 'uk': ['london'], 'new york': ['newyork'], 'ny': ['newyork'], 'nyc': ['newyork'], 'la': ['losangeles'],
  'delhi': ['mumbai'], 'beijing': ['shanghai'], 'usa': ['newyork', 'chicago', 'losangeles'], 'us': ['newyork', 'chicago', 'losangeles'],
  'united states': ['newyork', 'chicago', 'losangeles'],
  // Zone names. One that several places use is asked about.
  'gmt': ['gmt'], 'utc': ['gmt'], 'z': ['gmt'], 'eat': ['nairobi'], 'gst': ['dubai'], 'sast': ['johannesburg'], 'trt': ['istanbul'],
  'eet': ['bucharest'], 'eest': ['bucharest'], 'cet': ['paris'], 'cest': ['paris'], 'ast': ['riyadh', 'halifax'], 'est': ['newyork', 'sydney'],
  'edt': ['newyork'], 'et': ['newyork'], 'cst': ['chicago', 'shanghai'], 'cdt': ['chicago'], 'pst': ['losangeles'], 'pdt': ['losangeles'], 'pt': ['losangeles'],
  'ist': ['mumbai', 'telaviv', 'dublin'], 'bst': ['london', 'dhaka'], 'aest': ['sydney'], 'aedt': ['sydney'], 'sgt': ['singapore'],
};
const _zoneNames = {'eat', 'gst', 'sast', 'trt', 'eet', 'eest', 'cet', 'cest', 'ast', 'est', 'edt', 'cst', 'cdt', 'pst', 'pdt', 'ist', 'bst', 'aest', 'aedt', 'sgt'};
const _weekdayNames = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
final _filler = RegExp(r"^(at|on|in|the|time|local|o'clock|oclock|hrs|hours|h|this|by|from|of)$");

/// Reads a time in words. [here] is the place meant when none is named; [now] is the present instant.
ReadResult readTime(String text, {required WorldCity here, required DateTime now}) {
  var s = ' ${text.toLowerCase().replaceAllMapped(RegExp(r'\b([ap])\.\s?m\b\.?'), (m) => '${m[1]}m').replaceAll(RegExp(r'[,;()@]'), ' ')} ';
  if (s.trim().isEmpty) return const ReadResult([]);
  RegExpMatch? take(RegExp r) {
    final m = r.firstMatch(s);
    if (m != null) s = s.replaceRange(m.start, m.end, ' ');
    return m;
  }

  // The place, longest name first, so "new york" is not read as something shorter.
  final names = <String, List<String>>{
    for (final c in convertPlaces) ...{c.country.toLowerCase(): [c.id], c.city.toLowerCase(): [c.id]},
    'türkiye': ['istanbul'],
    ..._names,
  };
  List<String>? ids;
  var said = '';
  for (final n in names.keys.toList()..sort((a, b) => b.length.compareTo(a.length))) {
    final r = RegExp('(?<![a-zü])${RegExp.escape(n)}(?![a-zü])');
    if (!r.hasMatch(s)) continue;
    if (ids != null) {
      // "Dubai GST" names one place twice; "Dubai Sofia" names two.
      final both = names[n]!.where(ids.contains).toList();
      if (both.isEmpty) return ReadResult(const [], 'That names two places. Which one is the time in?');
      ids = both;
    } else {
      ids = names[n];
    }
    if (_zoneNames.contains(n)) said = n;
    s = s.replaceFirst(r, ' ');
  }
  final places = [for (final id in ids ?? [here.id]) placeOf(id)];

  // The day. Each entry gives a date for a place's own today.
  List<DateTime> Function(DateTime today) days = (t) => [t];
  final iso = take(RegExp(r'(?<!\d)(\d{4})-(\d{1,2})-(\d{1,2})(?!\d)'));
  final slash = iso == null ? take(RegExp(r'(?<!\d)(\d{1,2})/(\d{1,2})(?:/(\d{4}|\d{2}))?(?!\d)')) : null;
  const month = r'(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?';
  final dm = take(RegExp('(?<![\\d:])(\\d{1,2})(?:st|nd|rd|th)?\\s+$month(?:\\s+(20\\d{2}))?(?![\\d:])'));
  final md = dm == null ? take(RegExp('(?<![a-z])$month\\s+(\\d{1,2})(?:st|nd|rd|th)?(?![\\d:]|\\s*[ap]m)(?:\\s+(20\\d{2})(?!\\d))?')) : null;
  final weekday = take(RegExp(r'(?<![a-z])(next\s+)?(mon|tue|wed|thu|fri|sat|sun)(?:day|sday|nesday|rsday|urday|s|rs|r)?(?![a-z])'));
  final rel = take(RegExp(r'(?<![a-z])(today|tonight|tomorrow|tmrw|yesterday)(?![a-z])'));
  DateTime? date(int y, int m, int d) {
    final v = DateTime.utc(y, m, d);
    return v.month == m && v.day == d ? v : null;
  }

  // A date without a year is the next one to come.
  DateTime? coming(DateTime today, int m, int d) {
    for (var y = today.year; y < today.year + 5; y++) {
      final v = date(y, m, d);
      if (v != null && !v.isBefore(today)) return v;
    }
    return null;
  }

  int n(RegExpMatch m, int g) => int.parse(m[g]!);
  if (iso != null) {
    days = (_) => [?date(n(iso, 1), n(iso, 2), n(iso, 3))];
  } else if (slash != null) {
    final a = n(slash, 1), b = n(slash, 2);
    final y = slash[3] == null ? null : (n(slash, 3) < 100 ? 2000 + n(slash, 3) : n(slash, 3));
    // 5/1 is 5 January here and May 1 to an American, so both are offered.
    days = (t) => {
          if (b <= 12 && b > 0) y == null ? coming(t, b, a) : date(y, b, a),
          if (a <= 12 && a > 0) y == null ? coming(t, a, b) : date(y, a, b),
        }.nonNulls.toList();
  } else if (dm != null || md != null) {
    final m = 1 + _mo.indexWhere((x) => x.toLowerCase() == (dm != null ? dm[2] : md![1]));
    final d = dm != null ? n(dm, 1) : n(md!, 2);
    final y = dm != null ? dm[3] : md![3];
    days = (t) => [?(y == null ? coming(t, m, d) : date(int.parse(y), m, d))];
  } else if (weekday != null) {
    final want = 1 + _weekdayNames.indexOf(weekday[2]!);
    days = (t) {
      final first = DateTime.utc(t.year, t.month, t.day + (want - t.weekday) % 7);
      final week = DateTime.utc(first.year, first.month, first.day + 7);
      // "Next Tuesday" is the coming one to some and the week after to others; a day named on that same day is unclear too.
      return weekday[1] != null || first == t ? [first, week] : [first];
    };
  } else if (rel != null) {
    final by = switch (rel[1]) { 'tomorrow' || 'tmrw' => 1, 'yesterday' => -1, _ => 0 };
    days = (t) => [DateTime.utc(t.year, t.month, t.day + by)];
  }

  // The time.
  List<(int, int)> times;
  final word = take(RegExp(r'(?<![a-z])(noon|midday|midnight)(?![a-z])'));
  if (word != null) {
    // Midnight ends one day and starts the next, so the date alone does not settle it.
    if (word[1] == 'midnight') {
      final base = days;
      if (iso != null || slash != null || dm != null || md != null || weekday != null || rel != null) {
        days = (t) => [for (final d in base(t)) ...[d, DateTime.utc(d.year, d.month, d.day + 1)]];
      } else {
        days = (t) => [DateTime.utc(t.year, t.month, t.day + 1)];
      }
      times = [(0, 0)];
    } else {
      times = [(12, 0)];
    }
  } else {
    final t = take(RegExp(r'(?<!\d)(\d{1,2})(?:\s*[:.h]\s*(\d{2}))?\s*(am|pm)?(?![\da-z])')) ??
        take(RegExp(r'(?<!\d)(\d{2})(\d{2})()(?!\d)'));
    if (t == null) return const ReadResult([], 'No time in that yet. Try "3pm Dubai".');
    final h = n(t, 1), m = t[2] == null || t[2]!.isEmpty ? 0 : n(t, 2);
    final half = t[3] ?? '';
    if (m > 59 || h > 24 || (h == 24 && m > 0) || (half.isNotEmpty && (h > 12 || h == 0))) return ReadResult(const [], '"${t[0]!.trim()}" is not a time.');
    if (half.isNotEmpty) {
      times = [(h % 12 + (half == 'pm' ? 12 : 0), m)];
    } else if (h == 24) {
      return const ReadResult([], '24:00 ends one day and starts the next. Type 00:00 with the day you mean.');
    } else if (h == 0 || h > 12 || (t[1]!.length == 2 && h < 10) || t[0]!.trim().length == 4 && t[2] != null && !t[0]!.contains(RegExp(r'[:.h]'))) {
      times = [(h, m)];
    } else if (rel?[1] == 'tonight') {
      times = [(h % 12 + 12, m)];
    } else {
      times = [(h % 12, m), (h % 12 + 12, m)]; // "3" or "3:00": morning or afternoon
    }
  }
  final left = [for (final w in s.split(RegExp(r'\s+'))) if (w.isNotEmpty && !_filler.hasMatch(w) && RegExp('[a-zü0-9]').hasMatch(w)) w];
  if (left.isNotEmpty) return ReadResult(const [], 'Not sure what "${left.join(' ')}" means here.');

  final out = <TimeReading>[];
  for (final p in places) {
    final t = wallAt(p, now).wall;
    for (final d in days(DateTime.utc(t.year, t.month, t.day))) {
      for (final (h, m) in times) {
        final wall = DateTime.utc(d.year, d.month, d.day, h, m);
        final at = instantsOf(p, wall);
        final zone = at.isEmpty ? '' : wallAt(p, at.first).zone;
        final off = said.isNotEmpty && zone.isNotEmpty && at.length == 1 && zone.toLowerCase() != said && p.id != 'sydney';
        out.add(TimeReading(p, wall, sayYear: wall.year > t.year + 1 || (wall.year != t.year && wall.difference(t).inDays.abs() > 60), note: off ? '${p.city} is on $zone that day, not ${said.toUpperCase()}. This uses $zone.' : ''));
      }
    }
  }
  if (out.isEmpty) return const ReadResult([], 'That date does not exist.');
  return ReadResult(out);
}

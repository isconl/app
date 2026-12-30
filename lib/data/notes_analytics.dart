/// BI26121520 (Sconl, 15 Dec 2026): "i need analytics on the notes in the ispark overview so that i am sure everytime
/// with the notes count everyday and over any period, even the word counts, every analytics that can be charted or
/// plotted to be done, design this aesthetically."
///
/// Pure numbers over note pages (one page = one note entry), so the whole thing is tested without a phone. The view
/// (lib/ui/widgets/notes_analytics.dart) only draws what this computes.
library;

import 'dart:math' as math;

/// One note page, flattened from a note file: when it was written, where, how long, and its distilled state.
class NotePoint {
  const NotePoint({
    required this.id,
    required this.at,
    required this.words,
    required this.space,
    this.course = '',
    this.courseTitle = '',
    this.distilled = '',
    this.writeMs = 0,
    this.preview = '',
  });

  final String id;
  final DateTime at;
  final int words;

  /// The app space the note was taken in ("iSpark" for a module, else "Rhythm", "Hub", ...).
  final String space;

  /// For module notes, the course key and its readable title.
  final String course, courseTitle;

  /// acted, filed, read, dropped, or empty when not yet distilled.
  final String distilled;

  /// Active writing time in milliseconds, kept by NoteTime while typing (0 for notes written before it existed).
  final int writeMs;

  final String preview;
}

/// A period to read the numbers over: the [days] ending today, or a custom [from]..[to].
class NotesPeriod {
  const NotesPeriod(this.label, {this.days, this.from, this.to});
  final String label;
  final int? days;
  final DateTime? from, to;

  static const presets = [
    NotesPeriod('7 days', days: 7),
    NotesPeriod('28 days', days: 28),
    NotesPeriod('90 days', days: 90),
    NotesPeriod('Year', days: 365),
    NotesPeriod('All', days: 0),
  ];

  /// The first and last day (inclusive, local midnight) this period covers for [now] and the earliest note [first].
  (DateTime, DateTime) range(DateTime now, DateTime? first) {
    final today = DateTime(now.year, now.month, now.day);
    if (from != null && to != null) {
      return (DateTime(from!.year, from!.month, from!.day), DateTime(to!.year, to!.month, to!.day));
    }
    if (days == null || days == 0) {
      final f = first == null ? today : DateTime(first.year, first.month, first.day);
      return (f.isAfter(today) ? today : f, today);
    }
    return (today.subtract(Duration(days: days! - 1)), today);
  }
}

class NotesStats {
  NotesStats._();

  late DateTime start, end;
  int notes = 0, words = 0, writeMs = 0;
  int prevNotes = 0, prevWords = 0;

  /// One value per day from [start] to [end].
  final List<int> notesByDay = [], wordsByDay = [], writeMsByDay = [];
  final Map<String, int> notesBySpace = {}, wordsBySpace = {};

  /// course key -> (title, notes)
  final Map<String, (String, int)> notesByCourse = {};

  /// [weekday 0..6 Monday first][hour 0..23]
  final List<List<int>> hourByWeekday = List.generate(7, (_) => List.filled(24, 0));
  final Map<String, int> distilled = {};
  int pending = 0;
  int currentStreak = 0, longestStreak = 0, activeDays = 0;
  int longestNoteWords = 0;
  int? peakHour;
  DateTime? busiestDay;
  int busiestDayNotes = 0;

  int get days => notesByDay.length;
  double get avgWords => notes == 0 ? 0 : words / notes;
  double get notesPerDay => days == 0 ? 0 : notes / days;
  double get writeMinutes => writeMs / 60000;

  /// Change against the period of the same length just before, as a fraction; null when there is nothing to compare.
  static double? change(int now, int before) => before == 0 ? null : (now - before) / before;

  DateTime dayAt(int i) => DateTime(start.year, start.month, start.day + i);

  /// The pages written on day [i], newest first.
  List<NotePoint> pagesOn(Iterable<NotePoint> all, int i) {
    final d = dayAt(i);
    return all.where((p) {
      final l = p.at.toLocal();
      return l.year == d.year && l.month == d.month && l.day == d.day;
    }).toList()
      ..sort((a, b) => b.at.compareTo(a.at));
  }

  static NotesStats compute(List<NotePoint> all, NotesPeriod period, {required DateTime now}) {
    final s = NotesStats._();
    DateTime? first;
    for (final p in all) {
      final l = p.at.toLocal();
      if (first == null || l.isBefore(first)) first = l;
    }
    final (from, to) = period.range(now, first);
    s.start = from;
    s.end = to;
    final n = to.difference(from).inDays + 1;
    s.notesByDay.addAll(List.filled(n, 0));
    s.wordsByDay.addAll(List.filled(n, 0));
    s.writeMsByDay.addAll(List.filled(n, 0));
    final prevFrom = from.subtract(Duration(days: n));
    final endExclusive = to.add(const Duration(days: 1));

    for (final p in all) {
      final l = p.at.toLocal();
      final day = DateTime(l.year, l.month, l.day);
      if (!day.isBefore(prevFrom) && day.isBefore(from)) {
        s.prevNotes++;
        s.prevWords += p.words;
      }
      if (day.isBefore(from) || !day.isBefore(endExclusive)) continue;
      final i = day.difference(from).inDays;
      if (i < 0 || i >= n) continue;
      s.notes++;
      s.words += p.words;
      s.writeMs += p.writeMs;
      s.notesByDay[i]++;
      s.wordsByDay[i] += p.words;
      s.writeMsByDay[i] += p.writeMs;
      s.notesBySpace[p.space] = (s.notesBySpace[p.space] ?? 0) + 1;
      s.wordsBySpace[p.space] = (s.wordsBySpace[p.space] ?? 0) + p.words;
      if (p.course.isNotEmpty) {
        final prev = s.notesByCourse[p.course];
        s.notesByCourse[p.course] = (p.courseTitle.isNotEmpty ? p.courseTitle : (prev?.$1 ?? p.course), (prev?.$2 ?? 0) + 1);
      }
      s.hourByWeekday[l.weekday - 1][l.hour]++;
      if (p.distilled.isEmpty) {
        s.pending++;
      } else {
        s.distilled[p.distilled] = (s.distilled[p.distilled] ?? 0) + 1;
      }
      s.longestNoteWords = math.max(s.longestNoteWords, p.words);
    }

    // Peak hour, busiest day, streaks (a streak still counts if today has no note yet but yesterday did).
    final byHour = List.filled(24, 0);
    for (final r in s.hourByWeekday) {
      for (var h = 0; h < 24; h++) {
        byHour[h] += r[h];
      }
    }
    var best = 0;
    for (var h = 0; h < 24; h++) {
      if (byHour[h] > best) {
        best = byHour[h];
        s.peakHour = h;
      }
    }
    var run = 0;
    for (var i = 0; i < n; i++) {
      final c = s.notesByDay[i];
      if (c > 0) {
        s.activeDays++;
        run++;
        s.longestStreak = math.max(s.longestStreak, run);
      } else {
        run = 0;
      }
      if (c > s.busiestDayNotes) {
        s.busiestDayNotes = c;
        s.busiestDay = s.dayAt(i);
      }
    }
    var k = n - 1;
    if (k >= 0 && s.notesByDay[k] == 0) k--;
    while (k >= 0 && s.notesByDay[k] > 0) {
      s.currentStreak++;
      k--;
    }
    return s;
  }

  /// Buckets daily values into at most [maxBars] bars (sums), so a year or "All" still reads on a phone.
  /// Returns (values, days per bar).
  static (List<int>, int) bucket(List<int> daily, {int maxBars = 31}) {
    if (daily.length <= maxBars) return (List.of(daily), 1);
    final per = (daily.length / maxBars).ceil();
    final out = <int>[];
    for (var i = 0; i < daily.length; i += per) {
      var sum = 0;
      for (var j = i; j < math.min(i + per, daily.length); j++) {
        sum += daily[j];
      }
      out.add(sum);
    }
    return (out, per);
  }
}

import '../data/note_entries.dart' show noteLongDate;
import 'equicycle.dart';

/// BI26121103: how the notes list scales to thousands of notes. The last [recentDays] days show day by day, open,
/// as the list always did. Anything older folds into closed folders: one per week while still inside the current
/// Equicycle cycle, one per cycle for earlier cycles of the current Equicycle year, and one per year before that.
/// Cycles come from the app's Equicycle year tables ([eq2Position]); without a table (first start offline) the
/// fold falls back to calendar months and years, so nothing is ever lost from the list.
enum NoteFold { day, week, cycle, year }

class NoteGroup<T> {
  NoteGroup(this.key, this.fold, this.label, this.first, this.last);
  final String key;
  final NoteFold fold;
  final String label;
  final DateTime first;
  DateTime last;
  final items = <T>[];

  /// Only days start open; folders open on a tap.
  bool get startsOpen => fold == NoteFold.day;

  /// The folder's span, oldest day to newest, under its label.
  String get range {
    final a = noteLongDate(first), b = noteLongDate(last);
    return a == b ? a : '$b to $a';
  }
}

DateTime _day(DateTime t) {
  final l = t.toLocal();
  return DateTime(l.year, l.month, l.day);
}

DateTime _monday(DateTime d) => DateTime(d.year, d.month, d.day - (d.weekday - 1));

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// Groups [items] (newest first) by [at]. Items with no date land in one "Earlier" year-level folder at the end.
List<NoteGroup<T>> groupNotes<T>(
  List<T> items,
  DateTime? Function(T) at, {
  required DateTime now,
  Iterable<EqYear> years = const [],
  int recentDays = 7,
}) {
  final today = _day(now);
  final recentFrom = DateTime(today.year, today.month, today.day - (recentDays - 1));
  final nowPos = eq2Position(today, years);
  final groups = <String, NoteGroup<T>>{};
  final order = <String>[];

  void put(String key, NoteFold fold, String label, DateTime d, T item) {
    final g = groups.putIfAbsent(key, () {
      order.add(key);
      return NoteGroup<T>(key, fold, label, d, d);
    });
    // Items arrive newest first, so `first` is the newest day and `last` tracks the oldest.
    if (d.isBefore(g.last)) g.last = d;
    g.items.add(item);
  }

  for (final item in items) {
    final t = at(item);
    if (t == null) {
      put('earlier', NoteFold.year, 'Earlier', DateTime(1970), item);
      continue;
    }
    final d = _day(t);
    if (!d.isBefore(recentFrom)) {
      put('d:${d.toIso8601String()}', NoteFold.day, noteLongDate(d), d, item);
      continue;
    }
    final pos = eq2Position(d, years);
    if (nowPos != null && pos != null) {
      if (pos.year == nowPos.year && pos.cycle == nowPos.cycle) {
        final m = _monday(d);
        put('w:${m.toIso8601String()}', NoteFold.week, 'Week of ${noteLongDate(m)}', d, item);
      } else if (pos.year == nowPos.year) {
        put('c:${pos.cycleKey}', NoteFold.cycle, 'Cycle ${pos.cycle}${pos.stillweek ? ' · Stillweek' : ''}', d, item);
      } else {
        put('y:${pos.year}', NoteFold.year, 'Equicycle year ${pos.year}', d, item);
      }
      continue;
    }
    // No Equicycle table covers this day: weeks this month, then months this year, then years.
    if (d.year == today.year && d.month == today.month) {
      final m = _monday(d);
      put('w:${m.toIso8601String()}', NoteFold.week, 'Week of ${noteLongDate(m)}', d, item);
    } else if (d.year == today.year) {
      put('m:${d.year}-${d.month}', NoteFold.cycle, '${_monthNames[d.month - 1]} ${d.year}', d, item);
    } else {
      put('y:${d.year}', NoteFold.year, '${d.year}', d, item);
    }
  }
  return [for (final k in order) groups[k]!];
}

/// BI26121102 (Sconl, 11 Dec 2026: Rhythm must "actually help me build, monitor and stay consistent with good habits"):
/// the habit model, the evidence that marks a habit done on its own, the reminder plan and the analytics. Pure (no
/// clock, no plugin, no widget), so all of it is tested on its own.
///
/// A habit is still the map pulse stores at /api/personal/rhythm; pulse keeps every field it is sent, so the new ones
/// below travel to the second phone with the rest:
///   source   manual | wake | sleep | study | steps | focus (how it is judged; manual is ticked by hand)
///   target   wake: latest minute of the day to be up (300 is 05:00); sleep, study, focus: minutes; steps: steps
///   days     weekdays it is due, 1 Monday to 7 Sunday; empty means every day
///   remind   times of day it asks, "HH:MM"
///   why      one line shown in the reminder
///   archived true hides it from today without losing its history
library;

import '../util/fmt.dart' as fmt;
import 'notify_plans.dart' show PlannedNotice;

enum HabitSource {
  manual('Ticked by hand'),
  wake('Wake time from the watch'),
  sleep('Sleep from the watch'),
  study('Reading time in iSpark'),
  steps('Steps from the watch'),
  focus('Focus sessions');

  const HabitSource(this.label);
  final String label;

  static HabitSource of(Object? v) => HabitSource.values.firstWhere((s) => s.name == '$v', orElse: () => HabitSource.manual);
}

/// The four habits pulse derives itself from commits, lessons, journal entries and finished tasks.
const serverDerivedHabits = {'h-gh', 'h-learn', 'h-journal', 'h-tasks'};

HabitSource habitSource(Map<String, dynamic> h) => HabitSource.of(h['source']);
int habitTarget(Map<String, dynamic> h) => fmt.i(h['target']);
bool habitArchived(Map<String, dynamic> h) => fmt.b(h['archived']);
List<int> habitDays(Map<String, dynamic> h) => [for (final d in (h['days'] is List ? h['days'] as List : const [])) fmt.i(d)]
    .where((d) => d >= 1 && d <= 7)
    .toList();
List<String> habitReminders(Map<String, dynamic> h) =>
    [for (final r in (h['remind'] is List ? h['remind'] as List : const [])) '$r'].where((r) => parseHm(r) != null).toList();

/// Minute of the day for "HH:MM", or null.
int? parseHm(String s) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(s.trim());
  if (m == null) return null;
  final h = int.parse(m.group(1)!), mi = int.parse(m.group(2)!);
  if (h > 23 || mi > 59) return null;
  return h * 60 + mi;
}

String hm(int minuteOfDay) {
  final m = ((minuteOfDay % 1440) + 1440) % 1440;
  return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
}

DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

/// True when [h] is due on [day] (not archived, and the weekday is in its days, or it has none).
bool dueOn(Map<String, dynamic> h, DateTime day) {
  if (habitArchived(h)) return false;
  final days = habitDays(h);
  return days.isEmpty || days.contains(day.weekday);
}

bool loggedOn(Map<String, dynamic> logs, String id, DateTime day) => fmt.b(fmt.m(logs[fmt.isoDate(day)])[id]);

/// BI26121320: answered either way for [day]: kept (true) or marked Missed (false). A missed habit stops nudging.
bool answeredOn(Map<String, dynamic> logs, String id, DateTime day) => fmt.m(logs[fmt.isoDate(day)]).containsKey(id);

/// BI26121320: marked Missed for [day] (the notification's Missed button, or by hand).
bool missedOn(Map<String, dynamic> logs, String id, DateTime day) {
  final v = fmt.m(logs[fmt.isoDate(day)])[id];
  return v == false;
}

/// What the phone knows about one day, for judging the habits that are not ticked by hand.
class DayEvidence {
  const DayEvidence({this.wakeMin, this.sleepMin, this.studySecs = 0, this.steps, this.focusSecs = 0});
  final int? wakeMin;
  final int? sleepMin;
  final int studySecs;
  final int? steps;
  final int focusSecs;
}

/// Gauge and timer keys read from the analytics day record.
class EvidenceKeys {
  static const wake = 'g:wake_min';
  static const sleep = 'g:sleep_min';
  static const steps = 'g:steps';
  static const focus = 'focus';
  static const studyPrefix = 'st:';
}

/// Whether the evidence says [h] was done: true, false, or null when there is no evidence to judge by.
bool? judged(Map<String, dynamic> h, DayEvidence e) {
  final t = habitTarget(h);
  switch (habitSource(h)) {
    case HabitSource.manual:
      return null;
    case HabitSource.wake:
      return e.wakeMin == null ? null : e.wakeMin! <= (t > 0 ? t : 300);
    case HabitSource.sleep:
      return e.sleepMin == null ? null : e.sleepMin! >= (t > 0 ? t : 420);
    case HabitSource.study:
      return e.studySecs >= (t > 0 ? t : 30) * 60 ? true : null;
    case HabitSource.steps:
      return e.steps == null ? null : e.steps! >= (t > 0 ? t : 6000);
    case HabitSource.focus:
      return e.focusSecs >= (t > 0 ? t : 90) * 60 ? true : null;
  }
}

/// How far along [h] is today, as a short line ("18 of 30 min"), or null for a habit ticked by hand.
String? progressLine(Map<String, dynamic> h, DayEvidence e) {
  final t = habitTarget(h);
  switch (habitSource(h)) {
    case HabitSource.manual:
      return null;
    case HabitSource.wake:
      return e.wakeMin == null ? 'waiting for the watch' : 'up at ${hm(e.wakeMin!)}, aim ${hm(t > 0 ? t : 300)}';
    case HabitSource.sleep:
      return e.sleepMin == null ? 'waiting for the watch' : '${_hours(e.sleepMin!)} of ${_hours(t > 0 ? t : 420)}';
    case HabitSource.study:
      return '${e.studySecs ~/ 60} of ${t > 0 ? t : 30} min read';
    case HabitSource.steps:
      return e.steps == null ? 'waiting for the watch' : '${e.steps} of ${t > 0 ? t : 6000} steps';
    case HabitSource.focus:
      return '${e.focusSecs ~/ 60} of ${t > 0 ? t : 90} min focused';
  }
}

String _hours(int min) => '${min ~/ 60}h ${(min % 60).toString().padLeft(2, '0')}m';

/// Habits that fit Sconl, offered once on the Habits tab; each is added only if no habit of the same id exists.
/// The times are deliberate: the night nudge protects the morning, the reading one lands after dinner, the
/// afternoon one meets the energy dip, and Monday and Friday frame the week the way Compass does.
List<Map<String, dynamic>> suggestedHabits() => [
      {
        'id': 'h-wake5', 'title': 'Up at 5:00', 'source': 'wake', 'target': 300, 'remind': ['21:30', '05:10'],
        'why': 'Lights out by 22:00 keeps 5:00 easy.', 'minimumVersion': 'feet on the floor by 5:15',
      },
      {
        'id': 'h-sleep7', 'title': 'Sleep 7 hours', 'source': 'sleep', 'target': 420, 'remind': <String>[],
        'why': 'Seven hours is the floor that keeps the day sharp.',
      },
      {
        'id': 'h-read', 'title': 'Read 30 minutes', 'source': 'study', 'target': 30, 'remind': ['20:30'],
        'why': 'One module tonight keeps the streak alive.', 'minimumVersion': 'one section',
      },
      {
        'id': 'h-deep', 'title': 'Deep work 90 minutes', 'source': 'focus', 'target': 90, 'days': [1, 2, 3, 4, 5],
        'remind': ['09:30'], 'why': 'Start a focus session on the one thing that moves the week.',
      },
      {
        'id': 'h-move', 'title': 'Move: 6,000 steps', 'source': 'steps', 'target': 6000, 'remind': ['17:30'],
        'why': 'A walk before evening resets the body and the head.',
      },
      {
        'id': 'h-nodrinks', 'title': 'No energy drinks', 'source': 'manual', 'remind': ['15:00'],
        'why': 'The afternoon dip passes with water and a short walk.',
      },
      {
        'id': 'h-plan-week', 'title': 'Plan the week', 'source': 'manual', 'days': [1], 'remind': ['08:00'],
        'why': 'Three things for the week, set in Compass.',
      },
      {
        'id': 'h-check-week', 'title': 'Check the week', 'source': 'manual', 'days': [5], 'remind': ['16:30'],
        'why': 'Did the three things move? Close the week in Compass.',
      },
    ];

/// The suggestions not yet in [habits].
List<Map<String, dynamic>> missingSuggestions(List<Map<String, dynamic>> habits) {
  final have = {for (final h in habits) fmt.s(h['id'])};
  return [for (final s in suggestedHabits()) if (!have.contains(s['id'])) s];
}

/// One planned habit reminder; [payload] is `habit:<id>:<yyyy-mm-dd>`.
class HabitNudge extends PlannedNotice {
  const HabitNudge({required super.at, required super.title, required super.body, required this.habitId, required this.date, this.ask = true});
  final String habitId;
  final String date;

  /// True when it asks whether the habit was done (it carries a Done button); false for a heads-up about tomorrow.
  final bool ask;
  String get payload => 'habit:$habitId:$date';
}

/// The reminders in the next [horizon], soonest first, at most [perDay] a day and [cap] in all. A habit already done
/// (logged, or met by its evidence) on that day is not asked about, and one whose time has passed is skipped.
List<HabitNudge> planHabitNudges(
  List<Map<String, dynamic>> habits,
  Map<String, dynamic> logs,
  DateTime now, {
  Map<String, DayEvidence> evidence = const {},
  Duration horizon = const Duration(hours: 36),
  int perDay = 6,
  int cap = 24,
}) {
  final out = <HabitNudge>[];
  final today = dayOf(now);
  for (var d = 0; d < 3; d++) {
    final day = today.add(Duration(days: d));
    final iso = fmt.isoDate(day);
    final dayList = <HabitNudge>[];
    for (final h in habits) {
      final id = fmt.s(h['id']);
      if (id.isEmpty || serverDerivedHabits.contains(id) || !dueOn(h, day)) continue;
      if (answeredOn(logs, id, day)) continue;
      final ev = evidence[iso];
      if (ev != null && judged(h, ev) == true) continue;
      for (final r in habitReminders(h)) {
        final at = day.add(Duration(minutes: parseHm(r)!));
        if (!at.isAfter(now) || at.isAfter(now.add(horizon))) continue;
        // The night-before reminder of a morning habit is about tomorrow: it names tomorrow's date so a "Done"
        // tapped late at night is not booked on the wrong day.
        final forDay = habitSource(h) == HabitSource.wake && (parseHm(r)! >= 18 * 60) ? day.add(const Duration(days: 1)) : day;
        final why = fmt.s(h['why']);
        final min = fmt.s(h['minimumVersion']);
        final body = [if (why.isNotEmpty) why, if (min.isNotEmpty) 'Smallest version: $min.'].join(' ');
        dayList.add(HabitNudge(
          at: at,
          title: forDay == day ? 'Did you: ${fmt.s(h['title'])}?' : 'Tomorrow: ${fmt.s(h['title'])}',
          body: body.isEmpty ? 'Tap Done when it is done.' : body,
          habitId: id,
          date: fmt.isoDate(forDay),
          ask: forDay == day,
        ));
      }
    }
    dayList.sort((a, b) => a.at.compareTo(b.at));
    out.addAll(dayList.take(perDay));
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out.take(cap).toList();
}

/// The next reminder still to come today, for the My day card.
HabitNudge? nextNudge(List<Map<String, dynamic>> habits, Map<String, dynamic> logs, DateTime now,
    {Map<String, DayEvidence> evidence = const {}}) {
  final end = dayOf(now).add(const Duration(days: 1));
  for (final n in planHabitNudges(habits, logs, now, evidence: evidence)) {
    if (n.at.isBefore(end)) return n;
  }
  return null;
}

// ---- analytics ----

/// One habit's record over a window ending [today].
class HabitStats {
  HabitStats({
    required this.id,
    required this.title,
    required this.streak,
    required this.best,
    required this.rate7,
    required this.rate30,
    required this.weeks,
    required this.byWeekday,
    required this.due30,
    this.missed30 = 0,
  });
  final String id;

  /// BI26121320: due days in the last 30 marked Missed (answered, not just left open).
  final int missed30;
  final String title;

  /// Due days kept in a row, ending today (or yesterday while today is still open).
  final int streak;

  /// Longest run of due days kept in the last year.
  final int best;

  /// Share of due days kept, last 7 and last 30 days (0 to 1); null when nothing was due.
  final double? rate7;
  final double? rate30;

  /// Share kept per week, the last 12 weeks, oldest first.
  final List<double> weeks;

  /// Share kept per weekday over the last 12 weeks, Monday first; null where nothing was due.
  final List<double?> byWeekday;
  final int due30;

  /// The weekday it slips most, or null when nothing stands out.
  String? get weakDay {
    const names = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    double? worst;
    var at = -1;
    for (var i = 0; i < 7; i++) {
      final v = byWeekday[i];
      if (v == null) continue;
      if (worst == null || v < worst) {
        worst = v;
        at = i;
      }
    }
    if (at < 0 || worst == null || rate30 == null || worst >= rate30! - 0.15) return null;
    return names[at];
  }
}

/// [done] says whether the habit counts as kept on a day (logged by hand, or met by its evidence).
HabitStats habitStats(Map<String, dynamic> h, DateTime today, bool Function(DateTime day) done, {bool Function(DateTime day)? missed}) {
  final t = dayOf(today);
  final id = fmt.s(h['id']);
  // Streak: walk back over due days; today open does not break it.
  var streak = 0;
  for (var i = 0; i < 400; i++) {
    final d = t.subtract(Duration(days: i));
    if (!dueOn(h, d)) continue;
    if (done(d)) {
      streak++;
    } else if (i != 0) {
      break;
    }
  }
  var best = 0, run = 0;
  for (var i = 364; i >= 0; i--) {
    final d = t.subtract(Duration(days: i));
    if (!dueOn(h, d)) continue;
    if (done(d)) {
      run++;
      if (run > best) best = run;
    } else if (i != 0) {
      run = 0;
    }
  }
  double? rate(int n) {
    var due = 0, kept = 0;
    for (var i = 0; i < n; i++) {
      final d = t.subtract(Duration(days: i));
      if (!dueOn(h, d)) continue;
      final k = done(d);
      if (i == 0 && !k) continue; // today still open
      due++;
      if (k) kept++;
    }
    return due == 0 ? null : kept / due;
  }

  var due30 = 0, missed30 = 0;
  for (var i = 0; i < 30; i++) {
    final d = t.subtract(Duration(days: i));
    if (!dueOn(h, d)) continue;
    due30++;
    if (missed != null && !done(d) && missed(d)) missed30++;
  }
  final weeks = <double>[];
  for (var w = 11; w >= 0; w--) {
    var due = 0, kept = 0;
    for (var k = 0; k < 7; k++) {
      final d = t.subtract(Duration(days: w * 7 + k));
      if (!dueOn(h, d)) continue;
      due++;
      if (done(d)) kept++;
    }
    weeks.add(due == 0 ? 0 : kept / due);
  }
  final wdDue = List.filled(7, 0), wdKept = List.filled(7, 0);
  for (var i = 1; i < 84; i++) {
    final d = t.subtract(Duration(days: i));
    if (!dueOn(h, d)) continue;
    wdDue[d.weekday - 1]++;
    if (done(d)) wdKept[d.weekday - 1]++;
  }
  return HabitStats(
    id: id,
    title: fmt.s(h['title']).isEmpty ? id : fmt.s(h['title']),
    streak: streak,
    best: best,
    rate7: rate(7),
    rate30: rate(30),
    weeks: weeks,
    byWeekday: [for (var i = 0; i < 7; i++) wdDue[i] == 0 ? null : wdKept[i] / wdDue[i]],
    due30: due30,
    missed30: missed30,
  );
}

/// Consistency, 0 to 100: the 30-day keep rate across active habits, each habit weighted by how often it was due.
int consistencyScore(List<HabitStats> stats) {
  var due = 0.0, kept = 0.0;
  for (final s in stats) {
    if (s.rate30 == null) continue;
    due += s.due30;
    kept += s.rate30! * s.due30;
  }
  return due == 0 ? 0 : (kept * 100 / due).round();
}

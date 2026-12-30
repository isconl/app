/// BI26121102: the focus session. One running session at a time, kept on the phone so it survives the app being
/// closed; a finished one books its minutes into the analytics day record (timer key `focus`), which syncs, so the
/// other phone and the Deep work habit see them.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../console/console_mode.dart' show ConsoleKeyValue;
import '../data/analytics.dart';

class FocusSession {
  FocusSession({
    required this.id,
    required this.intent,
    required this.plannedMin,
    required this.startedAt,
    this.habitId = '',
    this.endedAt,
    this.secs = 0,
    this.completed = false,
    this.outcome = '',
  });

  final String id;
  final String intent;
  final int plannedMin;
  final DateTime startedAt;
  final String habitId;
  DateTime? endedAt;
  int secs;
  bool completed;
  String outcome;

  Map<String, dynamic> toJson() => {
        'id': id,
        'intent': intent,
        'plannedMin': plannedMin,
        'startedAt': startedAt.toIso8601String(),
        'habitId': habitId,
        if (endedAt != null) 'endedAt': endedAt!.toIso8601String(),
        'secs': secs,
        'completed': completed,
        'outcome': outcome,
      };

  static FocusSession? fromJson(Object? j) {
    if (j is! Map) return null;
    final started = DateTime.tryParse('${j['startedAt']}');
    if (started == null) return null;
    return FocusSession(
      id: '${j['id'] ?? started.millisecondsSinceEpoch}',
      intent: '${j['intent'] ?? ''}',
      plannedMin: j['plannedMin'] is int ? j['plannedMin'] as int : 25,
      startedAt: started,
      habitId: '${j['habitId'] ?? ''}',
      endedAt: DateTime.tryParse('${j['endedAt'] ?? ''}'),
      secs: j['secs'] is int ? j['secs'] as int : 0,
      completed: j['completed'] == true,
      outcome: '${j['outcome'] ?? ''}',
    );
  }
}

/// The running session's clock: time banked before the last pause, plus the stretch since it resumed.
class FocusRun {
  FocusRun({required this.session, this.banked = 0, this.resumedAt});
  final FocusSession session;
  int banked;
  DateTime? resumedAt;

  bool get paused => resumedAt == null;
  int elapsed(DateTime now) => banked + (resumedAt == null ? 0 : now.difference(resumedAt!).inSeconds.clamp(0, 6 * 3600));
  int remaining(DateTime now) => session.plannedMin * 60 - elapsed(now);

  /// When the planned time runs out if it keeps running, or null while paused.
  DateTime? endsAt(DateTime now) => resumedAt == null ? null : now.add(Duration(seconds: remaining(now).clamp(0, 6 * 3600)));

  Map<String, dynamic> toJson() => {'session': session.toJson(), 'banked': banked, if (resumedAt != null) 'resumedAt': resumedAt!.toIso8601String()};

  static FocusRun? fromJson(Object? j) {
    if (j is! Map) return null;
    final s = FocusSession.fromJson(j['session']);
    if (s == null) return null;
    return FocusRun(session: s, banked: j['banked'] is int ? j['banked'] as int : 0, resumedAt: DateTime.tryParse('${j['resumedAt'] ?? ''}'));
  }
}

/// Totals for the Focus tab. Pure.
class FocusTotals {
  FocusTotals(List<FocusSession> history, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final weekStart = today.subtract(Duration(days: today.weekday - 1));
    final days = <DateTime>{};
    for (final s in history) {
      final d = DateTime(s.startedAt.year, s.startedAt.month, s.startedAt.day);
      if (s.secs >= 60) days.add(d);
      if (d == today) {
        todayMin += s.secs ~/ 60;
        todaySessions++;
      }
      if (!d.isBefore(weekStart)) weekMin += s.secs ~/ 60;
      if (s.completed) completedAll++;
      totalAll++;
    }
    var d = today;
    if (!days.contains(d)) d = d.subtract(const Duration(days: 1));
    while (days.contains(d)) {
      streak++;
      d = d.subtract(const Duration(days: 1));
    }
    for (var i = 13; i >= 0; i--) {
      final day = today.subtract(Duration(days: i));
      last14.add(history
          .where((s) => DateTime(s.startedAt.year, s.startedAt.month, s.startedAt.day) == day)
          .fold<int>(0, (a, s) => a + s.secs ~/ 60)
          .toDouble());
    }
  }
  int todayMin = 0;
  int todaySessions = 0;
  int weekMin = 0;
  int streak = 0;
  int completedAll = 0;
  int totalAll = 0;
  final List<double> last14 = [];

  /// Share of sessions run to their planned end.
  double? get completion => totalAll == 0 ? null : completedAll / totalAll;
}

class FocusStore extends ChangeNotifier {
  FocusStore({Analytics? analytics, DateTime Function()? clock})
      : _analytics = analytics ?? Analytics.instance,
        _clock = clock ?? DateTime.now;
  static final FocusStore instance = FocusStore();

  static const _runKey = 'focus.run';
  static const _historyKey = 'focus.history';
  static const presets = [25, 50, 90];

  final Analytics _analytics;
  final DateTime Function() _clock;
  ConsoleKeyValue? _store;
  bool loaded = false;

  FocusRun? run;
  List<FocusSession> history = [];

  /// Called when a run starts, pauses, resumes or ends, with when it will run out (null cancels the alert).
  void Function(DateTime? endsAt, String intent)? onSchedule;

  /// Called when a session ends complete with a linked habit, so the habit can be ticked.
  void Function(String habitId, DateTime day)? onHabitMet;

  Future<void> attach(ConsoleKeyValue store) async {
    if (_store != null) return;
    _store = store;
    try {
      run = FocusRun.fromJson(jsonDecode(await store.read(_runKey) ?? 'null'));
      final h = jsonDecode(await store.read(_historyKey) ?? '[]');
      if (h is List) history = h.map(FocusSession.fromJson).whereType<FocusSession>().toList();
    } catch (_) {
      run = null;
    }
    loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    final s = _store;
    if (s == null) return;
    await s.write(_runKey, jsonEncode(run?.toJson()));
    final keep = history.length > 500 ? history.sublist(history.length - 500) : history;
    await s.write(_historyKey, jsonEncode([for (final e in keep) e.toJson()]));
  }

  Future<void> start({required String intent, required int minutes, String habitId = ''}) async {
    if (run != null) await stop();
    final now = _clock();
    run = FocusRun(
      session: FocusSession(id: '${now.millisecondsSinceEpoch}', intent: intent.trim(), plannedMin: minutes.clamp(5, 240), startedAt: now, habitId: habitId),
      resumedAt: now,
    );
    _analytics.count('focus.start');
    onSchedule?.call(run!.endsAt(now), run!.session.intent);
    notifyListeners();
    await _save();
  }

  Future<void> pause() async {
    final r = run;
    if (r == null || r.paused) return;
    r.banked = r.elapsed(_clock());
    r.resumedAt = null;
    onSchedule?.call(null, '');
    notifyListeners();
    await _save();
  }

  Future<void> resume() async {
    final r = run;
    if (r == null || !r.paused) return;
    r.resumedAt = _clock();
    onSchedule?.call(r.endsAt(_clock()), r.session.intent);
    notifyListeners();
    await _save();
  }

  /// Adds [minutes] to the running session's plan.
  Future<void> extend(int minutes) async {
    final r = run;
    if (r == null) return;
    final s = r.session;
    run = FocusRun(
      session: FocusSession(id: s.id, intent: s.intent, plannedMin: s.plannedMin + minutes, startedAt: s.startedAt, habitId: s.habitId),
      banked: r.banked,
      resumedAt: r.resumedAt,
    );
    if (!run!.paused) onSchedule?.call(run!.endsAt(_clock()), s.intent);
    notifyListeners();
    await _save();
  }

  /// Ends the running session, books its time, and keeps it in the history with [outcome].
  Future<FocusSession?> stop({String outcome = ''}) async {
    final r = run;
    if (r == null) return null;
    final now = _clock();
    final s = r.session
      ..secs = r.elapsed(now)
      ..endedAt = now
      ..outcome = outcome.trim();
    s.completed = s.secs >= s.plannedMin * 60 - 30;
    run = null;
    history.add(s);
    _analytics.addSeconds('focus', s.secs);
    if (s.completed) _analytics.count('focus.done');
    onSchedule?.call(null, '');
    if (s.completed && s.habitId.isNotEmpty) onHabitMet?.call(s.habitId, DateTime(now.year, now.month, now.day));
    notifyListeners();
    await _save();
    return s;
  }

  /// Throws away the running session without booking it.
  Future<void> discard() async {
    if (run == null) return;
    run = null;
    onSchedule?.call(null, '');
    notifyListeners();
    await _save();
  }

  FocusTotals totals() => FocusTotals(history, _clock());

  @visibleForTesting
  void resetForTest() {
    run = null;
    history = [];
    _store = null;
    loaded = false;
  }
}

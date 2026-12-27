/// BI26112913: learning activity, recorded as it happens and read back as analytics.
///
/// Sconl, 29 Nov 2026: "i have been learning a lot but the activity doesnt seem to reflect this data ... the learning
/// activity analytics have to be up to date, always updated, and as granular as possible."
///
/// Why it did not reflect it: the map came only from the server's `lesson_progress` events, which are written when a
/// module's status changes (new, opened, learning, done). Reading a module for forty minutes, rereading a done one, or
/// listening to its narration wrote nothing. The phone also had a study-session table (BI26101606) that nothing ever
/// wrote to.
///
/// Now every module opened starts a session here. Time counts only while the app is in front and he is reading
/// (a scroll, a tap or narration playing in the last two minutes), so a module left open on the table does not inflate
/// it. The session is written to the phone's database when it reaches ten active seconds and every 30 seconds after,
/// so the dashboard is current while he reads. [LearningStats] turns the sessions, the server's history and the
/// library's statuses into the numbers the iSpark dashboard draws.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;

import '../../../app_scope.dart' show AppServices;
import '../../../data/analytics.dart' show Analytics;
import '../../../data/db.dart';
import '../../../services/narration.dart' show NarrationState;

/// One reading or listening session.
class ActivitySession {
  ActivitySession({
    this.id,
    required this.course,
    required this.file,
    required this.title,
    required this.kind,
    required this.started,
    required this.ended,
    this.activeMs = 0,
    this.maxFraction = 0,
    this.finished = false,
    this.words = 0,
    this.scrolls = 0,
  });

  int? id;
  final String course, file, title, kind;
  final DateTime started;
  DateTime ended;
  int activeMs;
  double maxFraction;
  bool finished;
  int words;
  int scrolls;

  Duration get active => Duration(milliseconds: activeMs);
  double get minutes => activeMs / 60000.0;
  int get wordsRead => (words * maxFraction).round();

  Map<String, dynamic> toRow() => {
        'module': '$course/$file',
        'course': course,
        'title': title,
        'kind': kind,
        'started_at': started.millisecondsSinceEpoch,
        'ended_at': ended.millisecondsSinceEpoch,
        'fraction_read': maxFraction,
        'finished': finished ? 1 : 0,
        'hour': started.hour,
        'active_ms': activeMs,
        'words': words,
        'scrolls': scrolls,
      };

  static ActivitySession fromRow(Map<String, dynamic> m) {
    final module = '${m['module'] ?? ''}';
    final course = (m['course'] as String?) ?? (module.contains('/') ? module.substring(0, module.indexOf('/')) : module);
    final file = module.contains('/') ? module.substring(module.indexOf('/') + 1) : module;
    final started = DateTime.fromMillisecondsSinceEpoch((m['started_at'] as num).toInt());
    final ended = DateTime.fromMillisecondsSinceEpoch((m['ended_at'] as num).toInt());
    final active = (m['active_ms'] as num?)?.toInt() ?? 0;
    return ActivitySession(
      id: m['id'] as int?,
      course: course,
      file: file,
      title: (m['title'] as String?) ?? file,
      kind: (m['kind'] as String?) ?? 'read',
      started: started,
      ended: ended,
      // Rows from before BI26112913 have no active time; their wall time is the best there is.
      activeMs: active > 0 ? active : ended.difference(started).inMilliseconds.clamp(0, 3 * 3600 * 1000),
      maxFraction: (m['fraction_read'] as num?)?.toDouble() ?? 0,
      finished: (m['finished'] as num?)?.toInt() == 1,
      words: (m['words'] as num?)?.toInt() ?? 0,
      scrolls: (m['scrolls'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Where sessions are kept. The database in the app; a list in tests.
abstract class ActivityStore {
  Future<int> insert(Map<String, dynamic> row);
  Future<void> update(int id, Map<String, dynamic> row);
  Future<List<Map<String, dynamic>>> since(DateTime from);
}

class DbActivityStore implements ActivityStore {
  DbActivityStore(this.db);
  final AppDb db;
  @override
  Future<int> insert(Map<String, dynamic> row) => db.insertStudySession(row);
  @override
  Future<void> update(int id, Map<String, dynamic> row) => db.updateStudySession(id, row);
  @override
  Future<List<Map<String, dynamic>>> since(DateTime from) => db.studySessionsSince(from.millisecondsSinceEpoch);
}

class MemoryActivityStore implements ActivityStore {
  final rows = <Map<String, dynamic>>[];
  @override
  Future<int> insert(Map<String, dynamic> row) async {
    rows.add({...row, 'id': rows.length + 1});
    return rows.length;
  }

  @override
  Future<void> update(int id, Map<String, dynamic> row) async => rows[id - 1] = {...row, 'id': id};
  @override
  Future<List<Map<String, dynamic>>> since(DateTime from) async =>
      rows.where((r) => (r['started_at'] as int) >= from.millisecondsSinceEpoch).toList()
        ..sort((a, b) => (a['started_at'] as int).compareTo(b['started_at'] as int));
}

/// Records sessions. One per app; the reader and the narration player call it.
class LearningActivity extends ChangeNotifier {
  LearningActivity(this.store, {DateTime Function()? clock, bool lifecycle = true, this.analytics}) : _clock = clock ?? DateTime.now {
    if (lifecycle) {
      _life = AppLifecycleListener(onPause: pause, onHide: pause, onInactive: pause, onResume: resume, onShow: resume);
    }
  }

  final ActivityStore store;
  final DateTime Function() _clock;

  /// BI26121003 (Sconl, 10 Dec 2026: "I have two phones both with the isconl app installed"): reading time also goes
  /// into the analytics day record, one timer per module (`st:<course>/<module>`), which already syncs through hub to
  /// every device with a max merge (BI26112933). [sessionsSince] reads the other phones' timers back as sessions, so
  /// both phones show the same activity. Null in tests that do not exercise it.
  final Analytics? analytics;
  final Expando<int> _reportedMs = Expando<int>('reportedMs');

  static final Expando<LearningActivity> _byApp = Expando<LearningActivity>('LearningActivity');

  /// The one recorder for this app, on the phone's database.
  static LearningActivity of(AppServices services) {
    final existing = _byApp[services];
    if (existing != null) return existing;
    final a = LearningActivity(DbActivityStore(services.db), analytics: Analytics.instance);
    // Narration playing counts as engaged time, eyes on the page or not.
    final n = services.narrator;
    n.addListener(() => a.setListening(n.state == NarrationState.playing));
    return _byApp[services] = a;
  }
  AppLifecycleListener? _life;

  static const idleAfter = Duration(seconds: 120);
  static const minimumToKeep = Duration(seconds: 10);
  static const checkpointEvery = Duration(seconds: 30);

  ActivitySession? current;
  DateTime? _lastTick;
  DateTime? _lastInteraction;
  bool _foreground = true;
  bool listening = false;
  Timer? _timer;
  DateTime? _lastWrite;

  /// Moves whenever something was written, so a dashboard knows to read again.
  int version = 0;

  void start({required String course, required String file, required String title, int words = 0, String kind = 'read'}) {
    if (current != null && current!.course == course && current!.file == file) {
      interact();
      return;
    }
    unawaited(end());
    final now = _clock();
    current = ActivitySession(course: course, file: file, title: title, kind: kind, started: now, ended: now, words: words);
    _lastTick = now;
    _lastInteraction = now;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => tick());
    notifyListeners();
  }

  /// A scroll, a tap: he is reading. [fraction] is how far down the module he is.
  void interact({double? fraction, bool scrolled = false}) {
    final s = current;
    if (s == null) return;
    tick();
    _lastInteraction = _clock();
    if (fraction != null && fraction > s.maxFraction) s.maxFraction = fraction.clamp(0.0, 1.0);
    if (scrolled) s.scrolls++;
  }

  void markFinished() {
    final s = current;
    if (s == null) return;
    s.finished = true;
    if (s.maxFraction < 0.95) s.maxFraction = 1;
    unawaited(_write());
  }

  void setListening(bool on) {
    tick();
    listening = on;
    if (on) _lastInteraction = _clock();
  }

  /// Adds the active time since the last tick.
  void tick() {
    final s = current;
    final last = _lastTick;
    final now = _clock();
    _lastTick = now;
    if (s == null || last == null || !_foreground) return;
    final engaged = listening || (_lastInteraction != null && now.difference(_lastInteraction!) <= idleAfter);
    if (engaged) {
      final gap = now.difference(last);
      // A tick that slept through a suspended app counts nothing beyond the idle window.
      s.activeMs += math.min(gap.inMilliseconds, idleAfter.inMilliseconds);
    }
    s.ended = now;
    if (s.active >= minimumToKeep && (_lastWrite == null || now.difference(_lastWrite!) >= checkpointEvery)) {
      unawaited(_write());
    }
  }

  void pause() {
    tick();
    _foreground = false;
    unawaited(_write());
  }

  void resume() {
    _foreground = true;
    _lastTick = _clock();
  }

  Future<void>? _chain;

  /// Completes when every queued write has landed.
  Future<void> get settled => _chain ?? Future.value();

  /// Writes are queued one after another, so a checkpoint never inserts a second row before the first has its id.
  Future<void> _write() {
    final s = current;
    if (s == null || s.active < minimumToKeep) return _chain ?? Future.value();
    _lastWrite = _clock();
    return _chain = (_chain ?? Future.value()).then((_) => _writeNow(s));
  }

  Future<void> _writeNow(ActivitySession s) async {
    try {
      if (s.id == null) {
        s.id = await store.insert(s.toRow());
      } else {
        await store.update(s.id!, s.toRow());
      }
      _report(s);
      version++;
      notifyListeners();
    } catch (_) {
      // A failed write is retried at the next checkpoint.
    }
  }

  /// Closes the session (the module was left).
  Future<void> end() async {
    final s = current;
    if (s == null) return;
    tick();
    await _write();
    current = null;
    _timer?.cancel();
    _timer = null;
    notifyListeners();
  }

  /// Adds the active time written since the last report to today's shared timer for the module.
  void _report(ActivitySession s) {
    final a = analytics;
    if (a == null) return;
    final prev = _reportedMs[s] ?? 0;
    final secs = (s.activeMs - prev) ~/ 1000;
    if (secs <= 0) return;
    a.addSeconds(studyTimerKey(s.course, s.file), secs);
    _reportedMs[s] = prev + secs * 1000;
  }

  /// The other devices' reading, one session per module per day, from the pulled analytics days.
  Future<List<ActivitySession>> _remoteSince(DateTime from) async {
    final a = analytics;
    if (a == null || !a.attached) return const [];
    final out = <ActivitySession>[];
    final now = _clock();
    var d = DateTime(from.year, from.month, from.day);
    for (var i = 0; i < 400 && !d.isAfter(now); i++, d = DateTime(d.year, d.month, d.day + 1)) {
      final secs = await a.remoteSeconds(d);
      for (final e in secs.entries) {
        final m = parseStudyTimerKey(e.key);
        if (m == null || e.value <= 0) continue;
        final start = DateTime(d.year, d.month, d.day, 12);
        out.add(ActivitySession(
          course: m.course,
          file: m.file,
          title: m.file,
          kind: 'read',
          started: start,
          ended: start.add(Duration(seconds: e.value)),
          activeMs: e.value * 1000,
        ));
      }
    }
    return out;
  }

  Future<List<ActivitySession>> sessionsSince(DateTime from) async {
    final rows = await store.since(from);
    final out = [...rows.map(ActivitySession.fromRow), ...await _remoteSince(from)];
    final s = current;
    // The session running now counts, even before its first write.
    if (s != null && !out.any((x) => x.id != null && x.id == s.id) && !s.started.isBefore(from)) out.add(s);
    if (s != null) {
      final i = out.indexWhere((x) => x.id != null && x.id == s.id);
      if (i >= 0) out[i] = s;
    }
    return out;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _life?.dispose();
    super.dispose();
  }
}

/// What the library says about a module, for the progress side of the dashboard.
class ModuleFact {
  const ModuleFact({required this.course, required this.file, required this.track, required this.status, this.minutes = 0, this.updated, this.touched});
  final String course, file, track, status;
  final int minutes;
  final DateTime? updated;

  /// BI26121402: when his progress on the module last changed, from the server's progress record (`touchedAt`).
  final DateTime? touched;
}

class TrackInfo {
  const TrackInfo(this.id, this.label, this.colorValue);
  final String id, label;
  final int colorValue;
}

DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

/// Every number the iSpark dashboard draws, from sessions, the server's day counts and the library.
class LearningStats {
  LearningStats._();

  late final DateTime now;
  late final List<ActivitySession> sessions;

  /// Active minutes per day for the last 365 days, oldest first (index 364 is today).
  late final List<double> minutesByDay;

  /// The server's events per day over the same 365 days (history from before this phone recorded sessions).
  late final List<int> serverByDay;

  /// BI26121402: days on which the server's library shows a module moved, the same on every device.
  late final List<bool> libraryByDay;

  /// [weekday 0 = Monday][hour] active minutes over the last 90 days.
  late final List<List<double>> hourByWeekday;

  late final Map<String, double> minutesByTrack;
  late final Map<String, double> minutesByCourse;
  late final Map<String, String> courseTitles;

  /// BI26121323: each course's track, so its bar takes the track's colour.
  late final Map<String, String> courseTrack;

  /// BI26121323: when each course was last read, for "the top five" (most recent activity).
  late final Map<String, DateTime> lastByCourse;
  late final double readMinutes, listenMinutes;
  late final int currentStreak, longestStreak, activeDays365;
  late final double today, week, prevWeek, month, prevMonth, total;
  late final int sessionsCount, finishedSessions, wordsRead, modulesTouched;
  late final double avgSessionMin, longestSessionMin, avgDepth;

  /// Done, learning, opened, new counts across the library.
  late final Map<String, int> statusCounts;

  /// Per track: (done, total).
  late final Map<String, (int, int)> trackProgress;

  /// Modules finished per week, last 12 weeks, oldest first (sessions that finished, and statuses dated done).
  late final List<int> finishedByWeek;

  /// Depth reached in sessions: 0-25, 25-50, 50-75, 75-100%.
  late final List<int> depthBuckets;

  /// Most active hour of the day (0 to 23), or null.
  late final int? peakHour;

  static LearningStats compute({
    required List<ActivitySession> sessions,
    required DateTime now,
    Map<String, int> serverDays = const {},
    List<ModuleFact> modules = const [],
    Map<String, String> courseTrack = const {},
  }) {
    final s = LearningStats._();
    s.now = now;
    s.sessions = [...sessions]..sort((a, b) => a.started.compareTo(b.started));
    final today = _day(now);
    final first = today.subtract(const Duration(days: 364));
    int idx(DateTime t) => _day(t).difference(first).inDays;

    s.minutesByDay = List.filled(365, 0);
    s.serverByDay = List.filled(365, 0);
    serverDays.forEach((k, v) {
      final d = DateTime.tryParse(k);
      if (d == null) return;
      final i = idx(d);
      if (i >= 0 && i < 365) s.serverByDay[i] = v;
    });
    s.hourByWeekday = List.generate(7, (_) => List.filled(24, 0.0));
    s.minutesByTrack = {};
    s.minutesByCourse = {};
    s.courseTitles = {};
    s.courseTrack = Map.of(courseTrack);
    s.lastByCourse = {};
    var read = 0.0, listen = 0.0, words = 0, finished = 0, longest = 0.0, depthSum = 0.0;
    s.depthBuckets = List.filled(4, 0);
    final touched = <String>{};
    final ninety = today.subtract(const Duration(days: 89));
    for (final x in s.sessions) {
      final m = x.minutes;
      final i = idx(x.started);
      if (i >= 0 && i < 365) s.minutesByDay[i] += m;
      if (!x.started.isBefore(ninety)) s.hourByWeekday[x.started.weekday - 1][x.started.hour] += m;
      final track = courseTrack[x.course] ?? '';
      s.minutesByTrack[track] = (s.minutesByTrack[track] ?? 0) + m;
      s.minutesByCourse[x.course] = (s.minutesByCourse[x.course] ?? 0) + m;
      s.lastByCourse[x.course] = x.started;
      if (x.kind == 'listen') {
        listen += m;
      } else {
        read += m;
      }
      words += x.wordsRead;
      if (x.finished) finished++;
      longest = math.max(longest, m);
      depthSum += x.maxFraction;
      s.depthBuckets[(x.maxFraction * 4).clamp(0, 3.999).floor()]++;
      touched.add('${x.course}/${x.file}');
    }
    s.readMinutes = read;
    s.listenMinutes = listen;
    s.wordsRead = words;
    s.finishedSessions = finished;
    s.sessionsCount = s.sessions.length;
    s.longestSessionMin = longest;
    s.avgSessionMin = s.sessions.isEmpty ? 0 : (read + listen) / s.sessions.length;
    s.avgDepth = s.sessions.isEmpty ? 0 : depthSum / s.sessions.length;
    s.modulesTouched = touched.length;

    double sumDays(int from, int to) {
      var t = 0.0;
      for (var i = math.max(0, from); i <= math.min(364, to); i++) {
        t += s.minutesByDay[i];
      }
      return t;
    }

    s.today = s.minutesByDay[364];
    s.week = sumDays(358, 364);
    s.prevWeek = sumDays(351, 357);
    s.month = sumDays(335, 364);
    s.prevMonth = sumDays(305, 334);
    s.total = read + listen;

    // BI26121402 (note nhp26zhxh13, 14 Dec 2026: a 0-day streak on one phone despite lots of learning): a day also
    // counts when the server's library shows a module moved that day (opened, learning, done). The library comes from
    // the server on every phone, so a second phone or a fresh install counts the same days as the first.
    final libraryDays = List<bool>.filled(365, false);
    for (final m in modules) {
      final u = m.touched;
      if (u == null || m.status == 'new') continue;
      final i = idx(u.toLocal());
      if (i >= 0 && i < 365) libraryDays[i] = true;
    }
    s.libraryByDay = libraryDays;
    bool active(int i) => s.minutesByDay[i] >= 1 || s.serverByDay[i] > 0 || libraryDays[i];
    var run = 0, best = 0, days = 0;
    for (var i = 0; i < 365; i++) {
      if (active(i)) {
        run++;
        days++;
        best = math.max(best, run);
      } else {
        run = 0;
      }
    }
    s.longestStreak = best;
    s.activeDays365 = days;
    var cur = 0;
    // Today not read yet does not break the streak until the day is over.
    var j = active(364) ? 364 : 363;
    while (j >= 0 && active(j)) {
      cur++;
      j--;
    }
    s.currentStreak = cur;

    var peak = -1.0;
    int? peakHour;
    for (var h = 0; h < 24; h++) {
      var t = 0.0;
      for (var d = 0; d < 7; d++) {
        t += s.hourByWeekday[d][h];
      }
      if (t > peak && t > 0) {
        peak = t;
        peakHour = h;
      }
    }
    s.peakHour = peakHour;

    s.statusCounts = {'done': 0, 'learning': 0, 'opened': 0, 'new': 0};
    s.trackProgress = {};
    s.finishedByWeek = List.filled(12, 0);
    final weekStart = today.subtract(Duration(days: today.weekday - 1));
    int weekIdx(DateTime t) => 11 - (weekStart.difference(_day(t).subtract(Duration(days: t.weekday - 1))).inDays ~/ 7);
    final countedDone = <String>{};
    for (final x in s.sessions.where((x) => x.finished)) {
      final w = weekIdx(x.started);
      final key = '${x.course}/${x.file}';
      if (w >= 0 && w < 12 && countedDone.add(key)) s.finishedByWeek[w]++;
    }
    for (final m in modules) {
      final st = s.statusCounts.containsKey(m.status) ? m.status : 'new';
      s.statusCounts[st] = s.statusCounts[st]! + 1;
      final p = s.trackProgress[m.track] ?? (0, 0);
      s.trackProgress[m.track] = (p.$1 + (st == 'done' ? 1 : 0), p.$2 + 1);
      if (st == 'done' && m.updated != null && countedDone.add('${m.course}/${m.file}')) {
        final w = weekIdx(m.updated!);
        if (w >= 0 && w < 12) s.finishedByWeek[w]++;
      }
    }
    return s;
  }

  /// Change against the previous period as a fraction (0.25 is 25% up); null when there is nothing to compare.
  static double? change(double now, double before) => before <= 0 ? null : (now - before) / before;
}


/// BI26121003: the shared timer key for a module, within signal's 120-character key limit.
String studyTimerKey(String course, String file) {
  final f = file.endsWith('.md') ? file.substring(0, file.length - 3) : file;
  final k = 'st:$course/$f';
  return k.length <= 120 ? k : k.substring(0, 120);
}

/// The module a shared timer key names, or null when it is not a study timer.
({String course, String file})? parseStudyTimerKey(String key) {
  if (!key.startsWith('st:')) return null;
  final rest = key.substring(3);
  final i = rest.indexOf('/');
  if (i <= 0 || i == rest.length - 1) return null;
  return (course: rest.substring(0, i), file: '${rest.substring(i + 1)}.md');
}

/// BI26121214 (Sconl, 12 Dec 2026, hub Today): "instead of just clocking in and out, I need to be able to use this
/// space to time stuff and keep logs of activities that I time, besides just work, and if work I should be able to
/// select the engagement, or practice of mine so that I see exactly where my hours go".
///
/// One timer at a time. Each run is kept on the phone (snapshot `timer.log.v1`, in the portable backup so a new phone
/// gets it back) with its label, whether it was work, and for work the engagement or practice it was for. The summary
/// adds the hours up by where they went, for today and the last seven days. Slate's own time records (BI26121230)
/// will take a copy when that route exists; nothing here waits on it.
library;

import 'package:flutter/foundation.dart';

import '../data/db.dart';
import '../util/fmt.dart' as fmt;

/// Work goes to an engagement or practice; anything else is personal, under its own label.
const timerEngagements = ['wabba', 'viva', 'practice', 'products'];

class TimedRun {
  TimedRun({required this.id, required this.label, required this.work, this.engagement = '', required this.start, this.end});
  final String id, label, engagement;
  final bool work;
  final DateTime start;
  DateTime? end;

  Duration length(DateTime now) => (end ?? now).difference(start);

  /// Where the hours go: the engagement for work, the label otherwise.
  String get bucket => work ? (engagement.isEmpty ? 'work' : engagement) : (label.isEmpty ? 'personal' : label);

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'work': work,
        'engagement': engagement,
        'start': start.toIso8601String(),
        if (end != null) 'end': end!.toIso8601String(),
      };

  static TimedRun? fromJson(dynamic j) {
    final m = fmt.m(j);
    final start = DateTime.tryParse(fmt.s(m['start']));
    if (start == null) return null;
    return TimedRun(
      id: fmt.s(m['id']),
      label: fmt.s(m['label']),
      work: m['work'] == true,
      engagement: fmt.s(m['engagement']),
      start: start,
      end: DateTime.tryParse(fmt.s(m['end'])),
    );
  }
}

/// Hours by bucket over [from]..[to], each run clipped to the window. Pure, so it is tested.
Map<String, Duration> hoursByBucket(Iterable<TimedRun> runs, {required DateTime from, required DateTime to, required DateTime now}) {
  final out = <String, Duration>{};
  for (final r in runs) {
    final s = r.start.isBefore(from) ? from : r.start;
    final rawEnd = r.end ?? now;
    final e = rawEnd.isAfter(to) ? to : rawEnd;
    if (!e.isAfter(s)) continue;
    out[r.bucket] = (out[r.bucket] ?? Duration.zero) + e.difference(s);
  }
  final sorted = out.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  return {for (final e in sorted) e.key: e.value};
}

/// "1 h 25 min", "40 min", "0 min".
String hoursWords(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60;
  if (h == 0) return '$m min';
  return m == 0 ? '$h h' : '$h h $m min';
}

class ActivityTimer extends ChangeNotifier {
  ActivityTimer(this._db, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  static const logKey = 'timer.log.v1';
  static const keep = 400;

  final AppDb _db;
  final DateTime Function() _clock;
  final List<TimedRun> runs = [];
  bool _loaded = false;

  TimedRun? get running => runs.isNotEmpty && runs.last.end == null ? runs.last : null;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = (await _db.getSnapshot(logKey))?.$1;
      runs
        ..clear()
        ..addAll([for (final j in fmt.l(raw)) ?TimedRun.fromJson(j)]);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _save() async {
    if (runs.length > keep) runs.removeRange(0, runs.length - keep);
    try {
      await _db.putSnapshot(logKey, [for (final r in runs) r.toJson()]);
    } catch (_) {}
    notifyListeners();
  }

  /// Starts a run; a run already going is stopped first, so there is only ever one.
  Future<void> start({required String label, required bool work, String engagement = ''}) async {
    final now = _clock();
    running?.end = now;
    runs.add(TimedRun(
      id: now.microsecondsSinceEpoch.toRadixString(36),
      label: label.trim(),
      work: work,
      engagement: work ? engagement : '',
      start: now,
    ));
    await _save();
  }

  Future<void> stop() async {
    final r = running;
    if (r == null) return;
    r.end = _clock();
    await _save();
  }

  Map<String, Duration> today() {
    final now = _clock();
    final from = DateTime(now.year, now.month, now.day);
    return hoursByBucket(runs, from: from, to: from.add(const Duration(days: 1)), now: now);
  }

  Map<String, Duration> week() {
    final now = _clock();
    final from = DateTime(now.year, now.month, now.day).subtract(const Duration(days: 6));
    return hoursByBucket(runs, from: from, to: now, now: now);
  }

  /// The labels used lately, newest first, for one-tap restarts.
  List<TimedRun> recent({int n = 4}) {
    final seen = <String>{};
    final out = <TimedRun>[];
    for (final r in runs.reversed) {
      final k = '${r.work}|${r.engagement}|${r.label}';
      if (seen.add(k)) out.add(r);
      if (out.length >= n) break;
    }
    return out;
  }
}

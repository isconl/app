/// BI26121515 (Sconl, 15 Dec 2026): "Let us have lights out at 9pm instead of ten, all notifications from isconl need
/// to be before this time, and then after 5am, the lights out time needs to be configurable from settings"; "after
/// 9:30pm everything in the isconl app turns grey scale ... until the next morning, default 5am"; "the last
/// notification at 9pm should be the last thing I acknowledge until the next one at 5am ... should any in app activity
/// be logged after this time, the habit is missed, also do count tentative rest hours as the silent space ... between
/// the last activity in the app ... and the 5am or the first activity I do in the app".
///
/// One place for the night: the times (settings), whether a moment is night (notifications ask this), whether the UI
/// is grey now, and a nightly log of when the app was last and first used, from which a night is kept or missed and
/// its rest hours are counted. Kept on the phone (snapshots `lights.v1`, `lights.log.v1`), in the portable backup.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../data/db.dart';

/// One night: the evening of [date] to the morning after.
class NightRecord {
  NightRecord(this.date, {this.lastAt, this.firstAt, this.activeAfterLightsOut = false});
  final String date; // yyyy-mm-dd of the evening
  DateTime? lastAt; // the last app use before lights out (or the last use at all that evening)
  DateTime? firstAt; // the first app use in the morning, at or after wake
  bool activeAfterLightsOut;

  /// The silent gap: last use (or lights out, whichever is later) to the first use next morning (or wake).
  Duration rest(DateTime lightsOutAt, DateTime wakeAt) {
    final from = lastAt == null || lastAt!.isBefore(lightsOutAt) ? lightsOutAt : lastAt!;
    final to = firstAt ?? wakeAt;
    final d = to.difference(from);
    return d.isNegative ? Duration.zero : d;
  }

  Map<String, dynamic> toJson() => {
        'date': date,
        if (lastAt != null) 'last': lastAt!.toIso8601String(),
        if (firstAt != null) 'first': firstAt!.toIso8601String(),
        'late': activeAfterLightsOut,
      };

  static NightRecord? fromJson(dynamic j) {
    if (j is! Map) return null;
    final d = '${j['date'] ?? ''}';
    if (d.isEmpty) return null;
    return NightRecord(d,
        lastAt: DateTime.tryParse('${j['last'] ?? ''}'),
        firstAt: DateTime.tryParse('${j['first'] ?? ''}'),
        activeAfterLightsOut: j['late'] == true);
  }
}

String _ymd(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class LightsOut extends ChangeNotifier {
  LightsOut._();
  static final instance = LightsOut._();

  static const key = 'lights.v1';
  static const logKey = 'lights.log.v1';

  /// Minutes after midnight.
  int lightsOutMin = 21 * 60;
  int greyMin = 21 * 60 + 30;
  int wakeMin = 5 * 60;
  bool greyOn = true;

  final Map<String, NightRecord> _log = {};
  AppDb? _db;
  Timer? _tick;
  bool _greyNow = false;

  /// The clock (tests set it).
  DateTime Function() now = DateTime.now;

  List<NightRecord> get nights => _log.values.toList()..sort((a, b) => a.date.compareTo(b.date));

  Future<void> load(AppDb db) async {
    _db = db;
    try {
      final s = (await db.getSnapshot(key))?.$1;
      if (s is Map) {
        lightsOutMin = (s['lightsOut'] as num?)?.toInt() ?? lightsOutMin;
        greyMin = (s['grey'] as num?)?.toInt() ?? greyMin;
        wakeMin = (s['wake'] as num?)?.toInt() ?? wakeMin;
        greyOn = s['greyOn'] != false;
      }
      final l = (await db.getSnapshot(logKey))?.$1;
      if (l is List) {
        for (final j in l) {
          final r = NightRecord.fromJson(j);
          if (r != null) _log[r.date] = r;
        }
      }
    } catch (_) {}
    _evaluate();
    if (!WidgetsBinding.instance.runtimeType.toString().contains('Test')) {
      _tick ??= Timer.periodic(const Duration(minutes: 1), (_) => _evaluate());
    }
    notifyListeners();
  }

  Future<void> set({int? lightsOut, int? grey, int? wake, bool? greyEnabled}) async {
    if (lightsOut != null) lightsOutMin = lightsOut;
    if (grey != null) greyMin = grey;
    if (wake != null) wakeMin = wake;
    if (greyEnabled != null) greyOn = greyEnabled;
    _evaluate();
    notifyListeners();
    try {
      await _db?.putSnapshot(key, {'lightsOut': lightsOutMin, 'grey': greyMin, 'wake': wakeMin, 'greyOn': greyOn});
    } catch (_) {}
  }

  static int _min(DateTime t) => t.hour * 60 + t.minute;

  /// Between [from] and [wakeMin], crossing midnight. Pure.
  static bool between(int m, int from, int wake) => from > wake ? (m >= from || m < wake) : (m >= from && m < wake);

  /// Night for notifications: after lights out, before wake.
  bool isNight(DateTime t) => between(_min(t), lightsOutMin, wakeMin);

  /// Grey for the UI: after the grey time, before wake.
  bool isGrey(DateTime t) => greyOn && between(_min(t), greyMin, wakeMin);
  bool get greyNow => _greyNow;

  /// A moment moved out of the night to the next wake time (for reminders he asked for by name).
  DateTime toMorning(DateTime t) {
    if (!isNight(t)) return t;
    var d = DateTime(t.year, t.month, t.day, wakeMin ~/ 60, wakeMin % 60);
    if (!d.isAfter(t)) d = d.add(const Duration(days: 1));
    return d;
  }

  /// The evening a moment belongs to: before wake it is the previous day's night.
  String eveningOf(DateTime t) => _ymd(_min(t) < wakeMin ? t.subtract(const Duration(days: 1)) : t);

  /// The app was used at [t] (resume, a tap, a note). Builds the nightly log.
  void active([DateTime? at]) {
    final t = at ?? now();
    final m = _min(t);
    if (m < wakeMin) {
      // Small hours: counts against last evening.
      final r = _log.putIfAbsent(eveningOf(t), () => NightRecord(eveningOf(t)));
      r.activeAfterLightsOut = true;
      r.lastAt = t;
    } else {
      // Daytime or evening: the morning's first use closes last night; the evening's use is this night's last.
      final last = _log.putIfAbsent(_ymd(t.subtract(const Duration(days: 1))), () => NightRecord(_ymd(t.subtract(const Duration(days: 1)))));
      last.firstAt ??= t;
      final tonight = _log.putIfAbsent(_ymd(t), () => NightRecord(_ymd(t)));
      tonight.lastAt = t;
      if (m >= lightsOutMin) tonight.activeAfterLightsOut = true;
    }
    _trim();
    _saveLater();
  }

  /// A night is kept when nothing happened between lights out and wake.
  bool kept(NightRecord r) => !r.activeAfterLightsOut;

  DateTime lightsOutAt(String date) {
    final d = DateTime.parse(date);
    return DateTime(d.year, d.month, d.day, lightsOutMin ~/ 60, lightsOutMin % 60);
  }

  DateTime wakeAt(String date) {
    final d = DateTime.parse(date).add(const Duration(days: 1));
    return DateTime(d.year, d.month, d.day, wakeMin ~/ 60, wakeMin % 60);
  }

  Duration restOf(NightRecord r) => r.rest(lightsOutAt(r.date), wakeAt(r.date));

  void _trim() {
    if (_log.length <= 120) return;
    final keys = _log.keys.toList()..sort();
    for (final k in keys.take(_log.length - 120)) {
      _log.remove(k);
    }
  }

  Timer? _save;
  void _saveLater() {
    _save?.cancel();
    if (WidgetsBinding.instance.runtimeType.toString().contains('Test')) return;
    _save = Timer(const Duration(seconds: 5), () async {
      try {
        await _db?.putSnapshot(logKey, [for (final r in nights) r.toJson()]);
      } catch (_) {}
    });
  }

  void _evaluate() {
    final g = isGrey(now());
    if (g != _greyNow) {
      _greyNow = g;
      notifyListeners();
    }
  }

  @visibleForTesting
  void resetForTest() {
    lightsOutMin = 21 * 60;
    greyMin = 21 * 60 + 30;
    wakeMin = 5 * 60;
    greyOn = true;
    _log.clear();
    _greyNow = false;
    now = DateTime.now;
  }
}

String hhmm(int m) => '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

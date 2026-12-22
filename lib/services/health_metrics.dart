/// BI26121006 (Sconl, 10 Dec 2026: "Is it possible to connect the isconl app with oraimo watch five lite for sleep
/// data and other health metrics? If so, please implement it."): sleep, steps and heart rate, read from Android
/// Health Connect.
///
/// The Oraimo Watch 5 Lite has no public SDK, so the app never talks to the watch. It reads Health Connect, the
/// phone's shared health store, which gets the watch's data when the Oraimo Health app (directly, or through Google
/// Fit) is allowed to write there. Any other watch or ring that writes to Health Connect works the same way.
///
/// Privacy (canon S-rules, least data): read only, never written back; only four daily figures leave the phone
/// (sleep minutes, deep and REM minutes, steps, resting heart rate), as gauges in the analytics day record, which
/// syncs through hub to his own tenant so the second phone sees them. Raw samples stay in Health Connect.
library;

import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:health/health.dart';

import '../data/analytics.dart' show Analytics;

/// Gauge keys in the analytics day record. Sleep is booked on the day he woke up.
class HealthGauge {
  static const sleep = 'g:sleep_min';
  static const deep = 'g:sleep_deep_min';
  static const rem = 'g:sleep_rem_min';
  static const steps = 'g:steps';
  static const restingHr = 'g:rhr';

  /// BI26121102: minute of the day he woke (the end of the night), for the "Up at 5:00" habit.
  static const wake = 'g:wake_min';
}

enum HealthAccess {
  /// Not Android (web, desktop, tests).
  unsupported,

  /// Health Connect is missing on this phone.
  notInstalled,

  /// Health Connect is there but needs an update from the Play Store.
  needsUpdate,

  /// Health Connect is ready; the app has not been allowed to read yet.
  needsPermission,
  ready,
}

/// One stretch of sleep as Health Connect reports it.
class SleepSegment {
  const SleepSegment(this.kind, this.from, this.to, {this.source = ''});
  final SleepKind kind;
  final DateTime from;
  final DateTime to;
  final String source;
  int get minutes => math.max(0, to.difference(from).inMinutes);
}

enum SleepKind { session, asleep, deep, light, rem, awake }

/// One night, booked on the day he woke up.
class SleepNight {
  const SleepNight({
    required this.wakeDay,
    required this.start,
    required this.end,
    required this.asleepMin,
    this.deepMin = 0,
    this.remMin = 0,
    this.lightMin = 0,
    this.awakeMin = 0,
    this.source = '',
  });
  final DateTime wakeDay;
  final DateTime start;
  final DateTime end;
  final int asleepMin;
  final int deepMin;
  final int remMin;
  final int lightMin;
  final int awakeMin;
  final String source;
}

/// Groups raw segments into nights. A night is the sleep that ends on a given day before 18:00 (an afternoon nap
/// after that is ignored for the night figure). Asleep time is the session minus awake time when a session exists,
/// else the sum of the stages.
@visibleForTesting
List<SleepNight> nightsFrom(List<SleepSegment> segs) {
  DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);
  final byDay = <DateTime, List<SleepSegment>>{};
  for (final s in segs) {
    if (!s.to.isAfter(s.from)) continue;
    if (s.to.hour >= 18) continue;
    byDay.putIfAbsent(dayOf(s.to), () => []).add(s);
  }
  final out = <SleepNight>[];
  for (final e in byDay.entries) {
    final list = e.value;
    int sum(SleepKind k) => list.where((s) => s.kind == k).fold(0, (a, s) => a + s.minutes);
    final sessions = list.where((s) => s.kind == SleepKind.session).toList();
    final deep = sum(SleepKind.deep), rem = sum(SleepKind.rem), light = sum(SleepKind.light);
    final awake = sum(SleepKind.awake), asleepPlain = sum(SleepKind.asleep);
    final staged = deep + rem + light + asleepPlain;
    int asleep;
    if (sessions.isNotEmpty) {
      final sessionMin = sessions.fold<int>(0, (a, s) => a + s.minutes);
      asleep = staged > 0 ? math.min(staged, sessionMin) : math.max(0, sessionMin - awake);
    } else {
      asleep = staged;
    }
    if (asleep <= 0) continue;
    final spans = sessions.isNotEmpty ? sessions : list;
    final start = spans.map((s) => s.from).reduce((a, b) => a.isBefore(b) ? a : b);
    final end = spans.map((s) => s.to).reduce((a, b) => a.isAfter(b) ? a : b);
    final source = list.map((s) => s.source).firstWhere((s) => s.isNotEmpty, orElse: () => '');
    out.add(SleepNight(
      wakeDay: e.key,
      start: start,
      end: end,
      asleepMin: asleep,
      deepMin: deep,
      remMin: rem,
      lightMin: light,
      awakeMin: awake,
      source: source,
    ));
  }
  out.sort((a, b) => a.wakeDay.compareTo(b.wakeDay));
  return out;
}

/// What one read found.
class HealthReading {
  const HealthReading({
    required this.nights,
    this.stepsToday,
    this.restingHr,
    this.avgHrToday,
    this.minHrToday,
    this.maxHrToday,
    this.sources = const {},
    required this.readAt,
  });
  final List<SleepNight> nights;
  final int? stepsToday;
  final int? restingHr;
  final int? avgHrToday;
  final int? minHrToday;
  final int? maxHrToday;
  final Set<String> sources;
  final DateTime readAt;

  bool get isEmpty => nights.isEmpty && stepsToday == null && restingHr == null && avgHrToday == null;
}

class HealthMetrics {
  HealthMetrics._();
  static final HealthMetrics instance = HealthMetrics._();

  static const _types = [
    HealthDataType.SLEEP_SESSION,
    HealthDataType.SLEEP_ASLEEP,
    HealthDataType.SLEEP_DEEP,
    HealthDataType.SLEEP_LIGHT,
    HealthDataType.SLEEP_REM,
    HealthDataType.SLEEP_AWAKE,
    HealthDataType.STEPS,
    HealthDataType.HEART_RATE,
    HealthDataType.RESTING_HEART_RATE,
  ];

  final Health _health = Health();
  bool _configured = false;

  /// The last good read this run, for the detail view.
  final ValueNotifier<HealthReading?> last = ValueNotifier(null);

  Future<void> _configure() async {
    if (_configured) return;
    await _health.configure();
    _configured = true;
  }

  bool get _android => !kIsWeb && Platform.isAndroid;

  Future<HealthAccess> access() async {
    if (!_android) return HealthAccess.unsupported;
    try {
      await _configure();
      final status = await _health.getHealthConnectSdkStatus();
      if (status == HealthConnectSdkStatus.sdkUnavailable) return HealthAccess.notInstalled;
      if (status == HealthConnectSdkStatus.sdkUnavailableProviderUpdateRequired) return HealthAccess.needsUpdate;
      final ok = await _health.hasPermissions(_types, permissions: _types.map((_) => HealthDataAccess.READ).toList());
      return ok == true ? HealthAccess.ready : HealthAccess.needsPermission;
    } catch (_) {
      return HealthAccess.notInstalled;
    }
  }

  /// Opens the Play Store page for Health Connect.
  Future<void> install() async {
    if (!_android) return;
    try {
      await _configure();
      await _health.installHealthConnect();
    } catch (_) {}
  }

  /// Shows Health Connect's own consent sheet for read access to sleep, steps and heart rate.
  Future<bool> connect() async {
    if (!_android) return false;
    try {
      await _configure();
      return await _health.requestAuthorization(_types,
          permissions: _types.map((_) => HealthDataAccess.READ).toList());
    } catch (_) {
      return false;
    }
  }

  static SleepKind? _kindOf(HealthDataType t) => switch (t) {
        HealthDataType.SLEEP_SESSION => SleepKind.session,
        HealthDataType.SLEEP_ASLEEP => SleepKind.asleep,
        HealthDataType.SLEEP_DEEP => SleepKind.deep,
        HealthDataType.SLEEP_LIGHT => SleepKind.light,
        HealthDataType.SLEEP_REM => SleepKind.rem,
        HealthDataType.SLEEP_AWAKE => SleepKind.awake,
        _ => null,
      };

  static int? _num(HealthDataPoint p) {
    final v = p.value;
    return v is NumericHealthValue ? v.numericValue.round() : null;
  }

  /// Reads the last [days] nights and today's figures, books them as gauges, and returns them. Null when the app
  /// cannot read (no Health Connect or no permission).
  Future<HealthReading?> read({int days = 8, Analytics? analytics}) async {
    if (await access() != HealthAccess.ready) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final from = today.subtract(Duration(days: days)).subtract(const Duration(hours: 6));
    try {
      final sleepTypes = _types.where((t) => _kindOf(t) != null).toList();
      final pts = await _health.getHealthDataFromTypes(types: sleepTypes, startTime: from, endTime: now);
      final sources = <String>{};
      final segs = <SleepSegment>[];
      for (final p in pts) {
        final k = _kindOf(p.type);
        if (k == null) continue;
        if (p.sourceName.isNotEmpty) sources.add(p.sourceName);
        segs.add(SleepSegment(k, p.dateFrom, p.dateTo, source: p.sourceName));
      }
      final nights = nightsFrom(segs);

      final steps = await _health.getTotalStepsInInterval(today, now);
      final hr = await _health.getHealthDataFromTypes(
          types: const [HealthDataType.HEART_RATE, HealthDataType.RESTING_HEART_RATE], startTime: today, endTime: now);
      final beats = <int>[];
      int? resting;
      DateTime? restingAt;
      for (final p in hr) {
        final v = _num(p);
        if (v == null || v <= 0) continue;
        if (p.sourceName.isNotEmpty) sources.add(p.sourceName);
        if (p.type == HealthDataType.RESTING_HEART_RATE) {
          if (restingAt == null || p.dateTo.isAfter(restingAt)) {
            resting = v;
            restingAt = p.dateTo;
          }
        } else {
          beats.add(v);
        }
      }
      final reading = HealthReading(
        nights: nights,
        stepsToday: steps,
        restingHr: resting,
        avgHrToday: beats.isEmpty ? null : (beats.reduce((a, b) => a + b) / beats.length).round(),
        minHrToday: beats.isEmpty ? null : beats.reduce(math.min),
        maxHrToday: beats.isEmpty ? null : beats.reduce(math.max),
        sources: sources,
        readAt: now,
      );
      _book(reading, today, analytics ?? Analytics.instance);
      last.value = reading;
      return reading;
    } catch (_) {
      return null;
    }
  }

  static void _book(HealthReading r, DateTime today, Analytics a) {
    for (final n in r.nights) {
      a.setGauge(n.wakeDay, HealthGauge.sleep, n.asleepMin);
      a.setGauge(n.wakeDay, HealthGauge.wake, n.end.hour * 60 + n.end.minute);
      if (n.deepMin > 0) a.setGauge(n.wakeDay, HealthGauge.deep, n.deepMin);
      if (n.remMin > 0) a.setGauge(n.wakeDay, HealthGauge.rem, n.remMin);
    }
    if (r.stepsToday != null) a.setGauge(today, HealthGauge.steps, r.stepsToday!);
    if (r.restingHr != null) a.setGauge(today, HealthGauge.restingHr, r.restingHr!);
  }
}

/// "7h 05m" from minutes; null stays null.
String? sleepLabel(int? minutes) {
  if (minutes == null || minutes <= 0) return null;
  return '${minutes ~/ 60}h ${(minutes % 60).toString().padLeft(2, '0')}m';
}

/// Last night and the average of the nights held (up to seven ending today), read from the gauges so it works
/// offline and on the second phone.
Future<({int? lastNight, int? avg7, List<double> trend})> sleepFromGauges(Analytics a, {DateTime? now}) async {
  final t = now ?? DateTime.now();
  final today = DateTime(t.year, t.month, t.day);
  final vals = <int?>[];
  for (var i = 6; i >= 0; i--) {
    vals.add(await a.gauge(today.subtract(Duration(days: i)), HealthGauge.sleep));
  }
  final held = vals.whereType<int>().where((v) => v > 0).toList();
  return (
    lastNight: vals.last,
    avg7: held.isEmpty ? null : (held.reduce((x, y) => x + y) / held.length).round(),
    trend: [for (final v in vals) (v ?? 0) / 60.0],
  );
}

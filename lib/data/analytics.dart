/// BI26112930: the app's own analytics, collected on the phone, offline, all the time.
///
/// Sconl, 29 Nov 2026: "make analytics through the whole app extremely granular, and always collecting and updating
/// even offline". Every space keeps counters and timers here: how often it is opened and which destination, how long
/// it is on screen (by the second), what was done in it (each write, sent or queued offline), notifications raised by
/// kind, minutes listened, app opens and foreground time, and an hour-of-day profile. One record per day, kept on the
/// device in the snapshot table (400 days), so every dashboard reads them with no network.
///
/// BI26112933: never lost. Each phone has a stable device id; the days it changed are pushed to hub (signal's
/// /analytics/days, append-only, merged by max per device, day and key), and every other device's days are pulled
/// back, so a new phone sees its whole history and the totals are this phone's days plus the others'. A day pushed
/// twice can never count twice: within a day each value only grows, and the server keeps the largest.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math show max;
import 'dart:math' show Random;

import 'package:flutter/widgets.dart';

import '../console/console_mode.dart' show ConsoleKeyValue;

/// BI26112933: the other devices' share of a day, summed, as pulled from the server.
String analyticsRemoteKey(DateTime d) => analyticsDayKey(d).replaceFirst('analytics.day.', 'analytics.remote.');

/// BI26121006: counters named `g:...` are gauges (a reading for the day, set rather than added).
bool isGaugeKey(String k) => k.startsWith('g:');

String analyticsDayKey(DateTime d) =>
    'analytics.day.${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// One day's numbers. Counters are whole events, timers are seconds, [hours] counts events by hour of day.
class AnalyticsDay {
  AnalyticsDay(this.date, {Map<String, int>? counts, Map<String, int>? seconds, List<int>? hours})
      : counts = counts ?? {},
        seconds = seconds ?? {},
        hours = hours ?? List<int>.filled(24, 0);

  final DateTime date;
  final Map<String, int> counts;
  final Map<String, int> seconds;
  final List<int> hours;

  int count(String k) => counts[k] ?? 0;
  int secs(String k) => seconds[k] ?? 0;

  /// Sum of counters whose name starts with [prefix], keyed by the rest of the name.
  Map<String, int> countsUnder(String prefix) => {
        for (final e in counts.entries)
          if (e.key.startsWith(prefix)) e.key.substring(prefix.length): e.value,
      };

  Map<String, int> secondsUnder(String prefix) => {
        for (final e in seconds.entries)
          if (e.key.startsWith(prefix)) e.key.substring(prefix.length): e.value,
      };

  void merge(AnalyticsDay o) {
    // BI26121006: a gauge (`g:` prefix, e.g. last night's sleep minutes) is a reading, not an event count, so two
    // sources of the same reading keep the larger rather than adding up.
    o.counts.forEach((k, v) => counts[k] = isGaugeKey(k) ? math.max(counts[k] ?? 0, v) : (counts[k] ?? 0) + v);
    o.seconds.forEach((k, v) => seconds[k] = (seconds[k] ?? 0) + v);
    for (var i = 0; i < 24; i++) {
      hours[i] += o.hours[i];
    }
  }

  bool get isEmpty => counts.isEmpty && seconds.isEmpty;

  Map<String, dynamic> toJson() => {'c': counts, 's': seconds, 'h': hours};

  static AnalyticsDay fromJson(DateTime date, Object? j) {
    final d = AnalyticsDay(date);
    if (j is! Map) return d;
    Map<String, int> ints(Object? m) =>
        m is Map ? {for (final e in m.entries) if (e.value is num) '${e.key}': (e.value as num).toInt()} : {};
    d.counts.addAll(ints(j['c']));
    d.seconds.addAll(ints(j['s']));
    final h = j['h'];
    if (h is List && h.length == 24) {
      for (var i = 0; i < 24; i++) {
        d.hours[i] = h[i] is num ? (h[i] as num).toInt() : 0;
      }
    }
    return d;
  }
}

/// A run of days, oldest first, with the sums dashboards want.
class AnalyticsWindow {
  AnalyticsWindow(this.days);
  final List<AnalyticsDay> days;

  AnalyticsDay get today => days.last;

  /// The last [n] days (or all held).
  AnalyticsWindow last(int n) => AnalyticsWindow(days.length <= n ? days : days.sublist(days.length - n));

  int count(String k) => days.fold(0, (a, d) => a + d.count(k));
  int secs(String k) => days.fold(0, (a, d) => a + d.secs(k));
  List<int> countSeries(String k) => [for (final d in days) d.count(k)];
  List<int> secsSeries(String k) => [for (final d in days) d.secs(k)];

  Map<String, int> countsUnder(String prefix) {
    final out = <String, int>{};
    for (final d in days) {
      d.countsUnder(prefix).forEach((k, v) => out[k] = (out[k] ?? 0) + v);
    }
    return out;
  }

  Map<String, int> secondsUnder(String prefix) {
    final out = <String, int>{};
    for (final d in days) {
      d.secondsUnder(prefix).forEach((k, v) => out[k] = (out[k] ?? 0) + v);
    }
    return out;
  }

  List<int> get hours {
    final h = List<int>.filled(24, 0);
    for (final d in days) {
      for (var i = 0; i < 24; i++) {
        h[i] += d.hours[i];
      }
    }
    return h;
  }

  /// Days in a row, ending today (or yesterday when today is still empty), where [active] holds.
  int streak(bool Function(AnalyticsDay d) active) {
    var i = days.length - 1;
    if (i >= 0 && !active(days[i])) i--;
    var n = 0;
    for (; i >= 0 && active(days[i]); i--) {
      n++;
    }
    return n;
  }

  int activeDays(bool Function(AnalyticsDay d) active) => days.where(active).length;
}

class Analytics extends ChangeNotifier {
  Analytics({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  static final Analytics instance = Analytics();

  final DateTime Function() _clock;
  ConsoleKeyValue? _store;
  final Map<String, AnalyticsDay> _pending = {};
  final Map<String, AnalyticsDay> _cache = {};
  Timer? _flush;
  final Map<String, DateTime> _running = {};

  static const keepDays = 400;

  bool get attached => _store != null;

  Future<void> attach(ConsoleKeyValue store) async {
    _store = store;
    // Widget tests must not leave a timer running; they flush by hand.
    if (WidgetsBinding.instance.runtimeType.toString().contains('Test')) return;
    _flush ??= Timer.periodic(const Duration(seconds: 20), (_) => flush());
  }

  AnalyticsDay _today() {
    final now = _clock();
    final key = analyticsDayKey(now);
    return _pending.putIfAbsent(key, () => AnalyticsDay(DateTime(now.year, now.month, now.day)));
  }

  /// One event: [name] is "space.open:calendar", "act:ledger", "notify:timeBlocks" and so on.
  void count(String name, [int n = 1]) {
    final d = _today();
    d.counts[name] = (d.counts[name] ?? 0) + n;
    d.hours[_clock().hour] += n;
    notifyListeners();
  }

  /// BI26121006: sets gauge [name] (must start with `g:`) on the day of [date] to [value]. Re-reading the same day
  /// replaces the value, so repeated reads never add up; the server keeps the largest per device, day and key.
  void setGauge(DateTime date, String name, int value) {
    assert(isGaugeKey(name));
    if (!isGaugeKey(name) || value < 0) return;
    final day = DateTime(date.year, date.month, date.day);
    final key = analyticsDayKey(day);
    final g = _gauges.putIfAbsent(key, () => {});
    if (g[name] == value) return;
    g[name] = value;
    _gaugeDates[key] = day;
    _cache.remove(key);
    notifyListeners();
  }

  final Map<String, Map<String, int>> _gauges = {};
  final Map<String, DateTime> _gaugeDates = {};

  /// Gauge [name] for [date] from this phone, falling back to the other phones' share; null when none has it.
  Future<int?> gauge(DateTime date, String name) async {
    final day = DateTime(date.year, date.month, date.day);
    final key = analyticsDayKey(day);
    final pending = _gauges[key]?[name];
    if (pending != null) return pending;
    final local = (await _read(key, day)).counts[name];
    if (local != null) return local;
    return (await _readRemote(day))?.counts[name];
  }

  void addSeconds(String name, int secs) {
    if (secs <= 0) return;
    final d = _today();
    d.seconds[name] = (d.seconds[name] ?? 0) + secs;
    notifyListeners();
  }

  /// Starts a timer under [name]; a second start of the same name is ignored.
  void start(String name) => _running.putIfAbsent(name, _clock);

  /// Stops it and books the seconds (capped at 4 hours, so a phone left on a screen overnight does not count).
  void stop(String name) {
    final from = _running.remove(name);
    if (from == null) return;
    final s = _clock().difference(from).inSeconds.clamp(0, 4 * 3600);
    addSeconds(name, s);
  }

  /// Stops every running timer (the app went to the background) and writes.
  Future<void> pauseAll() async {
    for (final k in _running.keys.toList()) {
      stop(k);
    }
    await flush();
  }

  // ---- the events the app raises ----

  String? _space;
  String? _spaceTab;

  /// A space came on screen at destination [tab]. Books the open, the destination, and starts its timer.
  void viewSpace(String space, String tab) {
    if (_space != space) {
      if (_space != null) stop('space.time:$_space');
      if (_spaceTab != null) stop('tab.time:$_spaceTab');
      _space = space;
      count('space.open:$space');
      start('space.time:$space');
    }
    final t = '$space/$tab';
    if (_spaceTab != t) {
      if (_spaceTab != null) stop('tab.time:$_spaceTab');
      _spaceTab = t;
      count('tab.open:$t');
      start('tab.time:$t');
    }
  }

  /// A write in [view]; [queued] when it waits in the outbox for a network.
  void action(String view, String label, {bool queued = false}) {
    count('act:$view');
    count('act.label:$label');
    if (queued) count('act.queued:$view');
  }

  // ---- reading ----

  /// The last [days] days, oldest first, today included, with what is not yet written merged in.
  Future<AnalyticsWindow> window(int days) async {
    final now = _clock();
    final today = DateTime(now.year, now.month, now.day);
    final out = <AnalyticsDay>[];
    for (var i = days - 1; i >= 0; i--) {
      final date = today.subtract(Duration(days: i));
      final key = analyticsDayKey(date);
      var stored = _cache[key];
      if (stored == null) {
        stored = await _read(key, date);
        if (i > 0) _cache[key] = stored; // past days do not change
      }
      final d = AnalyticsDay(date)..merge(stored);
      // BI26112933: the other devices' share of the day, as pulled from the server.
      final remote = await _readRemote(date);
      if (remote != null) d.merge(remote);
      final p = _pending[key];
      if (p != null) d.merge(p);
      _gauges[key]?.forEach((k, v) => d.counts[k] = v);
      if (i == 0) {
        for (final e in _running.entries) {
          d.seconds[e.key] = (d.seconds[e.key] ?? 0) + now.difference(e.value).inSeconds.clamp(0, 4 * 3600);
        }
      }
      out.add(d);
    }
    return AnalyticsWindow(out);
  }

  Future<AnalyticsDay> _read(String key, DateTime date) async {
    try {
      final raw = await _store?.read(key);
      if (raw == null) return AnalyticsDay(date);
      return AnalyticsDay.fromJson(date, jsonDecode(raw));
    } catch (_) {
      return AnalyticsDay(date);
    }
  }

  Future<AnalyticsDay?> _readRemote(DateTime date) async {
    final key = analyticsRemoteKey(date);
    if (_remoteCache.containsKey(key)) return _remoteCache[key];
    AnalyticsDay? d;
    try {
      final raw = await _store?.read(key);
      if (raw != null) d = AnalyticsDay.fromJson(date, jsonDecode(raw));
    } catch (_) {}
    _remoteCache[key] = d;
    return d;
  }

  final Map<String, AnalyticsDay?> _remoteCache = {};

  /// BI26121003: the other devices' timers for [date], summed, as last pulled (empty before the first pull).
  Future<Map<String, int>> remoteSeconds(DateTime date) async => (await _readRemote(date))?.seconds ?? const {};

  /// Writes what is pending into its day.
  Future<void> flush() async {
    final store = _store;
    if (store == null || (_pending.isEmpty && _gauges.isEmpty)) return;
    final batch = Map.of(_pending);
    _pending.clear();
    final gauges = Map.of(_gauges);
    _gauges.clear();
    final keys = {...batch.keys, ...gauges.keys};
    for (final key in keys) {
      final date = batch[key]?.date ?? _gaugeDates[key]!;
      final day = await _read(key, date);
      final p = batch[key];
      if (p != null) day.merge(p);
      gauges[key]?.forEach((k, v) => day.counts[k] = v);
      try {
        await store.write(key, jsonEncode(day.toJson()));
        _cache.remove(key);
        await _markDirty(key.substring('analytics.day.'.length));
      } catch (_) {
        if (p != null) _pending.putIfAbsent(key, () => AnalyticsDay(date)).merge(p);
        final g = gauges[key];
        if (g != null) _gauges.putIfAbsent(key, () => {}).addAll(g);
      }
    }
  }

  // ---- BI26112933: sync with the server ----

  static const _deviceKey = 'analytics.device';
  static const _dirtyKey = 'analytics.dirty';
  static const _pulledKey = 'analytics.pulledAt';

  /// This phone's id: random, made once, kept with the analytics.
  Future<String> deviceId() async {
    final store = _store;
    final have = await store?.read(_deviceKey);
    if (have != null && have.isNotEmpty) return have;
    final rnd = Random.secure();
    final id = 'd${List.generate(12, (_) => rnd.nextInt(36).toRadixString(36)).join()}';
    await store?.write(_deviceKey, id);
    return id;
  }

  Future<Set<String>> _dirty() async {
    try {
      final raw = await _store?.read(_dirtyKey);
      return raw == null ? <String>{} : (jsonDecode(raw) as List).map((e) => '$e').toSet();
    } catch (_) {
      return <String>{};
    }
  }

  Future<void> _markDirty(String day) async {
    final d = await _dirty();
    if (d.add(day)) await _store?.write(_dirtyKey, jsonEncode(d.toList()..sort()));
  }

  bool _syncing = false;

  /// Push this phone's changed days, then pull every other device's days. [get] and [post] are hub's JSON calls.
  /// Returns false (and keeps everything for next time) when the server cannot take it yet.
  Future<bool> sync({
    required Future<dynamic> Function(String path) get,
    required Future<dynamic> Function(String path, Map<String, dynamic> body) post,
  }) async {
    final store = _store;
    if (store == null || _syncing) return false;
    _syncing = true;
    try {
      await flush();
      final device = await deviceId();
      final dirty = await _dirty();
      if (dirty.isNotEmpty) {
        final days = <String, dynamic>{};
        for (final day in dirty) {
          final date = DateTime.tryParse(day);
          if (date == null) continue;
          days[day] = (await _read(analyticsDayKey(date), date)).toJson();
        }
        final res = await post('/api/analytics/days', {'device': device, 'days': days});
        if (res is! Map || res['ok'] != true || res['queued'] == true) return false;
        // Days written again while the push was in flight are marked again by flush, so nothing is dropped.
        final still = await _dirty()..removeAll(dirty);
        await store.write(_dirtyKey, jsonEncode(still.toList()..sort()));
      }
      final now = _clock();
      final last = DateTime.tryParse(await store.read(_pulledKey) ?? '');
      final since = (last == null ? now.subtract(const Duration(days: keepDays)) : last.subtract(const Duration(days: 2)));
      final sinceDay = analyticsDayKey(since).substring('analytics.day.'.length);
      final got = await get('/api/analytics/days?since=$sinceDay');
      if (got is! Map || got['devices'] is! Map) return false;
      final others = <String, AnalyticsDay>{};
      (got['devices'] as Map).forEach((dev, days) {
        if (dev == device || days is! Map) return;
        days.forEach((day, rec) {
          final date = DateTime.tryParse('$day');
          if (date == null) return;
          others.putIfAbsent('$day', () => AnalyticsDay(date)).merge(AnalyticsDay.fromJson(date, rec));
        });
      });
      for (final e in others.entries) {
        await store.write(analyticsRemoteKey(e.value.date), jsonEncode(e.value.toJson()));
      }
      _remoteCache.clear();
      await store.write(_pulledKey, now.toIso8601String());
      if (others.isNotEmpty) notifyListeners();
      return true;
    } catch (_) {
      return false;
    } finally {
      _syncing = false;
    }
  }

  @visibleForTesting
  void resetForTest() {
    _pending.clear();
    _gauges.clear();
    _gaugeDates.clear();
    _cache.clear();
    _remoteCache.clear();
    _running.clear();
    _space = null;
    _spaceTab = null;
    _store = null;
    _flush?.cancel();
    _flush = null;
  }
}

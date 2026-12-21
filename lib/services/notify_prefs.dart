/// BI26112929: one switch for every kind of notification the app raises, kept on the phone.
///
/// Sconl, 29 Nov 2026: "set up all kinds of notifications, have toggles for all of them". Every notification goes
/// through AlertService, and AlertService asks [NotifyPrefs.allows] first, so turning a kind off here stops it
/// everywhere (a scheduled one is cancelled at the next plan). The switches live in the Alerts space (the gear) and
/// are reached from Systems as well.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../console/console_mode.dart' show ConsoleKeyValue;

enum NotifyKind {
  agentAlerts('Agent alerts', 'Overdue work, late income, sync failures and other high-priority notices'),
  slateCloses('Slate closes', 'Each time a slate row is closed'),
  timeBlocks('Time blocks', 'As each block of your day starts'),
  dayClose('Day close', 'The end-of-day review'),
  clock('Clock', 'A clock entry the work-hours book could not take'),
  readiness('Readiness', 'Kit expiry reminders and missed check-in nudges'),
  weatherMorning('Morning weather', "Today's forecast for where you are"),
  weatherRain('Rain coming', 'When rain is likely in the next two hours'),
  habits('Habit reminders', 'At the times set on each habit, asking whether it is done'),
  focus('Focus session', 'When a focus session reaches its planned end'),
  reminders('Reminders', 'Things to do, repeating until checked off'),
  // BI26102009: off until Sconl turns it on.
  readLaterEvening('Read later', 'One evening note naming something you saved to read');

  /// Kinds that start off: a nudge nobody asked for is noise.
  static const offByDefault = {NotifyKind.readLaterEvening};

  const NotifyKind(this.label, this.detail);
  final String label;
  final String detail;
}

class NotifyPrefs extends ChangeNotifier {
  NotifyPrefs();
  static final NotifyPrefs instance = NotifyPrefs();

  static const _key = 'notify.prefs';
  static const leads = [0, 5, 10, 15];

  ConsoleKeyValue? _store;
  final Map<NotifyKind, bool> _on = {for (final k in NotifyKind.values) k: !NotifyKind.offByDefault.contains(k)};

  /// BI26102009: minute of the day the Read later nudge comes (20:00 by default).
  int readLaterMin = 20 * 60;

  /// Minutes before a block starts that its notification comes.
  int blockLeadMin = 5;

  /// Minute of the day the morning forecast comes (06:30 by default).
  int weatherMorningMin = 6 * 60 + 30;

  /// Weather for the phone's own place (coarse, rounded) instead of Nairobi.
  bool useLocation = true;

  /// Rain chance (percent) that counts as "rain coming".
  int rainThreshold = 60;

  bool loaded = false;

  bool allows(NotifyKind k) => _on[k] ?? true;

  Future<void> attach(ConsoleKeyValue store) async {
    _store = store;
    try {
      final raw = await store.read(_key);
      if (raw != null) applyJson(jsonDecode(raw));
    } catch (_) {
      // A damaged copy falls back to everything on.
    }
    loaded = true;
    notifyListeners();
  }

  @visibleForTesting
  void applyJson(Object? j) {
    if (j is! Map) return;
    final on = j['on'];
    if (on is Map) {
      for (final k in NotifyKind.values) {
        if (on[k.name] is bool) _on[k] = on[k.name] as bool;
      }
    }
    if (j['blockLeadMin'] is int && leads.contains(j['blockLeadMin'])) blockLeadMin = j['blockLeadMin'] as int;
    if (j['weatherMorningMin'] is int) weatherMorningMin = (j['weatherMorningMin'] as int).clamp(0, 1439);
    if (j['useLocation'] is bool) useLocation = j['useLocation'] as bool;
    if (j['readLaterMin'] is int) readLaterMin = (j['readLaterMin'] as int).clamp(0, 1439);
    if (j['rainThreshold'] is int) rainThreshold = (j['rainThreshold'] as int).clamp(10, 100);
  }

  Map<String, dynamic> toJson() => {
        'on': {for (final k in NotifyKind.values) k.name: allows(k)},
        'blockLeadMin': blockLeadMin,
        'weatherMorningMin': weatherMorningMin,
        'useLocation': useLocation,
        'rainThreshold': rainThreshold,
        'readLaterMin': readLaterMin,
      };

  Future<void> set(NotifyKind k, bool v) async {
    _on[k] = v;
    await _save();
  }

  Future<void> setAll(bool v) async {
    for (final k in NotifyKind.values) {
      _on[k] = v;
    }
    await _save();
  }

  Future<void> setBlockLead(int m) async {
    if (!leads.contains(m)) return;
    blockLeadMin = m;
    await _save();
  }

  Future<void> setWeatherMorning(int minuteOfDay) async {
    weatherMorningMin = minuteOfDay.clamp(0, 1439);
    await _save();
  }

  Future<void> setReadLaterTime(int minuteOfDay) async {
    readLaterMin = minuteOfDay.clamp(0, 1439);
    await _save();
  }

  Future<void> setUseLocation(bool v) async {
    useLocation = v;
    await _save();
  }

  int get onCount => NotifyKind.values.where(allows).length;

  Future<void> _save() async {
    notifyListeners();
    await _store?.write(_key, jsonEncode(toJson()));
  }
}

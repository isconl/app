import 'dart:convert';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../util/fmt.dart' as fmt;
import '../console/console_mode.dart' show ConsoleKeyValue;
import '../data/analytics.dart';
import 'close_feed.dart' show CloseNotice;
import 'notify_plans.dart' show PlannedNotice;
import 'lights_out.dart';
import 'notify_prefs.dart';
import 'habit_answers.dart';

export 'habit_answers.dart' show HabitAnswer, habitAnswerOf, reminderQueuePrefix;

/// System notifications for high-severity agent alerts discovered on sync.
/// No web implementation is registered for this plugin, so it stays quietly
/// unready there rather than throwing into main.dart's fire-and-forget init().
class AlertService {
  AlertService._();
  static final AlertService instance = AlertService._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// BI26100143: opens the Day close screen when its notification is tapped.
  void Function()? onDayClose;
  static const dayClosePayload = 'day-close';

  /// cx canon section 3: a read-grant request opens the approval sheet. Payload is cx-grant:<id>.
  void Function(String id)? onGrant;
  static const grantPayloadPrefix = 'cx-grant:';

  /// BI26100707: a missed check-in nudge opens that trip card. Payload is `trip:` plus the trip id.
  void Function(String id)? onTrip;
  static const tripPayloadPrefix = 'trip:';
  /// BI26101529: a slate-close notification was tapped. The argument is the row id, or empty for a group.
  void Function(String id)? onSlateRow;
  static const slateRowPayloadPrefix = 'slate-row:';
  static const _dayCloseBase = 9100;
  static const _dayCloseSlots = 16;
  static const _blockBase = 9500;
  static const _blockSlots = 32;
  static const _morningId = 9600;
  static const _rainId = 9601;
  static const _readLaterId = 9602;

  /// BI26112929: the per-kind switches. Every show and schedule below asks first.
  NotifyPrefs prefs = NotifyPrefs.instance;
  bool _on(NotifyKind k) {
    final on = prefs.allows(k);
    // BI26112930: every notification raised or planned, by kind; a switched-off one is counted as held back.
    Analytics.instance.count(on ? 'notify:${k.name}' : 'notify.off:${k.name}');
    return on;
  }

  Future<void> init({bool askPermission = true}) async {
    if (_ready || kIsWeb) return;
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    tzdata.initializeTimeZones();
    await _plugin.initialize(
      const InitializationSettings(android: android),
      onDidReceiveNotificationResponse: (r) {
        if (r.payload == dayClosePayload) onDayClose?.call();
        final p = r.payload ?? '';
        if (p.startsWith(grantPayloadPrefix)) onGrant?.call(p.substring(grantPayloadPrefix.length));
        if (p.startsWith(tripPayloadPrefix)) onTrip?.call(p.substring(tripPayloadPrefix.length));
        if (p.startsWith(slateRowPayloadPrefix)) onSlateRow?.call(p.substring(slateRowPayloadPrefix.length));
        if (p == blocksPayload || p == weatherPayload || p == focusPayload) onOpen?.call(p);
        if (p == readLaterPayload) onReadLater?.call();
        // BI26121102 / BI26121320: a habit reminder. Done ticks the habit for its day, Missed books it as missed; a
        // tap on the body opens Rhythm.
        if (p.startsWith(habitPayloadPrefix) || p.startsWith(reminderPayloadPrefixConst)) {
          final a = habitAnswerOf(p, r.actionId);
          if (a != null) onHabit?.call(a.habitId, a.date, a.answer);
        }
      },
      onDidReceiveBackgroundNotificationResponse: habitAnswerInBackground,
    );
    if (askPermission) {
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    }
    _ready = true;
  }

  /// BI26112929 (Sconl: the notifications must reach his watch): which agent alerts were already raised, kept on the
  /// phone so the app and the background task never raise the same one twice, across launches.
  ConsoleKeyValue? memory;
  static const _notifiedKey = 'alerts.notified';

  Future<List<Map<String, dynamic>>> _unraised(List<Map<String, dynamic>> fresh) async {
    final m = memory;
    if (m == null) return fresh;
    List<String> done;
    try {
      final raw = await m.read(_notifiedKey);
      done = raw == null ? <String>[] : (jsonDecode(raw) as List).map((e) => '$e').toList();
    } catch (_) {
      done = <String>[];
    }
    final out = [for (final n in fresh) if (!done.contains(fmt.s(n['ID']))) n];
    done.addAll(out.map((n) => fmt.s(n['ID'])));
    await m.write(_notifiedKey, jsonEncode(done.length > 500 ? done.sublist(done.length - 500) : done));
    return out;
  }

  Future<void> showAgentAlerts(List<Map<String, dynamic>> all) async {
    if (!_ready || !_on(NotifyKind.agentAlerts)) return;
    if (LightsOut.instance.isNight(DateTime.now())) return; // BI26121515: nothing between lights out and wake
    final fresh = await _unraised(all);
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'isconl_alerts',
        'Agent alerts',
        channelDescription: 'High-priority notices from the iSconl agent',
        importance: Importance.high,
        priority: Priority.high,
        color: Color.fromARGB(255, 0x3F, 0xB9, 0x50),
      ),
    );
    for (final n in fresh.take(3)) {
      final id = fmt.s(n['ID']).hashCode & 0x7fffffff;
      await _plugin.show(
        id,
        fmt.s(n['TITLE']).isEmpty ? 'iSconl' : fmt.s(n['TITLE']),
        fmt.truncate(fmt.s(n['BODY']), 180),
        details,
        payload: fmt.s(n['KIND']) == 'cx_grant' ? '$grantPayloadPrefix${fmt.s(n['GRANT_ID'])}' : null,
      );
    }
  }

  /// BI26101529: slate closes, on their own Android channel so they can be tuned in system settings. A group
  /// (three or more in one fetch) is one notification that expands to the list; a notice holding a
  /// sensitive row is private on the lock screen.
  Future<void> showSlateCloses(List<CloseNotice> notices) async {
    if (!_ready || !_on(NotifyKind.slateCloses)) return;
    if (LightsOut.instance.isNight(DateTime.now())) return; // BI26121515: nothing between lights out and wake
    for (final n in notices) {
      await _plugin.show(
        n.id,
        n.title,
        n.body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            'isconl_slate_closes',
            'Slate closes',
            channelDescription: 'A notification each time a slate row is closed',
            importance: Importance.defaultImportance,
            color: const Color.fromARGB(255, 0x3F, 0xB9, 0x50),
            visibility: n.private ? NotificationVisibility.private : NotificationVisibility.public,
            groupKey: 'isconl_slate_closes',
            styleInformation: n.grouped
                ? InboxStyleInformation(n.lines, contentTitle: n.title, summaryText: 'Slate')
                : BigTextStyleInformation(n.body),
          ),
        ),
        payload: n.payload,
      );
    }
  }

  /// BI26101528: the work-hours book refused a clock entry; one notification names the rule.
  Future<void> showClockRefused(String rule) async {
    if (!_ready || !_on(NotifyKind.clock)) return;
    await _plugin.show(
      9400,
      'Clock entry refused',
      rule,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'isconl_clock',
          'Clock',
          channelDescription: 'A clock entry the work-hours book could not take',
          importance: Importance.defaultImportance,
          color: Color.fromARGB(255, 0xD2, 0x99, 0x22),
        ),
      ),
    );
  }

  /// BI26100143: one notification per day at the review time for the next
  /// few days (rescheduled whenever the settings or the counts change). Each
  /// is a one-shot so a skipped weekend is simply not scheduled.
  Future<void> scheduleDayClose(List<DateTime> times, String body) async {
    if (!_ready) return;
    for (var i = 0; i < _dayCloseSlots; i++) {
      await _plugin.cancel(_dayCloseBase + i);
    }
    if (!_on(NotifyKind.dayClose)) return;
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'isconl_dayclose',
        'Day close',
        channelDescription: 'The end-of-day review',
        importance: Importance.defaultImportance,
        color: Color.fromARGB(255, 0x3F, 0xB9, 0x50),
      ),
    );
    var i = 0;
    for (final t in times.where((t) => !LightsOut.instance.isNight(t.toLocal())).take(_dayCloseSlots)) {
      await _plugin.zonedSchedule(
        _dayCloseBase + i++,
        'Close the day',
        body,
        tz.TZDateTime.from(t, tz.UTC),
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: dayClosePayload,
      );
    }
  }

  /// BI26120612: a reminder Sconl asked for in the chat. Its own channel, and never muted by a notification
  /// switch, since he asked for it by name. Replaces an earlier one with the same [id].
  Future<bool> scheduleReminder({required int id, required String body, required DateTime when}) async {
    if (!_ready) return false;
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'isconl_reminders',
        'Reminders',
        channelDescription: 'Reminders set from the chat',
        importance: Importance.max,
        priority: Priority.high,
      ),
    );
    await _plugin.cancel(id);
    // BI26121515: a reminder asked for by name still comes, at wake if it falls in the night.
    final at = LightsOut.instance.toMorning(when.toLocal());
    await _plugin.zonedSchedule(
      id,
      'Reminder',
      body,
      tz.TZDateTime.from(at.toUtc(), tz.UTC),
      details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
    return true;
  }

  /// BI26100707: one local notification at [when] on the device clock, so a kit
  /// expiry reminder or a missed check-in nudge needs no signal. Scheduling the
  /// same [id] again replaces the earlier one.
  Future<void> scheduleAt({
    required int id,
    required String title,
    required String body,
    required DateTime when,
    String? payload,
  }) async {
    if (!_ready) return;
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'isconl_readiness',
        'Readiness',
        channelDescription: 'Kit expiry reminders and missed check-in nudges',
        importance: Importance.max,
        priority: Priority.high,
        color: Color.fromARGB(255, 0xD2, 0x99, 0x22),
      ),
    );
    await _plugin.cancel(id);
    if (!_on(NotifyKind.readiness)) return;
    await _plugin.zonedSchedule(
      id,
      title,
      body,
      tz.TZDateTime.from(LightsOut.instance.toMorning(when.toLocal()).toUtc(), tz.UTC),
      details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: payload,
    );
  }

  /// BI26112929: the time-block starts for the next day, replacing the last plan. Off cancels them all.
  Future<void> scheduleBlocks(List<PlannedNotice> plan) async {
    if (!_ready) return;
    for (var i = 0; i < _blockSlots; i++) {
      await _plugin.cancel(_blockBase + i);
    }
    if (!_on(NotifyKind.timeBlocks)) return;
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'isconl_blocks',
        'Time blocks',
        channelDescription: 'As each block of the day starts',
        importance: Importance.high,
        priority: Priority.high,
        color: Color.fromARGB(255, 0x4A, 0x7F, 0xE8),
        category: AndroidNotificationCategory.reminder,
      ),
    );
    // Exact, so a block's notice comes on the minute (and on the watch with it); inexact if exact alarms are refused.
    var mode = AndroidScheduleMode.exactAllowWhileIdle;
    var i = 0;
    for (final n in plan.where((n) => !LightsOut.instance.isNight(n.at.toLocal())).take(_blockSlots)) {
      final id = _blockBase + i++;
      final at = tz.TZDateTime.from(n.at.toUtc(), tz.UTC);
      try {
        await _plugin.zonedSchedule(id, n.title, n.body, at, details, androidScheduleMode: mode, payload: blocksPayload);
      } catch (_) {
        mode = AndroidScheduleMode.inexactAllowWhileIdle;
        await _plugin.zonedSchedule(id, n.title, n.body, at, details, androidScheduleMode: mode, payload: blocksPayload);
      }
    }
  }

  static const blocksPayload = 'blocks';

  static const _lightsBase = 9660;

  /// BI26121515: the lights-out notice, the last thing of the day, for the next three evenings.
  Future<void> scheduleLightsOut() async {
    if (!_ready) return;
    for (var i = 0; i < 3; i++) {
      await _plugin.cancel(_lightsBase + i);
    }
    final lo = LightsOut.instance;
    final now = DateTime.now();
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'isconl_lights_out',
        'Lights out',
        channelDescription: 'The last notice of the day; nothing else until morning',
        importance: Importance.high,
        priority: Priority.high,
        color: Color.fromARGB(255, 0xA3, 0x71, 0xF7),
      ),
    );
    for (var i = 0; i < 3; i++) {
      final d = now.add(Duration(days: i));
      final at = DateTime(d.year, d.month, d.day, lo.lightsOutMin ~/ 60, lo.lightsOutMin % 60);
      if (!at.isAfter(now)) continue;
      await _plugin.zonedSchedule(
        _lightsBase + i,
        'Lights out',
        'That is the day. Phone down; iSconl stays quiet until ${hhmm(lo.wakeMin)}.',
        tz.TZDateTime.from(at.toUtc(), tz.UTC),
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }

  /// BI26112929: tomorrow's (or this morning's) forecast, at the chosen time. Null or off cancels it.
  Future<void> scheduleMorningWeather(PlannedNotice? n) async {
    if (!_ready) return;
    await _plugin.cancel(_morningId);
    if (n == null || !_on(NotifyKind.weatherMorning)) return;
    n = n.at.toLocal().isBefore(LightsOut.instance.toMorning(n.at.toLocal())) ? PlannedNotice(at: LightsOut.instance.toMorning(n.at.toLocal()), title: n.title, body: n.body) : n;
    await _plugin.zonedSchedule(
      _morningId,
      n.title,
      n.body,
      tz.TZDateTime.from(n.at.toUtc(), tz.UTC),
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'isconl_weather',
          'Weather',
          channelDescription: 'The morning forecast for where you are',
          importance: Importance.defaultImportance,
          color: Color.fromARGB(255, 0xF2, 0xCC, 0x60),
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: weatherPayload,
    );
  }

  static const weatherPayload = 'weather';
  static const readLaterPayload = 'read-later';

  /// BI26102009: the optional evening Read later nudge. Off by default; one at a time; never in the night (the
  /// lights-out hours), so a time set inside them simply does not fire.
  Future<void> scheduleReadLaterNudge(({DateTime at, String title, String body})? n) async {
    if (!_ready) return;
    await _plugin.cancel(_readLaterId);
    if (n == null || !_on(NotifyKind.readLaterEvening)) return;
    if (LightsOut.instance.isNight(n.at.toLocal())) return;
    await _plugin.zonedSchedule(
      _readLaterId,
      n.title,
      n.body,
      tz.TZDateTime.from(n.at.toUtc(), tz.UTC),
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'isconl_read_later',
          'Read later',
          channelDescription: 'One evening note naming something saved to read',
          importance: Importance.low,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: readLaterPayload,
    );
  }

  /// BI26112929: rain likely within two hours. Shown at once; the caller limits it to one every three hours.
  Future<void> showRainComing(String text, String place) async {
    if (!_ready || !_on(NotifyKind.weatherRain)) return;
    if (LightsOut.instance.isNight(DateTime.now())) return; // BI26121515: nothing between lights out and wake
    await _plugin.show(
      _rainId,
      'Rain coming',
      '$text $place.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'isconl_rain',
          'Rain coming',
          channelDescription: 'When rain is likely in the next two hours',
          importance: Importance.high,
          priority: Priority.high,
          color: Color.fromARGB(255, 0x58, 0xA6, 0xFF),
        ),
      ),
      payload: weatherPayload,
    );
  }

  /// Opens the screen a block or weather notification belongs to.
  void Function(String payload)? onOpen;

  /// BI26102009: a tap on the Read later nudge.
  void Function()? onReadLater;

  /// BI26121102 / BI26121320: a habit reminder was answered: the habit id, its day (yyyy-mm-dd), and the answer:
  /// `done`, `missed`, or null for a tap on the body.
  void Function(String habitId, String date, String? answer)? onHabit;
  static const habitPayloadPrefix = habitPayloadPrefixConst;
  static const habitDoneAction = habitDoneActionConst;
  static const habitMissedAction = habitMissedActionConst;
  static const focusPayload = 'focus';
  static const _habitBase = 9700;
  static const _habitSlots = 40;
  static const _focusId = 9690;

  /// BI26121102: the habit reminders for the next day and a half, replacing the last plan. Off cancels them all.
  /// [nudges] come from planHabitNudges: one asking reminder carries a Done button that ticks the habit.
  Future<void> scheduleHabitNudges(List<({DateTime at, String title, String body, String payload, bool ask})> nudges) async {
    if (!_ready) return;
    for (var i = 0; i < _habitSlots; i++) {
      await _plugin.cancel(_habitBase + i);
    }
    if (!_on(NotifyKind.habits)) return;
    var i = 0;
    for (final n in nudges.where((n) => !LightsOut.instance.isNight(n.at.toLocal())).take(_habitSlots)) {
      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          'isconl_habits',
          'Habit reminders',
          channelDescription: 'Asks whether a habit is done, at the times set on it',
          importance: Importance.high,
          priority: Priority.high,
          color: const Color.fromARGB(255, 0x3F, 0xB9, 0x50),
          // BI26121320 (Sconl, 13 Dec 2026): two one-word answers, taken without opening the app; the answer is
          // queued on the phone (habitAnswerInBackground) and booked through the outbox when the app next runs.
          actions: n.ask
              ? const [
                  AndroidNotificationAction(habitDoneAction, 'Done', cancelNotification: true),
                  AndroidNotificationAction(habitMissedAction, 'Missed', cancelNotification: true),
                ]
              : null,
        ),
      );
      await _plugin.zonedSchedule(
        _habitBase + i,
        n.title,
        n.body,
        tz.TZDateTime.from(n.at.toUtc(), tz.UTC),
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: n.payload,
      );
      i++;
    }
  }

  static const _reminderBase = 9800;
  static const _reminderSlots = 60;

  /// BI26121322: the reminder fires for the next day and a half, replacing the last plan. Each carries a Done
  /// button that checks the occurrence off (queued, like the habit answers, when the app is closed).
  Future<void> scheduleReminders(List<({DateTime at, String id, String title, String body, String day})> fires) async {
    if (!_ready) return;
    for (var i = 0; i < _reminderSlots; i++) {
      await _plugin.cancel(_reminderBase + i);
    }
    if (!_on(NotifyKind.reminders)) return;
    var i = 0;
    for (final f in fires.where((f) => !LightsOut.instance.isNight(f.at.toLocal())).take(_reminderSlots)) {
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'isconl_reminders',
          'Reminders',
          channelDescription: 'Things to do, repeating until checked off',
          importance: Importance.high,
          priority: Priority.high,
          color: Color.fromARGB(255, 0xD2, 0x99, 0x22),
          actions: [AndroidNotificationAction(reminderDoneActionConst, 'Done', cancelNotification: true)],
        ),
      );
      await _plugin.zonedSchedule(
        _reminderBase + i,
        f.title,
        f.body,
        tz.TZDateTime.from(f.at.toUtc(), tz.UTC),
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: '$reminderPayloadPrefixConst${f.id}:${f.day}',
      );
      i++;
    }
  }

  /// BI26121102: the alert at the planned end of a focus session; null cancels it (paused, stopped or switched off).
  Future<void> scheduleFocusEnd(DateTime? at, String intent) async {
    if (!_ready) return;
    await _plugin.cancel(_focusId);
    if (at == null || !_on(NotifyKind.focus)) return;
    final when = tz.TZDateTime.from(at.toUtc(), tz.UTC);
    final body = intent.isEmpty ? 'Time is up. Note what it produced.' : '$intent: time is up. Note what it produced.';
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'isconl_focus',
        'Focus session',
        channelDescription: 'When a focus session reaches its planned end',
        importance: Importance.max,
        priority: Priority.high,
      ),
    );
    try {
      await _plugin.zonedSchedule(_focusId, 'Focus session done', body, when, details,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle, payload: focusPayload);
    } catch (_) {
      await _plugin.zonedSchedule(_focusId, 'Focus session done', body, when, details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle, payload: focusPayload);
    }
  }

  Future<void> cancelId(int id) async {
    if (!_ready) return;
    await _plugin.cancel(id);
  }

  Future<void> cancelDayClose() async {
    if (!_ready) return;
    for (var i = 0; i < _dayCloseSlots; i++) {
      await _plugin.cancel(_dayCloseBase + i);
    }
  }
}

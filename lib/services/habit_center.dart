/// BI26121102: keeps the habits working while Rhythm is closed. Started once with the other notifications: it
/// replans the habit reminders whenever the habits, their log or the evidence change, ticks a habit when the evidence
/// meets it (sleep, wake time, steps, reading, focus), answers the reminder's Done button, and runs the focus
/// session's end alert.
library;

import 'dart:async';

import 'package:flutter/widgets.dart' show WidgetsBinding, WidgetsBindingObserver, AppLifecycleState;

import '../app_scope.dart';
import '../console/console_services.dart' show SnapshotKeyValue;
import '../data/analytics.dart';
import '../util/fmt.dart' as fmt;
import 'alerts.dart';
import 'habit_answers.dart' show drainHabitAnswers;
import 'come_back.dart';
import 'focus_session.dart';
import 'habit_plan.dart';
import 'health_metrics.dart';
import 'reminders.dart';

/// The evidence one analytics day holds.
DayEvidence evidenceOf(AnalyticsDay d) => DayEvidence(
      wakeMin: d.counts[EvidenceKeys.wake],
      sleepMin: d.counts[EvidenceKeys.sleep],
      steps: d.counts[EvidenceKeys.steps],
      studySecs: d.secondsUnder(EvidenceKeys.studyPrefix).values.fold(0, (a, b) => a + b),
      focusSecs: d.secs(EvidenceKeys.focus),
    );

/// Evidence by day (yyyy-mm-dd) for a window.
Map<String, DayEvidence> evidenceByDay(AnalyticsWindow w) => {for (final d in w.days) fmt.isoDate(d.date): evidenceOf(d)};

class HabitCenter {
  HabitCenter._();
  static final HabitCenter instance = HabitCenter._();

  AppServices? _s;
  Timer? _debounce;
  Timer? _tick;
  DateTime? _healthReadAt;
  final Set<String> _ticked = {};

  /// The latest evidence, for the Rhythm screens (refreshed on every replan).
  Map<String, DayEvidence> evidence = {};

  Future<void> start(AppServices s) async {
    if (_s != null) return;
    _s = s;
    final focus = FocusStore.instance;
    focus.onSchedule = (at, intent) => unawaited(AlertService.instance.scheduleFocusEnd(at, intent));
    focus.onHabitMet = (id, day) => unawaited(tick(id, fmt.isoDate(day)));
    await focus.attach(SnapshotKeyValue(s.db));
    AlertService.instance.onHabit = (id, date, answer) {
      if (answer != null) {
        unawaited(answerHabit(HabitAnswer(id, date, answer)));
      } else {
        AlertService.instance.onOpen?.call(AlertService.blocksPayload);
      }
    };
    // BI26121322: the reminders, kept on the phone, replanned whenever one changes.
    await ReminderStore.instance.attach(SnapshotKeyValue(s.db));
    ReminderStore.instance.addListener(_soon);
    ComeBackStore.instance.addListener(_soon);
    // BI26121320: answers given from the notification while the app was closed wait in a queue on the phone.
    WidgetsBinding.instance.addObserver(_Resume(() => unawaited(drainAnswers())));
    await drainAnswers();
    s.store.rhythm.addListener(_soon);
    // Not on every analytics change: raising a notification is itself counted there, which would loop. A quarter
    // hour is soon enough for reading time and steps to tick their habits and clear the reminders they answer.
    _tick ??= Timer.periodic(const Duration(minutes: 15), (_) => unawaited(replan()));
    await replan();
  }

  void _soon() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 4), () => unawaited(replan()));
  }

  /// Ticks [habitId] for [date] once, unless it is already logged.
  Future<void> tick(String habitId, String date) async {
    final s = _s;
    if (s == null || !_ticked.add('$habitId@$date')) return;
    final logs = fmt.m(fmt.m(s.store.rhythm.value)['logs']);
    if (fmt.b(fmt.m(logs[date])[habitId])) return;
    await s.mutations.toggleHabit(date: date, habitId: habitId, done: true);
  }

  /// BI26121320: books one notification answer through the outbox. Done ticks the habit; Missed writes it as
  /// missed for that day (logged false), which stops its reminders and counts in the habit's charts.
  Future<void> answerHabit(HabitAnswer a) async {
    final s = _s;
    if (s == null) return;
    // BI26121322: a reminder's Done from its notification.
    if (a.habitId.startsWith(reminderQueuePrefix)) {
      final day = DateTime.tryParse(a.date);
      if (a.answer == 'done' && day != null) {
        final id = a.habitId.substring(reminderQueuePrefix.length);
        if (id.startsWith(ComeBackStore.idPrefix)) {
          await ComeBackStore.instance.answer(id.substring(ComeBackStore.idPrefix.length), DateTime.now());
        } else {
          await ReminderStore.instance.checkOff(id, day);
        }
      }
      return;
    }
    Analytics.instance.count('habit.answer:${a.answer}');
    if (a.answer == 'done') return tick(a.habitId, a.date);
    if (a.answer == 'missed') {
      final logs = fmt.m(fmt.m(s.store.rhythm.value)['logs']);
      if (fmt.b(fmt.m(logs[a.date])[a.habitId])) return; // already kept: a late Missed does not undo it
      await s.mutations.toggleHabit(date: a.date, habitId: a.habitId, done: false);
    }
  }

  Future<void> drainAnswers() async {
    if (_s == null) return;
    List<HabitAnswer> queued;
    try {
      queued = await drainHabitAnswers();
    } catch (_) {
      return;
    }
    for (final a in queued) {
      await answerHabit(a);
    }
  }

  Future<void> replan() async {
    final s = _s;
    if (s == null) return;
    await drainAnswers();
    final now = DateTime.now();
    // The watch's figures, at most once an hour (Health Connect reads are not free).
    if (_healthReadAt == null || now.difference(_healthReadAt!) > const Duration(hours: 1)) {
      _healthReadAt = now;
      try {
        await HealthMetrics.instance.read();
      } catch (_) {}
    }
    final map = fmt.m(s.store.rhythm.value);
    final habits = fmt.lm(map['habits']);
    final logs = fmt.m(map['logs']);
    try {
      evidence = evidenceByDay(await Analytics.instance.window(3));
    } catch (_) {
      evidence = {};
    }
    // Evidence that meets a habit ticks it, today and yesterday (a night's sleep is booked the morning after).
    for (final back in [0, 1]) {
      final day = dayOf(now).subtract(Duration(days: back));
      final ev = evidence[fmt.isoDate(day)];
      if (ev == null) continue;
      for (final h in habits) {
        final id = fmt.s(h['id']);
        if (id.isEmpty || !dueOn(h, day) || loggedOn(logs, id, day)) continue;
        if (judged(h, ev) == true) await tick(id, fmt.isoDate(day));
      }
    }
    try {
      await AlertService.instance.scheduleReminders(planReminderFires([...ReminderStore.instance.items, ...ComeBackStore.instance.reminders(now)], now));
    } catch (_) {}
    final plan = planHabitNudges(habits, logs, now, evidence: evidence);
    await AlertService.instance.scheduleHabitNudges([
      for (final n in plan) (at: n.at, title: n.title, body: n.body, payload: n.payload, ask: n.ask),
    ]);
  }
}

class _Resume with WidgetsBindingObserver {
  _Resume(this.onResume);
  final void Function() onResume;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) onResume();
  }
}

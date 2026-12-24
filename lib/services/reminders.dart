/// BI26121322 (Sconl, 13 Dec 2026), architecture 20261213_canon_notes_architecture_isconl section 4: reminders are
/// their own kind beside events and key dates.
///
/// | Kind     | Renders as                         | Ends when             |
/// | Event    | a block in the time grid           | its time passes       |
/// | Key date | a marker on the day, the strip     | the day passes        |
/// | Reminder | a chip with a check circle         | he checks it off      |
///
/// A reminder fires at its first time and then keeps nagging at its interval (default 90 minutes, inside 08:00 to
/// 20:00) until that occurrence is checked off. Every reminder has an active switch: off means no notifications and
/// hidden from views, never deleted. Firing is local (works offline); the list lives on the phone and is queued for
/// the signal engine's `/reminders` once it exists (row filed for the server half).
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../console/console_mode.dart' show ConsoleKeyValue;

class ReminderItem {
  ReminderItem({
    required this.id,
    required this.title,
    required this.hour,
    required this.minute,
    this.weekdays = const [],
    this.once,
    this.nagMinutes = 90,
    this.checklist = const [],
    this.link = '',
    this.active = true,
    Map<String, List<int>>? checked,
    Set<String>? done,
  })  : checked = checked ?? {},
        done = done ?? {};

  final String id;
  String title;

  /// First fire time on a due day.
  int hour, minute;

  /// Due weekdays (1 Monday .. 7 Sunday). Empty with [once] null means daily.
  List<int> weekdays;

  /// A one-off reminder's day; null for a repeating one.
  DateTime? once;

  int nagMinutes;

  /// An optional checklist (the weekly review's six questions). The occurrence is done when every item is ticked.
  List<String> checklist;

  /// A tide issue or slate row this reminder is about (shown, and used to clear it once that is done).
  String link;
  bool active;

  /// Per occurrence (yyyy-mm-dd), the checklist items ticked.
  final Map<String, List<int>> checked;

  /// Occurrences checked off.
  final Set<String> done;

  static String dayKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  bool dueOn(DateTime day) {
    // BI26121525: a promise does not lapse. It stays due every day after its own until it is kept.
    if (once != null && link.startsWith('promise:') && !day.isBefore(once!)) return done.isEmpty || doneOn(day);
    if (once != null) return once!.year == day.year && once!.month == day.month && once!.day == day.day;
    return weekdays.isEmpty || weekdays.contains(day.weekday);
  }

  bool doneOn(DateTime day) => done.contains(dayKey(day));

  /// Ticks checklist item [i] for [day]; the occurrence is checked off once all are ticked.
  void tick(DateTime day, int i, bool on) {
    final k = dayKey(day);
    final l = {...(checked[k] ?? const <int>[])};
    on ? l.add(i) : l.remove(i);
    checked[k] = l.toList()..sort();
    if (checklist.isNotEmpty && l.length >= checklist.length) {
      done.add(k);
    } else {
      done.remove(k);
    }
  }

  bool tickedOn(DateTime day, int i) => (checked[dayKey(day)] ?? const []).contains(i);

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'hour': hour,
        'minute': minute,
        'weekdays': weekdays,
        if (once != null) 'once': dayKey(once!),
        'nagMinutes': nagMinutes,
        'checklist': checklist,
        'link': link,
        'active': active,
        'checked': checked,
        // Only the last 60 occurrences are kept.
        'done': (done.toList()..sort()).reversed.take(60).toList(),
      };

  static ReminderItem fromJson(Map<String, dynamic> j) => ReminderItem(
        id: '${j['id']}',
        title: '${j['title'] ?? ''}',
        hour: (j['hour'] as num?)?.toInt() ?? 9,
        minute: (j['minute'] as num?)?.toInt() ?? 0,
        weekdays: [for (final w in (j['weekdays'] as List? ?? const [])) (w as num).toInt()],
        once: j['once'] == null ? null : DateTime.tryParse('${j['once']}'),
        nagMinutes: (j['nagMinutes'] as num?)?.toInt() ?? 90,
        checklist: [for (final c in (j['checklist'] as List? ?? const [])) '$c'],
        link: '${j['link'] ?? ''}',
        active: j['active'] != false,
        checked: {
          for (final e in ((j['checked'] as Map?) ?? const {}).entries)
            '${e.key}': [for (final i in (e.value as List)) (i as num).toInt()],
        },
        done: {for (final d in (j['done'] as List? ?? const [])) '$d'},
      );
}

/// The two reminders the architecture seeds (section 4).
const weeklyLeverageQuestions = [
  'Outside messages: how many went out, and how many got a reply?',
  'Money: what came in, what is owed, and when?',
  'Products: what shipped, and what did a user touch?',
  'Time: how many hours went to my own work?',
  'Slips: what slipped, and why?',
  'One move: the one thing that changes next week.',
];

List<ReminderItem> seedReminders() => [
      ReminderItem(
        id: 'seed-byd-issue',
        title: "Write Tuesday's Before You Decide issue",
        hour: 9,
        minute: 0,
        weekdays: const [DateTime.friday],
        link: 'tide: next issue',
      ),
      ReminderItem(
        id: 'seed-leverage-review',
        title: 'Weekly leverage review',
        hour: 16,
        minute: 0,
        weekdays: const [DateTime.friday],
        checklist: weeklyLeverageQuestions,
      ),
    ];

/// One planned notification.
typedef ReminderFire = ({DateTime at, String id, String title, String body, String day});

/// The fires from [now] over [horizon]: each due, undone occurrence at its first time, then every [nagMinutes] while
/// inside [dayStart]..[dayEnd] hours. Inactive reminders never fire.
List<ReminderFire> planReminderFires(List<ReminderItem> items, DateTime now,
    {Duration horizon = const Duration(hours: 36), int dayStart = 8, int dayEnd = 20}) {
  final out = <ReminderFire>[];
  final today = DateTime(now.year, now.month, now.day);
  for (var d = 0; d < 3; d++) {
    final day = today.add(Duration(days: d));
    for (final r in items) {
      if (!r.active || !r.dueOn(day) || r.doneOn(day)) continue;
      var at = DateTime(day.year, day.month, day.day, r.hour, r.minute);
      final end = DateTime(day.year, day.month, day.day, dayEnd);
      final gap = Duration(minutes: r.nagMinutes < 15 ? 15 : r.nagMinutes);
      var n = 0;
      while (!at.isAfter(end)) {
        if (at.isAfter(now) && !at.isAfter(now.add(horizon)) && at.hour >= dayStart) {
          out.add((
            at: at,
            id: r.id,
            title: r.title,
            body: n == 0 ? 'Check it off once done.' : 'Still open. Check it off once done.',
            day: ReminderItem.dayKey(day),
          ));
        }
        n++;
        at = at.add(gap);
      }
    }
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out;
}

/// The phone's reminder list, kept in the snapshot store and seeded once.
class ReminderStore extends ChangeNotifier {
  ReminderStore._();
  static final instance = ReminderStore._();

  static const _key = 'reminders.v1';
  ConsoleKeyValue? _kv;
  List<ReminderItem> items = [];
  bool loaded = false;

  Future<void> attach(ConsoleKeyValue kv) async {
    _kv = kv;
    try {
      final raw = await kv.read(_key);
      if (raw != null && raw.isNotEmpty) {
        items = [for (final j in jsonDecode(raw) as List) ReminderItem.fromJson(Map<String, dynamic>.from(j as Map))];
      } else {
        items = seedReminders();
        await _save();
      }
    } catch (_) {
      items = seedReminders();
    }
    loaded = true;
    notifyListeners();
  }

  /// For tests: a store with given items and no persistence.
  @visibleForTesting
  void useForTest(List<ReminderItem> list) {
    items = list;
    loaded = true;
  }

  Future<void> _save() async {
    await _kv?.write(_key, jsonEncode([for (final r in items) r.toJson()]));
  }

  ReminderItem? byId(String id) {
    for (final r in items) {
      if (r.id == id) return r;
    }
    return null;
  }

  Future<void> update(void Function() change) async {
    change();
    notifyListeners();
    await _save();
  }

  Future<void> checkOff(String id, DateTime day, {bool on = true}) => update(() {
        final r = byId(id);
        if (r == null) return;
        final k = ReminderItem.dayKey(day);
        on ? r.done.add(k) : r.done.remove(k);
      });

  Future<void> setActive(String id, bool on) => update(() => byId(id)?.active = on);

  Future<void> tick(String id, DateTime day, int i, bool on) => update(() => byId(id)?.tick(day, i, on));

  Future<void> add(ReminderItem r) => update(() => items.add(r));

  Future<void> remove(String id) => update(() => items.removeWhere((r) => r.id == id));

  /// What shows today: active reminders due today, open first.
  List<ReminderItem> today(DateTime now) {
    final d = DateTime(now.year, now.month, now.day);
    final l = [for (final r in items) if (r.active && r.dueOn(d)) r];
    l.sort((a, b) => (a.doneOn(d) ? 1 : 0).compareTo(b.doneOn(d) ? 1 : 0));
    return l;
  }
}

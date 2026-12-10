/// BI26120612 (Sconl, 6 Dec 2026, note nhotx8v9gv9): a chat that acts. A sentence that asks for a reminder is done on
/// the phone itself, offline included: a local notification at the time asked for, and a task (queued in the outbox
/// when offline) so the reminder also lives in Work. First use: "remind me to send Giliana the documents tomorrow at 9"
/// and "remind me to remind Giliana about the follow-up on Friday".
///
/// Parsing is deterministic and has no clock or plugin, so it is tested on its own (test/chat_actions_test.dart).
library;

/// One reminder the chat understood.
class ChatReminder {
  const ChatReminder({required this.what, required this.at, required this.timeGiven});
  final String what;
  final DateTime at;

  /// False when no hour was said and the default (09:00, or an hour from now today) was used.
  final bool timeGiven;
}

const _weekdays = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];

/// Reads "remind me to X [when]" (also "remind me about X", "reminder: X", "set a reminder to X"). Null when the
/// sentence is not a reminder or names no usable time in the past/future sense (a time already gone today moves to
/// tomorrow).
ChatReminder? parseReminder(String input, DateTime now) {
  var t = input.trim().replaceAll(RegExp(r'\s+'), ' ');
  final lead = RegExp(r'^(?:please\s+)?(?:remind me (?:to|about|that)\s+|set (?:a )?reminder (?:to|for)\s+|reminder:\s*|remind me\s+)',
      caseSensitive: false);
  final m = lead.firstMatch(t);
  if (m == null) return null;
  t = t.substring(m.end).trim();
  if (t.isEmpty || RegExp(r'^(?:to|about|that)$', caseSensitive: false).hasMatch(t)) return null;

  DateTime? day;
  int? hour, minute;
  Duration? inDelta;

  // "in 20 minutes", "in 2 hours", "in 3 days"
  final rel = RegExp(r'\bin (\d{1,3}|an?|one) (minute|min|hour|hr|day)s?\b', caseSensitive: false);
  final rm = rel.firstMatch(t);
  if (rm != null) {
    final nRaw = rm.group(1)!.toLowerCase();
    final n = nRaw == 'a' || nRaw == 'an' || nRaw == 'one' ? 1 : int.parse(nRaw);
    final unit = rm.group(2)!.toLowerCase();
    inDelta = unit.startsWith('min')
        ? Duration(minutes: n)
        : unit.startsWith('h')
            ? Duration(hours: n)
            : Duration(days: n);
    t = (t.substring(0, rm.start) + t.substring(rm.end)).trim();
  }

  // "at 9", "at 9:30", "at 3pm", "at 15:00", "9am"
  final at = RegExp(r'\b(?:at\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\b(?!\s*(?:minute|min|hour|hr|day))', caseSensitive: false);
  for (final am in at.allMatches(t)) {
    final hasAt = am.group(0)!.toLowerCase().startsWith('at');
    final hasMer = am.group(3) != null;
    final hasColon = am.group(2) != null;
    if (!hasAt && !hasMer && !hasColon) continue; // a bare number is not a time
    var h = int.parse(am.group(1)!);
    final mi = int.tryParse(am.group(2) ?? '') ?? 0;
    final mer = am.group(3)?.toLowerCase();
    if (mer == 'pm' && h < 12) h += 12;
    if (mer == 'am' && h == 12) h = 0;
    if (h > 23 || mi > 59) continue;
    hour = h;
    minute = mi;
    t = (t.substring(0, am.start) + t.substring(am.end)).trim();
    break;
  }

  final base = DateTime(now.year, now.month, now.day);
  final lower = t.toLowerCase();
  final dayWord = RegExp(r'\b(?:on\s+)?(today|tonight|tomorrow|' + _weekdays.join('|') + r')\b', caseSensitive: false);
  final dm = dayWord.firstMatch(lower);
  if (dm != null) {
    final w = dm.group(1)!;
    if (w == 'today') {
      day = base;
    } else if (w == 'tonight') {
      day = base;
      hour ??= 20;
      minute ??= 0;
    } else if (w == 'tomorrow') {
      day = base.add(const Duration(days: 1));
    } else {
      final target = _weekdays.indexOf(w) + 1; // DateTime.monday == 1
      var diff = (target - now.weekday) % 7;
      if (diff == 0) diff = 7;
      day = base.add(Duration(days: diff));
    }
    t = (t.substring(0, dm.start) + t.substring(dm.end)).trim();
  }

  t = t.replaceAll(RegExp(r'\s+(?:on|at|by)$', caseSensitive: false), '').replaceAll(RegExp(r'[\s,.;]+$'), '').trim();
  if (t.isEmpty) return null;
  final what = t[0].toUpperCase() + t.substring(1);

  if (inDelta != null) return ChatReminder(what: what, at: now.add(inDelta), timeGiven: true);

  final timeGiven = hour != null;
  DateTime when;
  if (day == null) {
    if (hour == null) {
      when = now.add(const Duration(hours: 1));
    } else {
      when = base.add(Duration(hours: hour, minutes: minute ?? 0));
      if (!when.isAfter(now)) when = when.add(const Duration(days: 1));
    }
  } else {
    when = day.add(Duration(hours: hour ?? 9, minutes: minute ?? 0));
    if (!when.isAfter(now)) when = now.add(const Duration(hours: 1));
  }
  return ChatReminder(what: what, at: when, timeGiven: timeGiven);
}

/// "Fri 12 Dec, 09:00", for the chat's confirmation line.
String describeWhen(DateTime at, DateTime now) {
  const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final hm = '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
  final today = DateTime(now.year, now.month, now.day);
  final d = DateTime(at.year, at.month, at.day);
  final days = d.difference(today).inDays;
  if (days == 0) return 'today, $hm';
  if (days == 1) return 'tomorrow, $hm';
  return '${wd[at.weekday - 1]} ${at.day} ${mo[at.month - 1]}, $hm';
}

/// The notification id for a reminder: stable per text and time, inside the range the plugin accepts, and away from
/// the block (1000s) and readiness ids.
int reminderId(ChatReminder r) => 500000 + ('${r.what}|${r.at.toIso8601String()}'.hashCode & 0x3FFFF);

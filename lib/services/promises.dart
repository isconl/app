/// BI26121525 (Sconl, 15 Dec 2026: "reminders for everyone I promise anything, and logged to their file in isocial...
/// so that I never miss anything"). A promise is a one-off reminder that does not lapse: it is due on its day and every
/// day after until it is kept. Making and keeping one are both logged to the person's file in circle.
library;

import 'reminders.dart';

const promisePrefix = 'promise:';

class PromiseEntry {
  const PromiseEntry(this.item);
  final ReminderItem item;

  List<String> get _p => item.link.split(':');
  String get personId => _p.length > 2 ? _p.sublist(2).join(':') : '';

  /// True when he made it; false when it was made to him.
  bool get mine => _p.length > 1 && _p[1] == 'me';
  String get what => item.title.contains(': ') ? item.title.substring(item.title.indexOf(': ') + 2) : item.title;
  DateTime get due => item.once ?? DateTime(2000);
  bool get kept => item.done.isNotEmpty;

  int daysLeft(DateTime now) => due.difference(DateTime(now.year, now.month, now.day)).inDays;
}

ReminderItem newPromise({required String personId, required String name, required String what, required DateTime due, required bool mine, required DateTime now}) => ReminderItem(
      id: '$promisePrefix${now.microsecondsSinceEpoch}',
      title: mine ? 'Promised $name: $what' : 'Ask $name: $what',
      hour: 9,
      minute: 0,
      once: DateTime(due.year, due.month, due.day),
      nagMinutes: 240,
      link: '$promisePrefix${mine ? 'me' : 'them'}:$personId',
    );

/// Everyone's promises, or one person's: open ones soonest first, then the kept.
List<PromiseEntry> promisesOf(List<ReminderItem> items, {String? personId}) {
  final l = [for (final r in items) if (r.link.startsWith(promisePrefix)) PromiseEntry(r)].where((p) => personId == null || p.personId == personId).toList();
  return l..sort((a, b) => a.kept != b.kept ? (a.kept ? 1 : -1) : a.due.compareTo(b.due));
}

/// The line logged to the person's file.
String promiseLine(String what, DateTime due, {required bool mine}) => '${mine ? 'I promised' : 'They promised'}: $what, by ${ReminderItem.dayKey(due)}';

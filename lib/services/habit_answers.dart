/// BI26121320 (Sconl, 13 Dec 2026: "for each notification, let us have two buttons, one for I did and one for I
/// missed... the input has to be logged and used for analysis and displayed in the charts").
///
/// The notification's Done and Missed buttons answer without opening the app. Android runs the answer in a
/// background isolate with no app state, so it is only written to a small queue file here; HabitCenter drains the
/// queue whenever the app runs (start, resume, every replan) and books each answer through the outbox, so it syncs.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:path_provider/path_provider.dart';

const habitPayloadPrefixConst = 'habit:';
const habitDoneActionConst = 'habit_done';
const habitMissedActionConst = 'habit_missed';

/// BI26121322: a reminder notification's payload is `reminder:<id>:<yyyy-mm-dd>`; its one button checks it off. Its
/// answer rides the same queue with the habit id written `r:<id>`.
const reminderPayloadPrefixConst = 'reminder:';
const reminderDoneActionConst = 'reminder_done';
const reminderQueuePrefix = 'r:';

class HabitAnswer {
  const HabitAnswer(this.habitId, this.date, this.answer);
  final String habitId;

  /// yyyy-mm-dd
  final String date;

  /// `done`, `missed`, or null (the body was tapped).
  final String? answer;

  Map<String, dynamic> toJson() => {'habitId': habitId, 'date': date, 'answer': answer};
  static HabitAnswer? fromJson(Map<String, dynamic> j) {
    final id = '${j['habitId'] ?? ''}', date = '${j['date'] ?? ''}';
    if (id.isEmpty || date.isEmpty) return null;
    final a = j['answer'];
    return HabitAnswer(id, date, a == 'done' || a == 'missed' ? a as String : null);
  }
}

/// The answer a notification response carries, or null when it is not a habit reminder.
HabitAnswer? habitAnswerOf(String payload, String? actionId) {
  if (payload.startsWith(reminderPayloadPrefixConst)) {
    final parts = payload.substring(reminderPayloadPrefixConst.length).split(':');
    if (parts.length != 2 || parts[0].isEmpty) return null;
    return HabitAnswer('$reminderQueuePrefix${parts[0]}', parts[1], actionId == reminderDoneActionConst ? 'done' : null);
  }
  if (!payload.startsWith(habitPayloadPrefixConst)) return null;
  final parts = payload.substring(habitPayloadPrefixConst.length).split(':');
  if (parts.length != 2 || parts[0].isEmpty) return null;
  final answer = switch (actionId) {
    habitDoneActionConst => 'done',
    habitMissedActionConst => 'missed',
    _ => null,
  };
  return HabitAnswer(parts[0], parts[1], answer);
}

/// The queue file, one JSON answer per line. [dir] is for tests.
Future<File> habitAnswerQueue({Directory? dir}) async {
  final d = dir ?? await getApplicationSupportDirectory();
  return File('${d.path}/habit_answers.jsonl');
}

Future<void> queueHabitAnswer(HabitAnswer a, {Directory? dir}) async {
  final f = await habitAnswerQueue(dir: dir);
  await f.writeAsString('${jsonEncode(a.toJson())}\n', mode: FileMode.append, flush: true);
}

/// Every queued answer, oldest first, and the queue emptied.
Future<List<HabitAnswer>> drainHabitAnswers({Directory? dir}) async {
  final f = await habitAnswerQueue(dir: dir);
  if (!await f.exists()) return const [];
  final lines = await f.readAsLines();
  await f.writeAsString('', flush: true);
  final out = <HabitAnswer>[];
  for (final l in lines) {
    if (l.trim().isEmpty) continue;
    try {
      final a = HabitAnswer.fromJson(jsonDecode(l) as Map<String, dynamic>);
      if (a != null && a.answer != null) out.add(a);
    } catch (_) {}
  }
  return out;
}

/// The background entry point for a notification button pressed while the app is not running.
@pragma('vm:entry-point')
void habitAnswerInBackground(NotificationResponse r) async {
  final a = habitAnswerOf(r.payload ?? '', r.actionId);
  if (a == null || a.answer == null) return;
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await queueHabitAnswer(a);
  } catch (_) {}
}

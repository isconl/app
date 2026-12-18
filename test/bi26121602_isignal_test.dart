// BI26121602: the busiest-day card, server reminders in the reminders card, and the voice note type.
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/note_attachments.dart';
import 'package:isconl/ui/views/isignal_dashboard.dart';
import 'package:isconl/ui/widgets/reminders_card.dart';

void main() {
  test('the busiest day is named today, tomorrow or by weekday', () {
    final wed = DateTime(2026, 12, 16, 9);
    expect(busiestDayName(wed, 0), 'Today');
    expect(busiestDayName(wed, 1), 'Tomorrow');
    expect(busiestDayName(wed, 3), 'Saturday');
  });

  test('the busiest of the next seven days, not the month', () {
    final n = SignalNumbers({}, const [], DateTime(2026, 12, 16));
    expect(n.busiestWeekCount, 0);
  });

  test('server reminders are the unseen task, calendar and date notices, newest first', () {
    final answer = {
      'notifications': [
        {'ID': 'a', 'SOURCE': 'tasks', 'STATUS': 'new', 'TITLE': 'Due today: deck', 'TS': '2026-12-16T05:00:00Z'},
        {'ID': 'b', 'SOURCE': 'calendar', 'STATUS': 'seen', 'TITLE': 'Today: call'},
        {'ID': 'c', 'SOURCE': 'github', 'STATUS': 'new', 'TITLE': 'CI failed'},
        {'ID': 'd', 'SOURCE': 'dates', 'STATUS': 'new', 'TITLE': 'Mum - tomorrow', 'TS': '2026-12-16T06:00:00Z'},
      ],
    };
    expect(serverReminders(answer).map((n) => n['ID']), ['d', 'a']);
    expect(serverReminders(null), isEmpty);
  });

  test('voice notes are audio', () {
    expect(NoteAttachments.isAudio('notes/attachments/2026/12/x_voice_1.m4a'), isTrue);
    expect(NoteAttachments.isAudio('notes/attachments/2026/12/x_photo.jpg'), isFalse);
  });
}

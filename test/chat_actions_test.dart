// BI26120612: reminders from the chat are parsed on the phone, with no clock or plugin.
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/chat_actions.dart';

void main() {
  final now = DateTime(2026, 12, 10, 14, 30); // a Thursday

  test('the Giliana reminders read as Sconl said them', () {
    final a = parseReminder('remind me to send Giliana the documents tomorrow at 9', now)!;
    expect(a.what, 'Send Giliana the documents');
    expect(a.at, DateTime(2026, 12, 11, 9));
    expect(a.timeGiven, isTrue);
    final b = parseReminder('Remind me to remind Giliana about the follow-up on Friday', now)!;
    expect(b.what, 'Remind Giliana about the follow-up');
    expect(b.at, DateTime(2026, 12, 11, 9));
    expect(b.timeGiven, isFalse);
  });

  test('times, relative times and weekdays', () {
    expect(parseReminder('remind me to call mum at 3pm', now)!.at, DateTime(2026, 12, 10, 15));
    expect(parseReminder('remind me to call mum at 9:15', now)!.at, DateTime(2026, 12, 11, 9, 15), reason: 'gone today, so tomorrow');
    expect(parseReminder('remind me in 20 minutes to stretch', now)!.at, DateTime(2026, 12, 10, 14, 50));
    expect(parseReminder('remind me to stretch in 2 hours', now)!.what, 'Stretch');
    expect(parseReminder('remind me to pay rent on monday at 8am', now)!.at, DateTime(2026, 12, 14, 8));
    expect(parseReminder('remind me to buy 2 books', now)!.what, 'Buy 2 books', reason: 'a bare number is not a time');
  });

  test('a sentence that is not a reminder is left to the agent', () {
    expect(parseReminder('what is on my calendar tomorrow', now), isNull);
    expect(parseReminder('remind me to', now), isNull);
  });

  test('the confirmation reads plainly', () {
    expect(describeWhen(DateTime(2026, 12, 11, 9), now), 'tomorrow, 09:00');
    expect(describeWhen(DateTime(2026, 12, 14, 8), now), 'Mon 14 Dec, 08:00');
  });
}

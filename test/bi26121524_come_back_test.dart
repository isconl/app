// BI26121524: a Come Back line becomes a day, a weekday that repeats, or something only he can see happen.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/come_back.dart';
import 'package:isconl/services/reminders.dart' show planReminderFires;
import 'package:isconl/theme.dart';
import 'package:isconl/ui/widgets/come_back_card.dart';

void main() {
  final written = DateTime(2026, 12, 14); // a Monday
  ComeBackWhen p(String s, {DateTime? w}) => parseComeBack(s, written: w ?? written);

  test('dates, with the year worked out', () {
    expect(p('Reread on Friday 18 December, before the report.').date, DateTime(2026, 12, 18));
    expect(p('24 December, before the holidays start.').date, DateTime(2026, 12, 24));
    expect(p('Reread on 5 January.').date, DateTime(2027, 1, 5));
  });

  test('weekdays count from the day the module was written, and need one', () {
    expect(p('Reread Monday night, before the call.').date, DateTime(2026, 12, 21));
    expect(p('Reread on Wednesday evening, at the check.').date, DateTime(2026, 12, 16));
    expect(parseComeBack('Reread on Wednesday evening.').event, isTrue);
  });

  test('every Friday until January repeats and stops', () {
    final i = ComeBackItem(course: 'c', file: '20261214_x.md', title: 'T', line: 'Reread every Friday until January.', rev: '1');
    expect(i.occurrence(DateTime(2026, 12, 18)), DateTime(2026, 12, 18));
    expect(i.occurrence(DateTime(2026, 12, 23)), isNull);
    expect(i.occurrence(DateTime(2027, 1, 1)), isNull);
  });

  test('whenever and the first time are his to call', () {
    for (final s in ['Reread whenever the seat starts to sting.', 'Reread every time you bring someone in.', 'Reread the first night you catch yourself starting late.', 'Reread when they answer.']) {
      expect(p(s).event, isTrue, reason: s);
    }
  });

  test('the line is read from the module', () {
    expect(comeBackLine('# T\n\n**{return} Come Back:** Reread on Monday.\n\n**{link} Next Module:** x'), 'Reread on Monday.');
    expect(comeBackLine('# T'), '');
  });

  final now = DateTime(2026, 12, 18, 7);
  Future<ComeBackStore> store() async {
    final s = ComeBackStore();
    final text = {
      'talk/20261214_a.md': '# Dated One\n\n**{return} Come Back:** Reread on Friday 18 December.',
      'talk/20261214_b.md': '# Event One\n\n**{return} Come Back:** Reread when they answer.',
      'talk/20261214_c.md': '# No Line',
    };
    await s.scan({for (final k in text.keys) k: 'r1'}, (c, f) async => text['$c/$f']!);
    return s;
  }

  test('due on its day with one notification, then gone once answered; an event comes back when it happens', () async {
    final s = await store();
    expect(s.due(now.subtract(const Duration(days: 1))), isEmpty);
    expect(s.due(now).map((i) => i.title), ['Dated One']);
    final fires = planReminderFires(s.reminders(now), now);
    expect(fires.map((f) => (f.title, f.at)), [('Come back to Dated One', DateTime(2026, 12, 18, 8))]);
    await s.answer('talk/20261214_a.md', now);
    expect(s.due(now), isEmpty);
    expect(s.reminders(now), isEmpty);
    await s.happened('talk/20261214_b.md', now);
    expect(s.due(now).map((i) => i.title), ['Event One']);
    expect(s.waiting(now), isEmpty);
  });

  testWidgets('the card shows what is due, and the waiting list brings one back', (t) async {
    final s = await store();
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: ComeBackCard(store: s, now: () => now))));
    expect(find.text('Come back today'), findsOneWidget);
    await t.tap(find.byKey(const Key('come-back-waiting')));
    await t.pumpAndSettle();
    await t.tap(find.text('It happened'));
    await t.pumpAndSettle();
    expect(s.due(now), hasLength(2));
    expect(t.takeException(), isNull);
  });
}

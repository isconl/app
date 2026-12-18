// BI26121506: a career timeline on every dossier.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/dossier.dart';
import 'package:isconl/ui/widgets/dossier_card.dart';

void main() {
  test('career bullets parse in both written forms, newest first, the current role leading', () {
    final d = parseDossier('''
# Dossier: Test Person
summary: Builds markets from nothing.

## Career
- 2014 – 2018 · Analyst · Acme Bank · Nairobi
- 2018–2022: Manager, Globex (Dubai)
- 2022 – present · Partner · Initech · Dubai — leads the Gulf desk
- somewhere along the way she taught
''');
    expect(d.summary, 'Builds markets from nothing.');
    expect(d.career.map((c) => c.role), ['Partner', 'Manager', 'Analyst']);
    final now = d.career.first;
    expect(now.current, isTrue);
    expect(now.org, 'Initech');
    expect(now.place, 'Dubai');
    expect(now.note, 'leads the Gulf desk');
    expect(d.career[1].place, 'Dubai');
    expect(d.career[1].org, 'Globex');
    expect(d.career[2].fromYear, '2014');
    expect(d.career[2].toYear, '2018');
    expect(d.sections.single.body, contains('somewhere along the way'), reason: 'an undated line is kept as prose, never lost');
  });

  test('"Role at Org" and month-year ranges parse', () {
    final c = parseCareerLine('Mar 2020 to Jun 2023: Head of Sales at WABBA (Dubai)')!;
    expect(c.role, 'Head of Sales');
    expect(c.org, 'WABBA');
    expect(c.place, 'Dubai');
    expect(c.fromYear, '2020');
    expect(c.toYear, '2023');
    expect(parseCareerLine('no year here'), isNull);
  });

  test("the coordinator's fenced career JSON parses, null dates kept as undated, never hidden", () {
    final d = parseDossier('''
## 2a. CAREER TIMELINE
```career
[
  {"role": "Partner", "org": "Initech", "from": "2022-03-01", "to": null, "place": "Dubai", "current": true, "note": "Gulf desk"},
  {"role": "Manager", "org": "Globex", "from": "2018-01-01", "to": "2022-02-01", "place": "Dubai"},
  {"role": "Volunteer", "org": "Red Cross", "from": null, "to": null, "place": "Nairobi"}
]
```
''');
    expect(d.career.map((c) => c.role), ['Partner', 'Manager', 'Volunteer']);
    expect(d.career.first.current, isTrue);
    expect(d.career[1].current, isFalse);
    expect(d.career[1].toYear, '2022');
    expect(d.career.last.undated, isTrue);
    expect(d.career.last.current, isFalse, reason: 'an unknown end on a past role is not current');
    expect(d.sections, isEmpty);
  });

  testWidgets('an undated role reads "date not on record"', (t) async {
    final d = parseDossier('## Career\n```career\n[{"role": "Volunteer", "org": "Red Cross", "from": null, "to": null, "current": false}]\n```\n');
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: CareerTimeline(steps: d.career)))));
    expect(find.text('Volunteer'), findsOneWidget);
    expect(find.text('date not on record'), findsOneWidget);
  });

  test('a contact with no dossier file gets one from its people row, nothing invented', () {
    final d = dossierFromPerson({'NAME': 'Olive', 'CIRCLE': 'professional', 'GROUP': 'candidates', 'ROLE': '-', 'CHANNEL': 'WhatsApp', 'REMEMBER': 'prefers mornings', 'lastTouch': '2026-12-14'});
    expect(d.glance, ['Circle: professional', 'Group: candidates', 'Channel: WhatsApp', 'Remember: prefers mornings', 'Last touch: 2026-12-14']);
    expect(d.career, isEmpty);
  });

  testWidgets('the timeline draws every role, the current one marked NOW', (t) async {
    final d = parseDossier('## Career\n- 2022 – present · Partner · Initech · Dubai\n- 2018 – 2022 · Manager · Globex\n');
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: CareerTimeline(steps: d.career)))));
    expect(find.text('Partner'), findsOneWidget);
    expect(find.text('Manager'), findsOneWidget);
    expect(find.text('NOW'), findsOneWidget);
    expect(find.text('2 roles'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}

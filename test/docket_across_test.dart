// BI26121304 (Sconl, 13 Dec 2026): Docket's Entities, Work and People read circle, slate, deck and hold for every
// engagement. Synthetic data only: this repo is public.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/data/hold_data.dart';
import 'package:isconl/ui/views/channel_subs.dart' show DeckStudio;
import 'package:isconl/ui/views/docket_across.dart';
import 'package:isconl/ui/views/docket_engagement.dart';

final _now = DateTime(2026, 12, 13, 9);
const _acme = DocketEngagement('acme', 'Acme Global');

Map<String, dynamic> _p(String id, {String group = 'acme', String role = '-', String org = '', Object? last, int? due}) => {
      'ID': id,
      'NAME': 'Person $id',
      'GROUP': group,
      'CIRCLE': 'professional',
      'ROLE': role,
      'ORG': org,
      'TAGS': '-',
      'lastTouch': ?last,
      'dueIn': ?due,
    };

final _circle = {
  'people': [
    _p('a', role: 'Partner at Northwind Legal', last: '2026-12-10', due: -2),
    _p('b', role: 'Head of M&A (Contoso Capital)', last: '2026-12-12'),
    _p('c', org: 'Northwind Legal', role: 'Associate', last: '2026-11-01'),
    _p('d', role: 'Team (acme)'),
    _p('e', group: 'other', role: 'Partner at Elsewhere Ltd'),
    _p('f', role: 'Lead at Acme Global'),
  ],
};

Widget _wrap(Widget w) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w)));

void main() {
  group('orgOfPerson', () {
    test('ORG wins, then "at X", then a capitalised bracket; an engagement tag in brackets is not an org', () {
      expect(orgOfPerson({'ORG': 'Fabrikam', 'ROLE': 'CFO at Other'}), 'Fabrikam');
      expect(orgOfPerson({'ORG': '-', 'ROLE': 'Partner at Northwind Legal'}), 'Northwind Legal');
      expect(orgOfPerson({'ROLE': 'Head of M&A (Contoso Capital)'}), 'Contoso Capital');
      expect(orgOfPerson({'ROLE': 'Team (viva/wabba)'}), isNull);
      expect(orgOfPerson({'ROLE': '-'}), isNull);
      expect(orgOfPerson({}), isNull);
    });
  });

  test('organisations: only the engagement\'s people, most people first, the client itself left out', () {
    final orgs = docketOrgs(_acme, _circle, _now);
    expect(orgs.map((o) => o.name), ['Northwind Legal', 'Contoso Capital']);
    expect(orgs.first.people, 2);
  });

  test('people: due first, then most recently touched, untouched last', () {
    final ps = docketPeople(_acme, _circle, _now);
    expect(ps.map((p) => p.name), ['Person a', 'Person b', 'Person c', 'Person d', 'Person f']);
    expect(ps.first.dueIn, -2);
    expect(ps.first.org, 'Northwind Legal');
  });

  test('last contact in plain words', () {
    expect(lastContactWords(null, _now), 'no contact logged');
    expect(lastContactWords(DateTime(2026, 12, 13, 7), _now), 'today');
    expect(lastContactWords(DateTime(2026, 12, 12), _now), 'yesterday');
    expect(lastContactWords(DateTime(2026, 12, 8), _now), '5 d ago');
    expect(lastContactWords(DateTime(2026, 11, 15), _now), '4 wk ago');
  });

  test('deck documents and hold entries are matched by key or distinctive name word, newest first', () {
    final studio = DeckStudio.parse({
      'drafts': [
        {'id': '1', 'title': 'Acme offer sheet', 'updatedAt': 1797000000},
        {'id': '2', 'title': 'Global market note', 'updatedAt': 1797100000},
        {'id': '3', 'title': 'Weekly report for ACME', 'updatedAt': 1797200000},
        {'id': '4', 'title': 'Acmeville trip', 'updatedAt': 1797300000},
      ],
    });
    expect(docketDeckDocs(_acme, studio).map((d) => d.id), ['4', '3', '1']);
    final hold = [
      HoldEntry(path: 'recording-acme-call', name: 'recording-20261125_acme_call', isFolder: true, modified: DateTime(2026, 11, 25)),
      HoldEntry(path: 'x/acme_brief.pdf', name: 'acme_brief.pdf', isFolder: false, modified: DateTime(2026, 12, 5)),
      HoldEntry(path: 'old', name: 'acme_old.pdf', isFolder: false, trashed: true),
      HoldEntry(path: 'music', name: 'music', isFolder: true),
    ];
    expect(docketHoldDocs(_acme, hold).map((e) => e.path), ['x/acme_brief.pdf', 'recording-acme-call']);
  });

  test('hold entries fall back to the archive top level when search is not served', () async {
    final api = _NoSearchHold([HoldEntry(path: 'a', name: 'acme_a', isFolder: true)]);
    final got = await docketHoldEntries(api, ['acme']);
    expect(got.single.path, 'a');
  });

  testWidgets('work section: rows, deck and hold listed; empty states name the source', (t) async {
    await t.pumpWidget(_wrap(DocketWorkSection(
      name: 'Acme Global',
      rows: [
        {'id': 'BX1', 'type': 'build', 'title': 'Build the thing', 'status': 'ready'},
        {'id': 'BX2', 'type': 'plan', 'title': 'Decide the thing', 'status': 'blocked', 'blockedOn': ['sconl:decision']},
      ],
      deck: const [],
      hold: [HoldEntry(path: 'p', name: 'acme_brief.pdf', isFolder: false)],
    )));
    expect(find.text('Open in slate (2)'), findsOneWidget);
    expect(find.text('Decide the thing'), findsOneWidget);
    expect(find.text('waits on you'), findsOneWidget);
    expect(find.text('No deck document names Acme Global.'), findsOneWidget);
    expect(find.byKey(const Key('docket-hold-p')), findsOneWidget);
  });

  testWidgets('work section: an unreachable slate says so instead of spinning', (t) async {
    await t.pumpWidget(_wrap(const DocketWorkSection(name: 'Acme Global', rows: null, rowsError: 'slate could not be reached', deck: [], hold: [])));
    expect(find.text('slate could not be reached'), findsOneWidget);
    expect(find.text('No folder or file in hold names Acme Global yet.'), findsOneWidget);
  });

  testWidgets('people section lists role, organisation and last contact; empty names the tags', (t) async {
    await t.pumpWidget(_wrap(Column(children: [
      DocketPeopleSection(name: 'Acme Global', people: docketPeople(_acme, _circle, _now), now: _now),
      DocketPeopleSection(name: 'Empty Co', people: const [], now: _now),
    ])));
    expect(find.text('ACME GLOBAL (5)'), findsOneWidget);
    expect(find.textContaining('Partner at Northwind Legal · last contact 3 d ago'), findsOneWidget);
    expect(find.text('2 d overdue'), findsOneWidget);
    expect(find.textContaining('Nobody in circle is tagged Empty Co yet'), findsOneWidget);
  });

  testWidgets('entity card shows the client, counts and its organisations', (t) async {
    await t.pumpWidget(_wrap(DocketEntityCard(
      engagement: _acme,
      orgs: docketOrgs(_acme, _circle, _now),
      people: 5,
      openRows: 41,
      documents: 3,
    )));
    expect(find.text('Acme Global'), findsOneWidget);
    expect(find.text('41 open rows'), findsOneWidget);
    expect(find.text('2 organisations'), findsOneWidget);
    expect(find.byKey(const Key('docket-org-Northwind Legal')), findsOneWidget);
    expect(find.text('2 people'), findsOneWidget);
  });
}

class _NoSearchHold extends FakeHoldApi {
  _NoSearchHold(this.top);
  final List<HoldEntry> top;
  @override
  Future<List<HoldEntry>> search(String q, {int limit = 60}) async => throw HoldException('not served');
  @override
  Future<HoldPage> list(String path, {HoldSort sort = HoldSort.name, bool descending = false, String? cursor, int limit = 100}) async => HoldPage(top);
}

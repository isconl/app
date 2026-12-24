// BI26121108: iArchitect reads the practice engine, the leads funnel, slate and the record; nothing invented.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/ui/views/iarchitect.dart';
import 'package:slate_ui/slate_ui.dart' show RowSummary;

import 'support/test_services.dart';

const _overview = {
  'practices': [
    {
      'slug': 'decide',
      'name': 'Decision Support',
      'branch': 'architect',
      'status': 'closed',
      'gate': {'leavesWithWork': 2, 'leavesNeeded': 3, 'offerDrafted': true},
      'leaves': [
        {'leaf': 'audit', 'name': 'Decision audit', 'works': 2, 'visibility': 'private'},
        {'leaf': 'room', 'name': 'Decision room', 'works': 1, 'visibility': 'present'},
      ],
    },
    {
      'slug': 'systems',
      'name': 'Systems Design',
      'branch': 'engineer',
      'status': 'open',
      'gate': {'leavesWithWork': 3, 'leavesNeeded': 3, 'offerDrafted': true},
      'leaves': [
        {'leaf': 'map', 'name': 'System map', 'works': 4, 'visibility': 'public'},
      ],
    },
    {
      'slug': 'brand',
      'name': 'Brand Systems',
      'branch': 'designer',
      'status': 'closed',
      'gate': {'leavesWithWork': 0, 'leavesNeeded': 3, 'offerDrafted': false},
      'leaves': [],
    },
  ],
};
const _content = {
  'entries': [
    {'practice': 'decide', 'leaf': 'audit', 'workTitles': ['Board pack review'], 'consent': 'yes'},
  ],
};

void main() {
  test('practices parse with gates, works, titles and consent', () {
    final ps = parseArchitectPractices(_overview, _content);
    expect(ps, hasLength(3));
    final d = ps.first;
    expect(d.open, isFalse);
    expect(d.works, 3);
    expect(d.gateMet, isFalse);
    expect(d.blocker, '2 of 3 leaves have a work');
    expect(d.leaves.first.titles, ['Board pack review']);
    expect(d.leaves.first.consent, 'yes');
    expect(ps[1].gateMet, isTrue);
    expect(ps[2].blocker, '0 of 3 leaves have a work and the offer is not written');
    expect(ps[2].progress, 0);
  });

  test('next to open is the closed practice closest to its gate', () {
    final s = ArchitectSummary(practices: parseArchitectPractices(_overview, _content), funnel: null, rows: null, recordLead: '', missing: const []);
    expect(s.openPractices, 1);
    expect(s.works, 7);
    expect(s.nextToOpen?.slug, 'decide');
  });

  test('rows group by type in working order, by priority, closed rows dropped', () {
    RowSummary r(String id, String type, int p, [String status = 'ready']) =>
        RowSummary(id: id, project: 'sconl', type: type, title: id, status: status, priority: p);
    final g = groupArchitectRows([r('B2', 'build', 2), r('P1', 'plan', 3), r('B1', 'build', 1), r('W1', 'work', 1, 'done')]);
    expect(g.map((e) => e.key), ['plan', 'build']);
    expect(g[1].value.map((e) => e.id), ['B1', 'B2']);
  });

  test('the record lead is the first Current State paragraph, plain', () {
    const doc = '# SCONL\n\n## Current State\n\n*Replaced on each update.*\n\n**4 Dec 2026.** WhatsApp read in `full`.\n\nOlder.';
    expect(architectRecordLead(doc), '4 Dec 2026. WhatsApp read in full.');
    expect(architectRecordLead('no state here'), '');
  });

  testWidgets('Overview draws the practice dashboard from the engine and leads', (t) async {
    t.view.physicalSize = const Size(900, 2600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final services = (await t.runAsync(() => buildTestServices(ScriptedApi({
          '/api/practice/overview': _overview,
          '/api/practice/content': _content,
          '/api/practice/leads': {
            'funnel': {
              'total': {'enquiries': 4, 'bookings': 2, 'proposals': 1, 'won': 1, 'lost': 0},
            },
          },
          '/api/slate/rows': {
            'rows': [
              {'id': 'PS1', 'project': 'sconl', 'type': 'plan', 'title': 'Price the diagnostic', 'status': 'ready'},
            ],
          },
          '/api/slate/docs/': {'text': '## Current State\n\nThe home page is live on staging.'},
        }))))!;
    await t.pumpWidget(AppScope(
      services: services,
      child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: SingleChildScrollView(child: ArchitectOverview()))),
    ));
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump(const Duration(milliseconds: 300));
    }
    expect(find.byKey(const Key('iarchitect-dashboard')), findsOneWidget);
    expect(find.text('Decision Support'), findsOneWidget);
    expect(find.byKey(const Key('iarchitect-record')), findsOneWidget);
    expect(find.textContaining('Not answering'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 11));
  });
}

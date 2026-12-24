// BI26122354: iArc's money is what the ledger recorded, matched to a tool by name, never guessed and never converted.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/services/practice_money.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/ui/views/iarchitect.dart';

import 'support/test_services.dart';

Map<String, dynamic> tx(String date, num amount, {String cat = '', String desc = '', String cur = 'KES', String type = 'income'}) =>
    {'ID': '$date$amount', 'DATE': date, 'TYPE': type, 'AMOUNT': '$amount', 'CURRENCY': cur, 'CATEGORY': cat, 'DESCRIPTION': desc};

final finance = {
  'currency': 'KES',
  'incomes': {
    'expectedMonthly': 1000,
    'streams': [
      {'ID': 'i1', 'NAME': 'Retainer', 'STATUS': 'active', 'received': 400, 'overdue': false},
      {'ID': 'i2', 'NAME': 'Hosting', 'STATUS': 'active', 'received': 0, 'overdue': true},
      {'ID': 'i3', 'NAME': 'Old one', 'STATUS': 'paused', 'received': 0, 'overdue': true},
    ],
  },
};
final income = {
  'items': [
    tx('2026-12-03', 400, desc: 'QSail site for a cafe'),
    tx('2026-12-04', 100, cat: 'consulting'),
    tx('2026-11-20', 250, desc: 'salary'),
    tx('2026-11-21', 90, cur: 'EUR', desc: 'QTide seat'),
    tx('2025-12-31', 999, desc: 'too old'),
    tx('2026-12-05', 777, type: 'expense', desc: 'deck'),
  ],
};

void main() {
  final now = DateTime(2026, 12, 24);

  test('a source is a whole word, so a name inside another word never counts', () {
    expect(incomeSource('Malaria fund'), otherSource);
    expect(incomeSource('Paid for DECK work'), 'QDeck');
    expect(incomeSource('Diagnostic, first client'), practiceSource);
    expect(incomeSource('sailing trip'), otherSource);
    expect(incomeSource(''), otherSource);
  });

  test('twelve months, by source, other currencies apart, expenses and older entries left out', () {
    final m = PracticeMoney.from(finance: finance, income: income, now: now);
    expect(m.months.first, '2026-01');
    expect(m.months.last, '2026-12');
    expect(m.thisMonth, 500);
    expect(m.lastMonth, 250);
    expect(m.year, 750);
    expect(m.bySource, {'QSail': 400.0, practiceSource: 100.0, otherSource: 250.0});
    expect(m.fromTools, 400);
    expect(m.otherCurrencies, {'EUR': 90.0});
    expect(m.received, 400);
    expect(m.late, ['Hosting']);
  });

  test('nothing answered is unknown, not zero', () {
    expect(PracticeMoney.from(finance: null, income: null, now: now).known, isFalse);
  });

  testWidgets('iArc shows income, its sources and every tool, and opens offline from the copy', (t) async {
    t.view.physicalSize = const Size(430, 4200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final services = (await t.runAsync(() => buildTestServices(ScriptedApi({
          '/api/finance/summary': finance,
          '/api/finance/transactions': income,
          '/api/practice/overview': {'practices': []},
          '/api/slate/rows?project=sail': {
            'rows': [
              {'id': 'BV1', 'project': 'sail', 'type': 'build', 'title': 'x', 'status': 'ready'},
            ],
          },
        }))))!;
    await t.pumpWidget(AppScope(
      services: services,
      child: MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: ArchitectOverview(now: () => now)))),
    ));
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('INCOME THIS MONTH'), findsOneWidget);
    expect(find.byKey(const Key('iarc-income-chart')), findsOneWidget);
    expect(find.byKey(const Key('iarc-sources')), findsOneWidget);
    for (final tool in practiceTools) {
      expect(find.byKey(Key('iarc-tool-${tool.project}')), findsOneWidget);
    }
    expect(find.text('1 open'), findsOneWidget);
    expect(find.textContaining('Late: Hosting'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 11));
  });
}

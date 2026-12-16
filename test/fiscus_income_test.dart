// BI26121390: QFloat income by stream and product from fiscus, the settlement check, and the empty state.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/ui/widgets/fiscus_income.dart';

import 'console/test_services.dart';

const _sum = {
  'currency': 'KES',
  'period': '2026-12',
  'streams': [
    {'id': 'practice', 'label': 'Practice', 'total': 12000, 'products': []},
    {
      'id': 'products', 'label': 'Products',
      'products': [
        {'id': 'deck', 'label': 'Deck', 'plans': 0, 'support': 1500, 'beta': {'seats': 14, 'cap': 100}},
        {'id': 'slate', 'label': 'Slate', 'plans': 30000, 'support': 0},
      ],
    },
  ],
  'settlement': [
    {'id': 'acc-till-head', 'label': 'Head office till', 'balance': 3400},
  ],
};

void main() {
  setUpAll(initSqfliteForTests);

  test('streams sort largest first; a missing total is the sum of its products', () {
    final s = IncomeStream.listFrom(_sum);
    expect(s.map((x) => x.id), ['products', 'practice']);
    expect(s.first.total, 31500);
    expect(s.first.products.first.seats, 14);
  });

  testWidgets('products, beta seats and the settlement beside the SMS balance', (t) async {
    final svc = (await t.runAsync(() => buildTestServices(online: true)))!;
    final snap = svc.store.of('fiscusIncome', '/api/fiscus/income/summary')..value = _sum;
    await t.pumpWidget(AppScope(
      services: svc,
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FiscusIncomeCard(snapshot: snap, accounts: const [{'ID': 'acc-till-head', 'BALANCE': '3000'}]),
          ),
        ),
      ),
    ));
    await t.pump();
    expect(find.byKey(const Key('fiscus-product-products-deck')), findsOneWidget);
    expect(find.text('beta 14 of 100 seats'), findsOneWidget);
    expect(find.byKey(const Key('fiscus-settlement-acc-till-head')), findsOneWidget);
    expect(find.textContaining('SMS says'), findsOneWidget);
  });

  testWidgets('before fiscus answers it names the source and shows nothing invented', (t) async {
    final svc = (await t.runAsync(() => buildTestServices(online: true)))!;
    final snap = svc.store.of('fiscusIncome', '/api/fiscus/income/summary')..notServed = true;
    await t.pumpWidget(AppScope(services: svc, child: MaterialApp(home: Scaffold(body: FiscusIncomeCard(snapshot: snap)))));
    await t.pump();
    expect(find.byKey(const Key('fiscus-income-empty')), findsOneWidget);
  });
}

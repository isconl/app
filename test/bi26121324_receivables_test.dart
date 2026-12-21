import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:isconl/ui/views/docket_engagement.dart';

void main() {
  // Synthetic figures only: the real ones live in the registry's data, never in this public repo.
  final rows = [
    {'month': 'Month A', 'fee': 100, 'paid': 100, 'paidOn': 'day 8'},
    {'month': 'Month B', 'fee': 100, 'paid': 40},
  ];

  test('the outstanding balance sums what each month still owes', () {
    expect(receivablesOutstanding(rows), contains('60'));
    expect(receivablesOutstanding([rows.first]), 'settled');
  });

  testWidgets('each month shows paid, or the balance still owed', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ReceivablesTable(rows: rows))));
    expect(find.text('paid'), findsOneWidget);
    expect(find.byKey(const Key('receivable-Month B')), findsOneWidget);
  });
}

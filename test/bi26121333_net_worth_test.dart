// BI26121333: net worth over time, rebuilt back from today's figure through the ledger's movements.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/net_worth.dart';
import 'package:isconl/ui/widgets/net_worth_chart.dart';

NwTx tx(String date, String type, double amount, {String category = ''}) =>
    (date: date, type: type, amount: amount, category: category);

void main() {
  final today = DateTime(2026, 12, 14, 20);

  test('each day ends at today less what came in after it plus what went out after it', () {
    final s = netWorthSeries(1000, [
      tx('2026-12-14', 'income', 300),
      tx('2026-12-13', 'expense', 50, category: 'fees'),
      tx('2026-12-12', 'expense', 200),
      tx('2026-12-12', 'transfer', 999),
    ], today, 7);
    expect(s.net.last, 1000);
    expect(s.net[5], 700, reason: '13 Dec closed before the 300 came in');
    expect(s.net[4], 750, reason: '12 Dec closed before the 50 fee');
    expect(s.net[3], 950, reason: '11 Dec: the day before the first movement, the starting point');
    expect(s.net[2], isNull, reason: 'before the ledger begins nothing is guessed');
    expect(s.income, 300);
    expect(s.spend, 250);
    expect(s.fees, 50);
    expect(s.savingsRate, closeTo(50 / 300, 1e-9));
    expect(s.change, 50);
  });

  test('no movements: today alone, and no rate', () {
    final s = netWorthSeries(500, const [], today, 28);
    expect(s.net.last, 500);
    expect(s.firstDay, 27);
    expect(s.savingsRate, isNull);
  });

  testWidgets('the chart draws a line and the range totals', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NetWorthChart(
          netNow: 1000,
          currency: 'KES',
          today: today,
          moves: [tx('2026-12-14', 'income', 300), tx('2026-12-10', 'expense', 100)],
        ),
      ),
    ));
    expect(find.byKey(const Key('nw-line')), findsOneWidget);
    expect(find.text('FEES'), findsOneWidget);
    await tester.tap(find.byKey(const Key('nw-range-7d')));
    await tester.pump();
    expect(find.byKey(const Key('nw-line')), findsOneWidget);
  });
}

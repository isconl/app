import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/data/ledger_data.dart';
import 'package:isconl/services/ledger_tools.dart';
import 'package:isconl/services/mpesa.dart';
import 'package:isconl/services/sms_ingest.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/ui/views/qfloat_tabs.dart';
import 'package:isconl/ui/widgets/ledger_visuals.dart';
import 'package:isconl/ui/widgets/speed_dial.dart';

SmsMessage _m(String body, int minute, {String sender = 'MPESA'}) =>
    SmsMessage(sender: sender, body: body, receivedAt: DateTime(2026, 12, 11, 10, minute));

Tx _tx(String id, String date, String type, double amount, {String category = '', String note = ''}) => Tx(
    id: id, date: date, type: type, amount: amount, currency: 'KES', category: category,
    description: 'd$id', accountId: '', vendor: '', note: note);

void main() {
  group('SMS import plan (BI26121105)', () {
    const rx = 'TG83H5K2LM Confirmed. You have received Ksh1,000.00 from JOHN DOE 0712345678 '
        'on 3/8/26 at 10:15 AM New M-PESA balance is Ksh2,345.67.';
    const sent = 'TG83H5K2LN Confirmed. Ksh500.00 sent to JANE DOE 0723456789 on 3/8/26 '
        'at 11:00 AM. New M-PESA balance is Ksh1,845.67. Transaction cost, Ksh7.00.';

    test('skips codes the ledger holds, keeps the rest in order, ignores other senders', () {
      final plan = planSmsImport([_m(rx, 1), _m(sent, 2), _m(sent, 3), _m(rx, 4, sender: 'SCAM')], {'TG83H5K2LM'});
      expect(plan.duplicates, 1);
      expect(plan.toPost.length, 1);
      expect(plan.toPost.single.$2.code, 'TG83H5K2LN');
    });

    test('reads the codes the ledger carries, in any case', () {
      expect(mpesaCodesIn([
        {'NOTE': 'mpesa:TG83H5K2LM fee 7.0'},
        {'NOTE': 'MPESA:abc1234567'},
        {'NOTE': '-'},
      ]), {'TG83H5K2LM', 'ABC1234567'});
    });

    test('the ledger write carries the code, the type and the fee', () {
      final e = parseMpesa(sent)!;
      final b = smsTxBody(e);
      expect(b['type'], 'expense');
      expect(b['amount'], 500.0);
      expect(b['note'], contains('mpesa:TG83H5K2LN'));
      expect(b['note'], contains('fee 7.0'));
      expect(b['tags'], ['mpesa', 'sms']);
    });

    test('the summary says what happened', () {
      expect(smsImportSummary(0, 0, 0), 'Nothing new to import');
      expect(smsImportSummary(3, 10, 1), '3 imported, 10 already in the ledger, 1 refused');
      // BI26121326: an offline run books into the outbox and says so.
      expect(smsImportSummary(0, 2, 0, queued: 5), '0 imported, 5 booked offline, sending when online, 2 already in the ledger');
    });
  });

  group('ledger visuals', () {
    test('long day labels', () {
      expect(ledgerDayLabel('2026-12-11', thisYear: 2026), 'Friday, December 11');
      expect(ledgerDayLabel('2025-01-03', thisYear: 2026), 'Friday, January 3 2025');
    });

    test('days newest first, totals and envelopes', () {
      final txs = [
        _tx('1', '2026-12-10', 'expense', 100, category: 'Food'),
        _tx('2', '2026-12-11', 'income', 1000),
        _tx('3', '2026-12-11', 'expense', 300, category: 'Rent'),
        _tx('4', '2026-12-10', 'expense', 50, category: 'Food'),
      ];
      final days = groupTxByDay(txs);
      expect(days.map((d) => d.date), ['2026-12-11', '2026-12-10']);
      expect(days.first.totals.net, 700);
      final t = FlowTotals.of(txs);
      expect(t.inflow, 1000);
      expect(t.outflow, 450);
      expect(outflowByCategory(txs).first, ('Rent', 300.0));
      expect(txSource(_tx('5', '2026-12-11', 'expense', 1, note: 'mpesa:X1')), 'M-Pesa');
    });

    test('assets grouped', () {
      expect(accountsByType([
        {'TYPE': 'bank', 'BALANCE': 100},
        {'TYPE': 'mpesa', 'BALANCE': '250'},
        {'TYPE': 'bank', 'BALANCE': 50},
        {'TYPE': 'loan', 'BALANCE': -500},
      ]), [('mpesa', 250.0), ('bank', 150.0)]);
      final g = possessionsByCategory(const [
        Possession(id: 'a', item: 'Laptop', category: 'Devices', value: '90000'),
        Possession(id: 'b', item: 'Phone', category: 'Devices', value: '30000'),
        Possession(id: 'c', item: 'Desk', category: '', value: '5000'),
      ]);
      expect(g.first.$1, 'Devices');
      expect(g.first.$2, 120000);
      expect(g.last.$1, 'Other');
    });
  });

  testWidgets('the speed dial opens four labelled actions and runs one', (t) async {
    var ran = '';
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: Stack(children: [
          const SizedBox.expand(),
          SpeedDial(actions: [
            for (final n in ['a', 'b', 'c', 'd'])
              SpeedDialAction(key: Key('act-$n'), icon: Icons.add, label: 'Action $n', onTap: () => ran = n),
          ]),
        ]),
      ),
    ));
    expect(find.text('Action a'), findsNothing);
    await t.tap(find.byKey(const Key('speed-dial-main')));
    await t.pumpAndSettle();
    for (final n in ['a', 'b', 'c', 'd']) {
      expect(find.text('Action $n'), findsOneWidget);
    }
    await t.tap(find.byKey(const Key('act-c')));
    await t.pumpAndSettle();
    expect(ran, 'c');
    expect(find.text('Action a'), findsNothing, reason: 'the fan closes after an action');
  });
}

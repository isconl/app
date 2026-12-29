// BI26121238: M-Pesa SMS told apart per account (a wallet per SIM, business, M-Shwari, Fuliza) and fed to the ledger.
// Every fixture is invented: fake names, numbers, codes and amounts, in the message shapes only.
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/mpesa.dart';
import 'package:isconl/services/mpesa_accounts.dart';
import 'package:isconl/services/sms_ingest.dart';

SmsMessage _m(String body, int minute, {String? sim, String sender = 'MPESA'}) =>
    SmsMessage(sender: sender, body: body, receivedAt: DateTime(2026, 12, 12, 9, minute), sim: sim);

const _sent = 'TA11AAAAA1 Confirmed. Ksh500.00 sent to JANE DOE 0700000001 on 12/12/26 at 9:01 AM. '
    'New M-PESA balance is Ksh1,487.00. Transaction cost, Ksh13.00. Amount you can transact within the day is 499,500.00.';
const _rx = 'TA11AAAAA2 Confirmed.You have received Ksh1,000.00 from JOHN ROE 0700000002 on 12/12/26 at 9:02 AM '
    'New M-PESA balance is Ksh2,487.00.';
const _toSave = 'TA11AAAAA3 Confirmed.Ksh500.00 transferred to M-Shwari account on 12/12/26 at 9:03 AM. '
    'M-PESA balance is Ksh1,987.00 .New M-Shwari saving account balance is Ksh3,500.00. Transaction cost Ksh.0.00';
const _fromSave = 'TA11AAAAA4 Confirmed.Ksh200.00 transferred from M-Shwari account on 12/12/26 at 9:04 AM. '
    'M-Shwari balance is Ksh3,300.00 .M-PESA balance is Ksh2,187.00 .Transaction cost Ksh.0.00';
const _fuliza = 'TA11AAAAA5 Confirmed. Fuliza M-PESA amount is Ksh 150.00. Access Fee charged Ksh 1.50. '
    'Total Fuliza M-PESA outstanding amount is Ksh 151.50 due on 11/01/27. To check daily charges, Dial *234*0#OK Select Query Charges';
const _repay = 'TA11AAAAA6 Confirmed. Ksh 151.50 from your M-PESA has been used to fully pay your outstanding Fuliza M-PESA. '
    'Available Fuliza M-PESA limit is Ksh 2,000.00. M-PESA balance is Ksh 2,035.50.';
const _till = 'TA11AAAAA7 Confirmed. on 12/12/26 at 9:07 AM Ksh300.00 received from 254700***003 MARY POE. '
    'New Account balance is Ksh4,300.00.';
const _sent2 = 'TA11AAAAA8 Confirmed. Ksh100.00 sent to JANE DOE 0700000001 on 12/12/26 at 9:08 AM. '
    'New M-PESA balance is Ksh900.00. Transaction cost, Ksh7.00.';

void main() {
  group('the new shapes parse', () {
    test('M-Shwari transfers are internal, with both balances read', () {
      final to = parseMpesa(_toSave)!;
      expect(to.kind, MpesaKind.toSavings);
      expect(to.amount, 500);
      expect(to.balance, 1987);
      expect(to.savingsBalance, 3500);
      expect(to.isInternal, isTrue);
      expect(to.isOutflow || to.isInflow, isFalse);
      final from = parseMpesa(_fromSave)!;
      expect(from.kind, MpesaKind.fromSavings);
      expect(from.balance, 2187);
      expect(from.savingsBalance, 3300);
    });

    test('Fuliza draw and repayment carry what is owed and the access fee', () {
      final f = parseMpesa(_fuliza)!;
      expect(f.kind, MpesaKind.fuliza);
      expect(f.amount, 150);
      expect(f.cost, 1.5);
      expect(f.fulizaOutstanding, 151.5);
      final r = parseMpesa(_repay)!;
      expect(r.kind, MpesaKind.fulizaRepay);
      expect(r.amount, 151.5);
      expect(r.fulizaOutstanding, 0);
      expect(r.balance, 2035.5);
    });

    test('money received on a till is a business-wallet receipt', () {
      final t = parseMpesa(_till)!;
      expect(t.kind, MpesaKind.received);
      expect(t.amount, 300);
      expect(t.wallet, MpesaWallet.business);
      expect(t.balance, 4300);
      expect(t.counterparty, 'MARY POE');
    });

    test('an ordinary send still reads the personal wallet', () {
      final s = parseMpesa(_sent)!;
      expect(s.wallet, MpesaWallet.personal);
      expect(s.balance, 1487);
      expect(s.cost, 13);
    });
  });

  group('accounts', () {
    List<(SmsMessage, MpesaEvent)> items(List<SmsMessage> ms) => [for (final m in ms) (m, parseMpesa(m.body)!)];

    test('each balance matches the newest SMS for that account', () {
      final accts = mpesaAccounts(items([
        _m(_sent, 1), _m(_rx, 2), _m(_toSave, 3), _m(_fromSave, 4), _m(_fuliza, 5), _m(_repay, 6), _m(_till, 7),
      ]));
      expect(accts['acc-mpesa']!.balance, 2035.5);
      expect(accts['acc-mshwari']!.balance, 3300);
      expect(accts['acc-fuliza']!.balance, 0);
      expect(accts['acc-fuliza']!.type, 'debt');
      expect(accts['acc-mpesa-business']!.balance, 4300);
      expect(accts['acc-mpesa']!.inflow, 1000);
      expect(accts['acc-mpesa']!.out, 513 + 1.5, reason: 'the send and its fee, and Fuliza access fee');
      expect(accts['acc-mpesa']!.breaks, 0, reason: 'every balance follows from the one before');
    });

    test('two SIMs are two accounts, named by line', () {
      final accts = mpesaAccounts(items([_m(_sent, 1, sim: '3'), _m(_sent2, 8, sim: '7')]));
      expect(accts.keys, containsAll(['acc-mpesa-sim3', 'acc-mpesa-sim7']));
      expect(accts['acc-mpesa-sim3']!.balance, 1487);
      expect(accts['acc-mpesa-sim7']!.balance, 900);
      expect(accts['acc-mpesa-sim3']!.name, 'M-Pesa (line 1)');
      expect(accts['acc-mpesa-sim7']!.name, 'M-Pesa (line 2)');
    });

    test('a balance that does not follow from the one before is counted as a gap', () {
      final accts = mpesaAccounts(items([_m(_sent, 1), _m(_sent2, 8)]));
      expect(accts['acc-mpesa']!.breaks, 1);
      expect(accts['acc-mpesa']!.balance, 900, reason: 'the stated figure wins, it is never adjusted');
    });

    test('a new account is created with a name; an existing one only gets its balance', () {
      final a = mpesaAccounts(items([_m(_sent, 1)]))['acc-mpesa']!;
      expect(mpesaAccountBody(a, exists: false), containsPair('name', 'M-Pesa'));
      expect(mpesaAccountBody(a, exists: true).containsKey('name'), isFalse);
      expect(mpesaAccountBody(a, exists: true)['balance'], '1487.00');
    });
  });

  group('import plan and ledger writes', () {
    test('duplicates are dropped by code; internal moves post only their fee', () {
      final plan = planSmsImport(
          [_m(_sent, 1), _m(_sent, 1), _m(_toSave, 3), _m(_fuliza, 5), _m(_rx, 2, sender: 'SCAM')], {});
      expect(plan.parsed.length, 3, reason: 'the duplicate and the scam sender are not read twice or at all');
      expect([for (final p in plan.toPost) p.$2.kind], [MpesaKind.sent, MpesaKind.fuliza]);
    });

    test('a movement is written on its account, with its fee as its own expense', () {
      final m = _m(_sent, 1, sim: '3');
      final e = parseMpesa(m.body)!;
      final acct = smsAccountFor(m, e);
      expect(acct, 'acc-mpesa-sim3');
      final tx = smsTxBody(e, account: acct);
      expect(tx['account'], 'acc-mpesa-sim3');
      expect(tx['amount'], 500);
      final fee = smsFeeBody(e, account: acct)!;
      expect(fee['amount'], 13);
      expect(fee['category'], 'fees');
      expect(fee['note'], 'mpesa-fee:TA11AAAAA1');
      expect(mpesaCodesIn([{'NOTE': fee['note']}]), isEmpty, reason: 'a fee never stands in for its movement');
    });

    test('a Fuliza fee carries the code so a re-read finds it', () {
      final e = parseMpesa(_fuliza)!;
      final fee = smsFeeBody(e, account: 'acc-mpesa')!;
      expect(fee['description'], 'Fuliza access fee');
      expect(mpesaCodesIn([{'NOTE': fee['note']}]), {'TA11AAAAA5'});
    });
  });
}

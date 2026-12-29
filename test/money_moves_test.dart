// BI26121238: the accounts register, bank and card SMS, transfers paired, balances rolled forward and checked.
// Every account, number, name and amount here is invented; the repository is public.
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/account_register.dart';
import 'package:isconl/services/bank_sms.dart';
import 'package:isconl/services/ledger_tools.dart';
import 'package:isconl/services/money_moves.dart';
import 'package:isconl/services/mpesa.dart';
import 'package:isconl/services/sms_ingest.dart';
import 'package:isconl/ui/widgets/ledger_widgets.dart' show parseOpenings;

final _register = [
  ...registerEntriesFromForm(
      name: 'Bank A personal', kind: 'bank', institution: 'KCB', last4: '1111', currencies: ['KES'], business: false,
      openings: {'KES': 100}, asOf: '2026-12-01'),
  ...registerEntriesFromForm(
      name: 'Bank A business', kind: 'bank', institution: 'KCB', last4: '2222', currencies: ['KES'], business: true,
      openings: {'KES': 50}, asOf: '2026-12-01'),
  ...registerEntriesFromForm(
      name: 'Bank A card', kind: 'card', institution: 'KCB', last4: '3333', currencies: ['USD', 'KES'], business: false,
      openings: {'USD': 20, 'KES': 500}, asOf: '2026-12-01'),
  ...registerEntriesFromForm(
      name: 'Bank B', kind: 'bank', institution: 'ABSA', last4: '4444', currencies: ['KES'], business: false,
      openings: {'KES': 10}, asOf: '2026-12-01'),
  ...registerEntriesFromForm(
      name: 'M-Pesa', kind: 'mobile-money', institution: 'Safaricom', last4: '5555', currencies: ['KES'], business: false,
      openings: {'KES': 1000}, asOf: '2026-12-01'),
];

SmsMessage _m(String sender, String body, int day, {int hour = 9, String? sim}) =>
    SmsMessage(sender: sender, body: body, receivedAt: DateTime(2026, 12, day, hour), sim: sim);

void main() {
  group('register', () {
    test('a multicurrency card is one account per currency, sharing a group', () {
      final card = _register.where((e) => e.group.isNotEmpty).toList();
      expect(card.map((e) => e.currency), ['USD', 'KES']);
      expect(card.map((e) => e.id).toSet().length, 2);
      expect(card.first.name, 'Bank A card (USD)');
      expect(card.first.opening, 20);
    });

    test('the register fields survive the ledger note, and only four digits are kept', () {
      final e = registerEntriesFromForm(
          name: 'X', kind: 'bank', institution: 'ABSA', last4: '12 3456 7890', currencies: ['KES'], business: true,
          openings: {'KES': 16.5}, asOf: '2026-12-12').single;
      expect(e.last4, '7890');
      final back = registerEntryOf(LedgerAccount(id: e.id, name: e.name, type: 'bank', balance: '16.5', note: e.note))!;
      expect(back.institution, 'ABSA');
      expect(back.last4, '7890');
      expect(back.business, isTrue);
      expect(back.opening, 16.5);
      expect(back.asOf, '2026-12-12');
    });

    test('opening balances per currency, or one figure for one currency', () {
      expect(parseOpenings('USD 2.50, KES 1,200.00', ['USD', 'KES']), {'USD': 2.5, 'KES': 1200});
      expect(parseOpenings('24.5', ['KES']), {'KES': 24.5});
    });

    test('attribution by institution and last four; a currency breaks the card tie; unknown is null', () {
      expect(attribute(_register, institution: 'KCB', last4: '2222')!.business, isTrue);
      expect(attribute(_register, institution: 'KCB', last4: '3333', currency: 'USD')!.currency, 'USD');
      expect(attribute(_register, institution: 'KCB', last4: '9999'), isNull);
      expect(attribute(_register, institution: 'KCB'), isNull, reason: 'three KCB accounts in KES, none named');
      expect(attribute(_register, institution: 'ABSA')!.last4, '4444');
    });
  });

  group('bank and card alerts', () {
    test('a debit with account, balance and reference', () {
      final e = parseBankSms('KCB', 'Dear Customer, your A/C XXXXXX1111 has been debited with KES 1,000.00 on 05/12/2026 '
          'at 10:30. Ref ABC123XYZ. Avail. Bal KES 2,500.00')!;
      expect(e.direction, BankDirection.debit);
      expect(e.amount, 1000);
      expect(e.currency, 'KES');
      expect(e.last4, '1111');
      expect(e.balance, 2500);
      expect(e.ref, 'ABC123XYZ');
      expect(e.at, DateTime(2026, 12, 5, 10, 30));
    });

    test('a USD card charge via PayPal is a subscription to its payee', () {
      final e = parseBankSms('KCB', 'Your card ending 3333 has been charged USD 20.00 at PAYPAL *ANTHROPIC on 06/12/2026. '
          'Available balance USD 0.00')!;
      expect(e.card, isTrue);
      expect(e.currency, 'USD');
      expect(e.amount, 20);
      final p = normalizePayee(e.payee);
      expect(p.payee, 'Claude');
      expect(p.subscription, isTrue);
      expect(p.viaPaypal, isTrue);
    });

    test('a credit at the other bank', () {
      final e = parseBankSms('ABSA_KE', 'ABSA: Your account ****4444 has been credited with KES 300.00 from JOHN ROE on 07-12-2026. '
          'Available balance: KES 310.00')!;
      expect(e.institution, 'ABSA');
      expect(e.direction, BankDirection.credit);
      expect(e.balance, 310);
      expect(e.payee, 'JOHN ROE');
    });

    test('codes and notices are not movements; other senders are not banks', () {
      expect(parseBankSms('KCB', 'Your OTP is 123456. Do not share it.'), isNull);
      expect(parseBankSms('KCB', 'Enjoy great rates on our loans this festive season.'), isNull);
      expect(parseBankSms('SHOP', 'You have been debited KES 10.00'), isNull);
    });
  });

  group('transfers between his own accounts', () {
    test('an M-Pesa paybill to his bank and the bank credit are one transfer, written once', () {
      final plan = planMoves([
        _m('MPESA', 'TB22BBBBB1 Confirmed. Ksh500.00 sent to KCB for account 0000001111 on 8/12/26 at 9:00 AM. '
            'New M-PESA balance is Ksh500.00. Transaction cost, Ksh0.00.', 8),
        _m('KCB', 'Your A/C XXXXXX1111 has been credited with KES 500.00 on 08/12/2026 at 09:01. Ref ZZZ111AAA. '
            'Avail. Bal KES 600.00', 8),
      ], {}, _register);
      expect(plan.toPost.length, 1);
      final body = plan.toPost.single.$3.single;
      expect(body['type'], 'transfer');
      expect(body['account'], _register.firstWhere((e) => e.isMpesa).id);
      expect((body['tags'] as List), contains(_register.first.id));
    });

    test('a bank-to-bank move with no hint in the text is paired by amount and time', () {
      final plan = planMoves([
        _m('KCB', 'Your A/C XXXXXX2222 has been debited with KES 40.00 on 09/12/2026 at 11:00. Ref QQQ222BBB. Avail. Bal KES 10.00', 9),
        _m('ABSA', 'ABSA: Your account ****4444 has been credited with KES 40.00 on 09-12-2026. Available balance: KES 50.00', 9, hour: 12),
      ], {}, _register);
      expect(plan.toPost.length, 1);
      expect(plan.toPost.single.$3.single['type'], 'transfer');
    });

    test('spending stays spending: a card charge is an expense on the card, a subscription', () {
      final plan = planMoves([
        _m('KCB', 'Your card ending 3333 has been charged USD 5.00 at OVH SAS on 10/12/2026. Available balance USD 15.00', 10),
      ], {}, _register);
      final b = plan.toPost.single.$3.single;
      expect(b['type'], 'expense');
      expect(b['currency'], 'USD');
      expect(b['category'], 'subscriptions');
      expect(b['vendor'], 'OVH');
      expect(b['account'], _register.firstWhere((e) => e.isCard && e.currency == 'USD').id);
    });

    test('a movement already in the ledger is not written again', () {
      final msgs = [_m('KCB', 'Your A/C XXXXXX1111 has been debited with KES 10.00 on 05/12/2026. Ref DUP123456. Avail. Bal KES 90.00', 5)];
      final first = planMoves(msgs, {}, _register);
      final known = moveKeysIn([{'NOTE': first.toPost.single.$3.single['note']}]);
      final again = planMoves(msgs, known, _register);
      expect(again.toPost, isEmpty);
      expect(again.duplicates, 1);
    });
  });

  group('balances roll forward and are checked', () {
    test('from the opening, each stated balance checked; a mismatch is a gap and the stated figure wins', () {
      final e = _register.first; // opening 100 on 1 Dec
      final r = rollForward(e, [
        (DateTime(2026, 11, 30), -50.0, null), // before the opening day: already in the opening
        (DateTime(2026, 12, 2), -10.0, 90.0),
        (DateTime(2026, 12, 3), 20.0, 115.0), // should read 110: a message is missing
        (DateTime(2026, 12, 4), -15.0, null),
      ]);
      expect(r.checked, 2);
      expect(r.gaps, 1);
      expect(r.balance, 100);
    });

    test('a paired transfer moves both accounts', () {
      final plan = planMoves([
        _m('KCB', 'Your A/C XXXXXX2222 has been debited with KES 40.00 on 09/12/2026 at 11:00. Ref QQQ222BBB.', 9),
        _m('ABSA', 'ABSA: Your account ****4444 has been credited with KES 40.00 on 09-12-2026.', 9, hour: 12),
      ], {}, _register);
      final rolled = rollAccounts(_register, plan.moves, {});
      expect(rolled[_register.firstWhere((e) => e.last4 == '2222').id]!.balance, 10);
      expect(rolled[_register.firstWhere((e) => e.last4 == '4444').id]!.balance, 50);
    });
  });

  group('a debit card draws on its account', () {
    final bankB = _register.firstWhere((e) => e.last4 == '4444');
    final reg = [
      ..._register,
      ...registerEntriesFromForm(
          name: 'Bank B debit card', kind: 'card', institution: 'ABSA', last4: '6666', currencies: ['KES'], business: false,
          openings: {'KES': 999}, asOf: '2026-12-01', linked: bankB.id),
    ];

    test('the card keeps the link and holds no balance of its own', () {
      final card = reg.last;
      expect(card.isDebitCard, isTrue);
      expect(card.body()['balance'], '0.00');
      final back = registerEntryOf(LedgerAccount(id: card.id, name: card.name, type: 'card', note: card.note))!;
      expect(back.linked, bankB.id);
    });

    test('a purchase on the card is spending on the account it draws on, rolled there', () {
      final plan = planMoves([
        _m('ABSA', 'ABSA: Your card ending 6666 was used for a purchase of KES 4.00 at SHOP LTD on 11-12-2026. '
            'Available balance: KES 6.00', 11),
      ], {}, reg);
      final b = plan.toPost.single.$3.single;
      expect(b['type'], 'expense');
      expect(b['account'], bankB.id);
      expect(b['vendor'], 'SHOP LTD');
      final rolled = rollAccounts(reg, plan.moves, {});
      expect(rolled[bankB.id]!.balance, 6);
      expect(rolled[bankB.id]!.gaps, 0);
      expect(rolled.containsKey(reg.last.id), isFalse);
    });
  });

  test('M-Pesa still parses through the same plan', () {
    final plan = planMoves([
      _m('MPESA', 'TB22BBBBB2 Confirmed. Ksh50.00 sent to JANE DOE 0700000009 on 8/12/26 at 9:00 AM. New M-PESA balance is Ksh950.00. '
          'Transaction cost, Ksh0.00.', 8),
    ], {}, _register);
    expect(plan.mpesa.single.$2.kind, MpesaKind.sent);
    expect(plan.toPost.single.$3.single['type'], 'expense');
  });
}

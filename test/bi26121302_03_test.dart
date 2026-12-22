// BI26121302 and BI26121303 (Sconl, 13 Dec 2026): only real accounts are listed, Safaricom's M-Shwari and Fuliza
// senders are read, and hold's figures carry when they were taken. Synthetic data only: this repo is public.
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/bank_sms.dart';
import 'package:isconl/services/ledger_tools.dart';
import 'package:isconl/services/mpesa.dart';
import 'package:isconl/ui/views/hold_space.dart' show holdAsOf;

void main() {
  group('real accounts (BI26121302)', () {
    final blank = {'ID': '-', 'NAME': '-', 'TYPE': '-', 'BALANCE': '-', 'NOTE': '-'};
    final added = {'ID': 'acc-test-bank-0000', 'NAME': 'Test bank', 'TYPE': 'bank', 'BALANCE': '10.50', 'NOTE': 'reg:kind=bank'};
    final card = {'ID': 'acc-test-card', 'NAME': 'Test debit card', 'TYPE': 'card', 'BALANCE': '0', 'NOTE': 'reg:kind=card'};
    final empty = {'ID': 'acc-old', 'NAME': 'Old slot', 'TYPE': 'cash', 'BALANCE': '0', 'NOTE': ''};

    test('the ledger\'s blank records are not accounts', () {
      expect(isRealAccount(blank), isFalse);
      expect(isRealAccount(<String, dynamic>{}), isFalse);
    });

    test('an account he added stays, even at zero, while an empty slot goes', () {
      expect(isRealAccount(added), isTrue);
      expect(isRealAccount(card), isTrue, reason: 'a debit card holds no balance of its own');
      expect(isRealAccount(empty), isFalse);
    });

    test('realAccounts keeps the ledger order', () {
      expect(realAccounts([blank, added, blank, card, empty]).map((a) => a['ID']), ['acc-test-bank-0000', 'acc-test-card']);
    });
  });

  group('senders (BI26121302)', () {
    SmsMessage m(String sender) => SmsMessage(sender: sender, body: 'x', receivedAt: DateTime(2026, 12, 13));

    test('M-Shwari and Fuliza sender names count as Safaricom', () {
      for (final s in ['MPESA', 'M-PESA', 'MSHWARI', 'M-Shwari', 'FULIZA']) {
        expect(m(s).looksLikeMpesa, isTrue, reason: s);
      }
      expect(m('FULIZA-OFFERS').looksLikeMpesa, isFalse);
      expect(m('+254700000000').looksLikeMpesa, isFalse);
    });

    test('the phone is asked for every money sender', () {
      expect(moneySenderPatterns, containsAll(['MPESA', 'M-PESA', 'MSHWARI', 'M-SHWARI', 'FULIZA', 'KCB%', '%ABSA%']));
      expect(institutionOfSender('KCB'), 'KCB');
      expect(institutionOfSender('ABSA_KE'), 'ABSA');
    });
  });

  test('hold figures say when they were taken (BI26121303)', () {
    final t = DateTime(2026, 12, 10, 16, 37);
    expect(holdAsOf(t), '10 Dec 16:37');
  });
}

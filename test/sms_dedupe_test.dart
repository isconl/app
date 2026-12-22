// BI26121519: no double counts on re-import, airtime booked as airtime. Every number and name is invented.
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/money_moves.dart';
import 'package:isconl/services/mpesa.dart';
import 'package:isconl/services/sms_ingest.dart';

SmsMessage _m(String body, DateTime at) => SmsMessage(sender: 'MPESA', body: body, receivedAt: at);

void main() {
  final at = DateTime(2026, 12, 15, 9, 30);
  const coded = 'TLF1AB2CD3 Confirmed. Ksh500.00 sent to JANE DOE 0700000000 on 15/12/26 at 9:30 AM. New M-PESA balance is Ksh1,000.00. Transaction cost, Ksh7.00.';
  const airtime = 'TLF9ZZ8YY7 Confirmed. You bought Ksh100.00 of airtime on 15/12/26 at 9:40 AM. New M-PESA balance is Ksh893.00.';

  test('a re-import of the same messages books nothing the second time', () {
    final msgs = [_m(coded, at), _m(airtime, at.add(const Duration(minutes: 10)))];
    final first = planMoves(msgs, <String>{}, const []);
    expect(first.toPost.length, 2);
    final known = <String>{for (final p in first.toPost) ...[p.$2.key, moveFingerprintKey(p.$2)]};
    final again = planMoves(msgs, known, const []);
    expect(again.toPost, isEmpty);
    expect(again.duplicates, 2);
  });

  test('the same message read twice in one run counts once', () {
    final plan = planMoves([_m(coded, at), _m(coded, at.add(const Duration(seconds: 20)))], <String>{}, const []);
    expect(plan.toPost.length, 1);
  });

  test('two coded top-ups of the same amount in the same minute stay two', () {
    const a = 'TLF1AAAAAA Confirmed. You bought Ksh50.00 of airtime on 15/12/26 at 9:40 AM. New M-PESA balance is Ksh900.00.';
    const b = 'TLF1BBBBBB Confirmed. You bought Ksh50.00 of airtime on 15/12/26 at 9:40 AM. New M-PESA balance is Ksh850.00.';
    final plan = planMoves([_m(a, at), _m(b, at)], <String>{}, const []);
    expect(plan.toPost.length, 2);
  });

  test('airtime is booked as airtime, from Safaricom', () {
    final plan = planMoves([_m(airtime, at)], <String>{}, const []);
    final body = plan.toPost.single.$3.first;
    expect(body['category'], 'airtime');
    expect(body['vendor'], 'Safaricom');
  });
}

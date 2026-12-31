// BI26121326: unclear money movements grouped by counterparty, each with the envelope his own past choices suggest.
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/to_sort.dart';

SortTx tx(String vendor, String category, {String type = 'expense', double amount = 100, String description = ''}) =>
    (vendor: vendor, description: description, type: type, category: category, amount: amount);

void main() {
  test('placeholders count as unsorted; real envelopes do not', () {
    for (final c in ['', '-', 'other', 'Uncategorised', 'uncategorized', 'needs-review']) {
      expect(isUnsorted(c), isTrue, reason: c);
    }
    expect(isUnsorted('needs/food'), isFalse);
    expect(isUnsorted('fees'), isFalse);
  });

  test('the counterparty ignores codes and digits in a bare description', () {
    expect(counterpartyOf('', 'SLK7Q2 Paid to NAIVAS 0712345678'), 'paid to naivas');
    expect(counterpartyOf('  Java  House ', 'x'), 'java house');
  });

  test('the guess follows his past choices with the same counterparty and direction', () {
    final history = [
      tx('Naivas', 'needs/food'),
      tx('Naivas', 'needs/food'),
      tx('Naivas', 'needs/food'),
      tx('Naivas', 'wants/liquid'),
      tx('Naivas', 'needs/food', type: 'income'), // other direction, ignored
      tx('Naivas', 'other'), // unsorted, ignored
    ];
    final g = suggestEnvelope(tx('naivas', ''), history)!;
    expect(g.category, 'needs/food');
    expect(g.seen, 4);
    expect(g.confidence, 0.75);
    expect(suggestEnvelope(tx('Nobody new', ''), history), isNull);
  });

  test('groups put the biggest total first, skip transfers, and mark a sure guess', () {
    final txs = [
      for (var i = 0; i < 4; i++) tx('Naivas', 'needs/food'),
      tx('Naivas', '', amount: 300),
      tx('Naivas', 'other', amount: 200),
      tx('Unknown shop', '', amount: 900),
      tx('KCB', '', type: 'transfer', amount: 5000),
    ];
    final groups = toSortGroups(txs);
    expect(groups.map((g) => g.who), ['Unknown shop', 'Naivas']);
    final naivas = groups.last;
    expect(naivas.count, 2);
    expect(naivas.total, 500);
    expect(naivas.sure, isTrue);
    expect(naivas.categories, unorderedEquals(['', 'other']));
    expect(naivas.guess!.category, 'needs/food');
    expect(groups.first.guess, isNull);
    expect(groups.first.sure, isFalse);
  });
}

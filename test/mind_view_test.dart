// BI26121394: the mental state view's bucket means, gaps and the day's reasons.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/views/mind_view.dart';

void main() {
  final today = DateTime(2026, 12, 15);
  Map<String, dynamic> day(int back, double mood, {Map<String, String>? why}) => {
        'date': today.subtract(Duration(days: back)).toIso8601String().substring(0, 10),
        'mood': mood,
        'stress': 10 - mood,
        'why': ?why,
      };

  test('daily up to 28 days, then 3-day, weekly and 28-day means', () {
    expect([7, 28, 84, 365, 3650].map(bucketDays), [1, 1, 3, 7, 28]);
  });

  test('a bucket is the mean of the days that have data; an empty bucket is a gap, never zero', () {
    final rows = [day(0, 8), day(1, 6), day(2, 4), day(10, 5)];
    final b = moodBuckets(rows, today, 84);
    expect(b.length, 28);
    expect(b.last.means['mood'], closeTo(6, 1e-9)); // today, yesterday, the day before
    expect(b.last.n, 3);
    expect(b[b.length - 2].means.containsKey('mood'), isFalse, reason: 'days 3 to 5 have nothing');
    expect(b.where((x) => x.n > 0).length, 2);
    expect(rangeMean(b, 'mood'), closeTo(23 / 4, 1e-9));
  });

  test('a 7-day range is one point per day, oldest first', () {
    final b = moodBuckets([day(0, 9), day(6, 3)], today, 7);
    expect(b.length, 7);
    expect(b.first.means['mood'], 3);
    expect(b.last.means['mood'], 9);
    expect(bucketLabel(b.last), '15 Dec');
  });

  testWidgets('the day sheet shows each value with its reason, and says so when there is none', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (context) => TextButton(onPressed: () => openMindDay(context, {...day(0, 7.25, why: {'mood': 'Shipped the release.'}), 'source': 'claude', 'confidence': 'high'}), child: const Text('open'))),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('+2.3'), findsWidgets);
    expect(find.text('Shipped the release.'), findsOneWidget);
    expect(find.text('No reason recorded for this day.'), findsOneWidget, reason: 'stress has a value but no reason');
    expect(find.text('claude'), findsOneWidget);
    expect(find.text('high confidence'), findsOneWidget);
  });

  test('the -5..+5 scale: 5 is zero, stress inverted, the average subtracts stress', () {
    expect(centred('mood', 5), 0);
    expect(centred('mood', 10), 5);
    expect(centred('mood', 0), -5);
    expect(centred('stress', 8), -3);
    expect(dayValue({'mood': 8, 'stress': 8}, 'avg'), 0);
  });

  test('BI26121801: live patterns lead, newest first, then the most days, then confidence', () {
    final today = DateTime(2026, 12, 18);
    final ps = <Map<String, dynamic>>[
      {'id': 'old', 'days': ['2026-11-20', '2026-11-21', '2026-11-22', '2026-11-23'], 'confidence': 'high'},
      {'id': 'mid', 'days': ['2026-12-14'], 'confidence': 'high'},
      {'id': 'new-low', 'days': ['2026-12-17'], 'confidence': 'low'},
      {'id': 'new-many', 'days': ['2026-12-10', '2026-12-17'], 'confidence': 'medium'},
      {'id': 'undated'},
    ];
    expect(orderPatterns(ps, today).map((p) => p['id']).toList(), ['new-many', 'new-low', 'mid', 'undated', 'old']);
    expect(patternLatest(ps.first), '2026-11-23');
    expect(patternActive(ps.first, today), isFalse);
    expect(patternActive(ps[1], today), isTrue);
    expect(patternActive({'id': 'x'}, today), isTrue);
  });

  test('patterns speak to him', () {
    expect(toSecondPerson('He sleeps late when he works past nine; his focus drops.'), 'You sleep late when you work past nine; your focus drops.');
    expect(fiveWords('Late nights after long client days cost the morning'), 'Late nights after long client');
    expect(fiveWords('Rest keeps you, work lifts'), 'Rest keeps you, work lifts');
    expect(fiveWords('Sleep first, then the deck.'), 'Sleep first, then the deck');
    expect(fiveWords('Sleep comes first, then the deck.'), 'Sleep comes first, then the');
  });

  test('BI26121605: a card is the latest day and its change from the day before', () {
    final rows = [day(0, 8), day(1, 6), day(5, 2)];
    final (v, d) = latestWithChange(rows, 'mood', today);
    expect(v, 3); // 8 on the 0..10 scale
    expect(d, 2); // from +1 yesterday
    final (v2, d2) = latestWithChange([day(3, 7)], 'mood', today);
    expect(v2, 2);
    expect(d2, isNull);
  });

  test('BI26121605: best and worst days of the month by the average', () {
    final rows = [day(0, 6), day(2, 9), day(4, 2), day(40, 10)];
    final (best, worst) = bestAndWorst(rows, today, 30);
    expect(best!['date'], '2026-12-13');
    expect(worst!['date'], '2026-12-11');
  });

  test('BI26121523: the watch\'s sleep joins a day\'s reading on the 0..10 scale', () {
    expect(sleepScore(180), 0);
    expect(sleepScore(480), 10);
    expect(sleepScore(390), 7);
    final rows = withSleep([
      {'date': '2026-12-15', 'calm': 6},
      {'date': '2026-12-14', 'calm': 4},
    ], {'2026-12-15': 450, '2026-12-14': null});
    expect(rows[0]['sleep'], 9);
    expect(rows[1].containsKey('sleep'), isFalse);
  });
}

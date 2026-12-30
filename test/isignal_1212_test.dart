// BI26121211 (Sconl, 12 Dec 2026): iSignal's key dates strip like the world clock, all-weather tiles, sprint gap.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/views/isignal_dashboard.dart';
import 'package:isconl/ui/widgets/key_dates_strip.dart';

Map<String, dynamic> d(String id, String title, String date, String kind) =>
    {'ID': id, 'TITLE': title, 'DATE': date, 'KIND': kind, 'RECURS': 'yearly'};

void main() {
  testWidgets('the key dates strip shows three tiles and opens every date', (t) async {
    final dates = [
      d('a', 'Mum', '1960-12-20', 'birthday'),
      d('b', 'Wedding', '2018-01-05', 'anniversary'),
      d('c', 'Licence', '2020-02-01', 'renewal'),
      d('e', 'Start', '2019-03-01', 'milestone'),
    ];
    await t.pumpWidget(MaterialApp(home: Scaffold(body: KeyDatesStrip(dates: dates, now: DateTime(2026, 12, 12)))));
    expect(find.byType(KeyDateTile), findsNWidgets(3));
    expect(find.text('All 4'), findsOneWidget);
    await t.tap(find.byKey(const Key('key-dates-strip')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('key-dates-grid')), findsOneWidget);
    expect(find.byType(KeyDateTile), findsAtLeastNWidgets(4));
  });

  testWidgets('no dates, no strip', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: KeyDatesStrip(dates: []))));
    expect(find.byType(KeyDateTile), findsNothing);
  });

  test('rain and wind tones rise with the value', () {
    expect(rainTone(80), isNot(rainTone(5)));
    expect(windTone(45), isNot(windTone(5)));
  });
}

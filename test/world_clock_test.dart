// BI26120101: the world clock's order, zones, offsets and summer time on fixed dates.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/widgets/world_clock.dart';
import 'package:isconl/util/world_clock.dart';

WorldCity _c(String id) => worldCities.firstWhere((c) => c.id == id);

void main() {
  setUpAll(ensureWorldClockZones);

  test('order: the three markets, South Africa, Estonia, the other seven, France', () {
    expect(worldCities.map((c) => c.id).toList(), [
      'dubai', 'bucharest', 'sofia', 'johannesburg', 'tallinn',
      'istanbul', 'athens', 'cairo', 'budapest', 'kuwait', 'doha', 'riyadh', 'paris',
    ]);
  });

  // 15 Jan and 15 Jul 2026, 12:00 UTC.
  final winter = DateTime.utc(2026, 1, 15, 12);
  final summer = DateTime.utc(2026, 7, 15, 12);

  final expected = <String, List<Object>>{
    // id: [winter offset h, winter abbr, summer offset h, summer abbr]
    'dubai': [4, 'GST', 4, 'GST'],
    'bucharest': [2, 'EET', 3, 'EEST'],
    'sofia': [2, 'EET', 3, 'EEST'],
    'johannesburg': [2, 'SAST', 2, 'SAST'],
    'tallinn': [2, 'EET', 3, 'EEST'],
    'istanbul': [3, 'TRT', 3, 'TRT'],
    'athens': [2, 'EET', 3, 'EEST'],
    'cairo': [2, 'EET', 3, 'EEST'],
    'budapest': [1, 'CET', 2, 'CEST'],
    'kuwait': [3, 'AST', 3, 'AST'],
    'doha': [3, 'AST', 3, 'AST'],
    'riyadh': [3, 'AST', 3, 'AST'],
    'paris': [1, 'CET', 2, 'CEST'],
  };

  for (final e in expected.entries) {
    test('${e.key}: offset and abbreviation in winter and summer', () {
      final w = cityTimeAt(_c(e.key), winter);
      final s = cityTimeAt(_c(e.key), summer);
      expect(w.offset, Duration(hours: e.value[0] as int));
      expect(w.abbreviation, e.value[1]);
      expect(s.offset, Duration(hours: e.value[2] as int));
      expect(s.abbreviation, e.value[3]);
      expect(w.local.hour, 12 + (e.value[0] as int));
    });
  }

  test('labels: UTC offset and the difference from Nairobi', () {
    expect(utcOffsetLabel(const Duration(hours: 4)), 'UTC+4');
    expect(utcOffsetLabel(const Duration(hours: 5, minutes: 30)), 'UTC+5:30');
    expect(utcOffsetLabel(Duration.zero), 'UTC');
    final home = cityTimeAt(homeCity, winter);
    expect(home.offset, const Duration(hours: 3));
    expect(differenceLabel(const Duration(hours: 4), home.offset), '1 h ahead of Nairobi');
    expect(differenceLabel(const Duration(hours: 1), home.offset), '2 h behind Nairobi');
    expect(differenceLabel(const Duration(hours: 3), home.offset), 'same time as Nairobi');
  });

  testWidgets('main view shows the three markets in order, wide card first', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: WorldClockSection(now: () => winter))),
    ));
    final ids = ['dubai', 'bucharest', 'sofia'];
    for (final id in ids) {
      expect(find.byKey(Key('world-clock-card-$id')), findsOneWidget);
    }
    expect(find.byKey(const Key('world-clock-card-johannesburg')), findsNothing);
    final y = [for (final id in ids) tester.getTopLeft(find.byKey(Key('world-clock-card-$id'))).dy];
    expect(y[0] < y[1], isTrue);
    expect(y[1], y[2]);
    expect(find.text('GST · UTC+4'), findsOneWidget);
    expect(find.text('All 13'), findsOneWidget);
  });
}

// BI26120101: the world clock's order, zones, offsets and summer time on fixed dates.
import 'dart:io';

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

  test('the short difference reads as he drew it', () {
    expect(WorldClockCard.shortDifference(const Duration(hours: 1)), '+1h');
    expect(WorldClockCard.shortDifference(const Duration(hours: -2)), '−2h');
    expect(WorldClockCard.shortDifference(Duration.zero), '+0h');
    expect(WorldClockCard.shortDifference(const Duration(hours: 2, minutes: 30)), '+2h30m');
    expect(WorldClockCard.shortDifference(const Duration(minutes: 30)), '+30m');
  });

  test('every city on the clock has a flag kept in the app', () {
    for (final c in [homeCity, ...worldCities]) {
      expect(File('assets/flags/${c.id}.png').existsSync(), isTrue, reason: c.id);
    }
  });

  for (final scale in [1.0, 1.8]) {
    testWidgets('BI26121607: the card follows his drawing, text at $scale', (t) async {
      final sem = t.ensureSemantics();
      t.view.physicalSize = const Size(360, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: const Size(360, 800), textScaler: TextScaler.linear(scale)),
          child: Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(12), child: WorldClockStrip(now: () => DateTime.utc(2026, 1, 15, 5, 6)))),
        ),
      ));
      expect(t.takeException(), isNull);
      final card = t.getRect(find.byKey(const Key('world-clock-card-dubai')));
      final flag = t.getRect(find.byKey(const Key('world-clock-flag-dubai')));
      final map = t.getRect(find.byKey(const Key('country-map-dubai')));
      final time = t.getRect(find.byKey(const Key('world-clock-time-dubai')));
      final diff = t.getRect(find.byKey(const Key('world-clock-diff-dubai')));
      expect(flag.topLeft, card.topLeft, reason: 'the flag sits in the corner with no gap');
      expect(flag.width / card.width, closeTo(0.42, 0.01));
      expect(map.width, card.width);
      expect(map.bottom < time.top && time.bottom <= diff.top, isTrue);
      expect(find.byKey(const Key('world-clock-dots-dubai')), findsNothing, reason: 'no dotted line (BI26122701)');
      expect(find.text('9:06'), findsOneWidget);
      expect(find.text('+1h  GST'), findsOneWidget);
      expect(find.bySemanticsLabel('Dubai, 9:06, 1 h ahead of Nairobi'), findsOneWidget);
      final heights = {for (final id in ['dubai', 'bucharest', 'sofia']) t.getSize(find.byKey(Key('world-clock-card-$id'))).height};
      expect(heights.length, 1, reason: 'cards side by side stay level');
      if (scale == 1) expect(card.height / card.width, closeTo(1.25, 0.1), reason: 'about 2 wide to 2.5 high');
      sem.dispose();
    });
  }

  testWidgets('the same card in the section and in the list of every country; a tap there opens the detail', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: WorldClockSection(now: () => winter)))));
    final y = {for (final id in ['dubai', 'bucharest', 'sofia']) t.getTopLeft(find.byKey(Key('world-clock-card-$id'))).dy};
    expect(y.length, 1);
    expect(find.byKey(const Key('world-clock-card-johannesburg')), findsNothing);
    await t.tap(find.text('All 13'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('world-clock-flag-johannesburg')), findsOneWidget);
    await t.tap(find.byKey(const Key('world-clock-card-johannesburg')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('world-clock-detail-johannesburg')), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}

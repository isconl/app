import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/notify_plans.dart';
import 'package:isconl/services/notify_prefs.dart';
import 'package:isconl/services/weather.dart';
import 'package:isconl/ui/views/notifications.dart';

import '../console/fakes.dart';

void main() {
  group('BI26112929 time-block notices', () {
    final blocks = [
      {'start': 480, 'end': 600, 'name': 'Innovator', 'third': 'Work'},
      {'start': 660, 'end': 780, 'name': 'Visionary', 'third': 'Work'},
      {'start': 1260, 'end': 300, 'name': 'Rest', 'third': 'Rest'},
    ];

    test('the next starts come lead minutes early, soonest first, past ones skipped', () {
      final now = DateTime(2026, 11, 29, 9, 0);
      final plan = planBlockNotices(blocks, now, leadMin: 5);
      expect(plan.first.at, DateTime(2026, 11, 29, 10, 55));
      expect(plan.first.title, 'Visionary in 5 min');
      expect(plan.first.body, '11:00 to 13:00 · 2 h · Work');
      expect(plan[1].title, 'Rest in 5 min');
      expect(plan[1].body, startsWith('21:00 to 05:00 · 8 h'));
      expect(plan.where((p) => p.title.startsWith('Innovator')).first.at, DateTime(2026, 11, 30, 7, 55));
      for (var i = 1; i < plan.length; i++) {
        expect(plan[i].at.isAfter(plan[i - 1].at), isTrue);
      }
    });

    test('lead 0 says "starts now"; the horizon and cap hold', () {
      final plan = planBlockNotices(blocks, DateTime(2026, 11, 29, 9, 0), leadMin: 0, cap: 2);
      expect(plan.length, 2);
      expect(plan.first.title, 'Visionary starts now');
    });
  });

  group('BI26112929 weather notices', () {
    final days = {
      '2026-11-30': const WeatherDay(date: '2026-11-30', code: 61, max: 24.4, min: 13.6, rainChance: 70),
    };

    test('the morning forecast goes to the next morning when today has passed', () {
      final n = planMorningWeather(days, DateTime(2026, 11, 29, 20), 390, 'Your location')!;
      expect(n.at, DateTime(2026, 11, 30, 6, 30));
      expect(n.title, 'Rain, 24° / 14°');
      expect(n.body, contains('70% chance of rain, take an umbrella'));
    });

    test('no forecast row, no notice', () {
      expect(planMorningWeather(days, DateTime(2026, 12, 3, 5), 390, 'x'), isNull);
    });

    test('rain coming fires only within two hours and over the threshold', () {
      final now = DateTime(2026, 11, 29, 14, 10);
      final hours = [
        WeatherHour(at: DateTime(2026, 11, 29, 14), rainChance: 20, code: 3),
        WeatherHour(at: DateTime(2026, 11, 29, 15), rainChance: 75, code: 63),
        WeatherHour(at: DateTime(2026, 11, 29, 18), rainChance: 90, code: 65),
      ];
      final r = rainComing(hours, now)!;
      expect(r.hour, DateTime(2026, 11, 29, 15));
      expect(r.text, '75% chance of rain around 15:00.');
      expect(rainComing(hours, now, threshold: 80), isNull);
    });

    test('a found position is rounded to two decimals before use', () {
      final p = WeatherPlace.here(-1.286389, 36.817223);
      expect(p.lat, -1.29);
      expect(p.lon, 36.82);
    });
  });

  group('BI26112929 notification switches', () {
    test('everything starts on but the Read later nudge; a switch is kept and restored', () async {
      final kv = MemoryKv();
      final a = NotifyPrefs();
      await a.attach(kv);
      expect(a.onCount, NotifyKind.values.length - NotifyKind.offByDefault.length);
      expect(a.allows(NotifyKind.readLaterEvening), isFalse);
      await a.setReadLaterTime(21 * 60 + 30);
      await a.set(NotifyKind.weatherRain, false);
      await a.setBlockLead(10);
      await a.setUseLocation(false);
      final b = NotifyPrefs();
      await b.attach(kv);
      expect(b.allows(NotifyKind.weatherRain), isFalse);
      expect(b.allows(NotifyKind.timeBlocks), isTrue);
      expect(b.blockLeadMin, 10);
      expect(b.useLocation, isFalse);
      expect(b.readLaterMin, 21 * 60 + 30);
      expect(b.allows(NotifyKind.readLaterEvening), isFalse);
      await b.setAll(false);
      expect(b.onCount, 0);
    });

    test('a lead outside the choices is refused', () async {
      final a = NotifyPrefs();
      await a.setBlockLead(7);
      expect(a.blockLeadMin, 5);
    });
  });

  group('BI26112929 Alerts space grouping', () {
    final now = DateTime(2026, 11, 29, 12);
    test('times parse from ISO and epoch, and group by day in order', () {
      expect(noticeTime(1795950000)!.year, 2026);
      expect(noticeTime('2026-11-29T08:00:00Z'), isNotNull);
      final g = groupNotices([
        {'ID': '1', 'TS': DateTime(2026, 11, 20).toIso8601String()},
        {'ID': '2', 'TS': DateTime(2026, 11, 29, 9).toIso8601String()},
        {'ID': '3', 'TS': DateTime(2026, 11, 28, 9).toIso8601String()},
        {'ID': '4', 'TS': DateTime(2026, 11, 29, 7).toIso8601String()},
      ], now);
      expect(g.map((e) => e.$1), ['Today', 'Yesterday', 'Earlier']);
      expect(g.first.$2.map((n) => n['ID']), ['2', '4'], reason: 'ranked order is kept inside a day');
    });
  });
}

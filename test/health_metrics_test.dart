// BI26121006: sleep from Health Connect is grouped into nights booked on the wake day, and the daily figures are
// gauges: re-reading a day replaces the value, two phones' readings never add up.
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/console/console_mode.dart' show ConsoleKeyValue;
import 'package:isconl/data/analytics.dart';
import 'package:isconl/services/health_metrics.dart';

class _Mem implements ConsoleKeyValue {
  final m = <String, String>{};
  @override
  Future<String?> read(String key) async => m[key];
  @override
  Future<void> write(String key, String value) async => m[key] = value;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a session with stages is one night on the wake day, asleep from the stages', () {
    final nights = nightsFrom([
      SleepSegment(SleepKind.session, DateTime(2026, 12, 10, 23, 0), DateTime(2026, 12, 11, 6, 30), source: 'oraimo'),
      SleepSegment(SleepKind.light, DateTime(2026, 12, 10, 23, 10), DateTime(2026, 12, 11, 2, 0)),
      SleepSegment(SleepKind.deep, DateTime(2026, 12, 11, 2, 0), DateTime(2026, 12, 11, 3, 30)),
      SleepSegment(SleepKind.rem, DateTime(2026, 12, 11, 3, 30), DateTime(2026, 12, 11, 5, 0)),
      SleepSegment(SleepKind.awake, DateTime(2026, 12, 11, 5, 0), DateTime(2026, 12, 11, 5, 20)),
      SleepSegment(SleepKind.light, DateTime(2026, 12, 11, 5, 20), DateTime(2026, 12, 11, 6, 30)),
    ]);
    expect(nights, hasLength(1));
    final n = nights.single;
    expect(n.wakeDay, DateTime(2026, 12, 11));
    expect(n.deepMin, 90);
    expect(n.remMin, 90);
    expect(n.lightMin, 170 + 70);
    expect(n.asleepMin, 90 + 90 + 240);
    expect(n.awakeMin, 20);
    expect(n.source, 'oraimo');
  });

  test('a bare session counts minus awake time; an evening nap is not a night', () {
    final nights = nightsFrom([
      SleepSegment(SleepKind.session, DateTime(2026, 12, 9, 22, 0), DateTime(2026, 12, 10, 6, 0)),
      SleepSegment(SleepKind.awake, DateTime(2026, 12, 10, 3, 0), DateTime(2026, 12, 10, 3, 30)),
      SleepSegment(SleepKind.session, DateTime(2026, 12, 10, 18, 30), DateTime(2026, 12, 10, 19, 0)),
    ]);
    expect(nights.single.asleepMin, 8 * 60 - 30);
  });

  test('gauges replace on re-read, survive a flush, and feed last night and the average', () async {
    final a = Analytics(clock: () => DateTime(2026, 12, 11, 9));
    await a.attach(_Mem());
    final today = DateTime(2026, 12, 11);
    a.setGauge(today, HealthGauge.sleep, 400);
    a.setGauge(today, HealthGauge.sleep, 420); // a later read of the same night
    a.setGauge(today.subtract(const Duration(days: 1)), HealthGauge.sleep, 360);
    a.count('space.open:health');
    await a.flush();
    expect(await a.gauge(today, HealthGauge.sleep), 420);
    final w = await a.window(2);
    expect(w.days.last.count(HealthGauge.sleep), 420);
    expect(w.days.last.count('space.open:health'), 1);
    final s = await sleepFromGauges(a, now: DateTime(2026, 12, 11, 9));
    expect(s.lastNight, 420);
    expect(s.avg7, 390);
    expect(s.trend, hasLength(7));
    expect(sleepLabel(420), '7h 00m');
    expect(sleepLabel(null), isNull);
  });

  test('two sources of a gauge keep the larger, counters still add', () {
    final d = AnalyticsDay(DateTime(2026, 12, 11), counts: {HealthGauge.steps: 5000, 'act:x': 2});
    d.merge(AnalyticsDay(DateTime(2026, 12, 11), counts: {HealthGauge.steps: 3000, 'act:x': 3}));
    expect(d.count(HealthGauge.steps), 5000);
    expect(d.count('act:x'), 5);
  });
}

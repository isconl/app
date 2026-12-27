import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/console/console_mode.dart' show ConsoleKeyValue;
import 'package:isconl/data/analytics.dart';
import 'package:isconl/features/spark/data/learning_activity.dart';

class _Mem implements ConsoleKeyValue {
  final m = <String, String>{};
  @override
  Future<String?> read(String key) async => m[key];
  @override
  Future<void> write(String key, String value) async => m[key] = value;
}

/// signal's route in miniature: max per (device, day, kind, key).
class _Server {
  final held = <String, Map<String, dynamic>>{};
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    final days = held.putIfAbsent(body['device'] as String, () => {});
    (body['days'] as Map).forEach((day, rec) {
      final have = AnalyticsDay.fromJson(DateTime.parse(day), days[day]);
      final next = AnalyticsDay.fromJson(DateTime.parse(day), rec);
      next.seconds.forEach((k, v) => have.seconds[k] = v > have.secs(k) ? v : have.secs(k));
      next.counts.forEach((k, v) => have.counts[k] = v > have.count(k) ? v : have.count(k));
      days[day] = have.toJson();
    });
    return {'ok': true};
  }

  Future<dynamic> get(String path) async => jsonDecode(jsonEncode({'devices': held}));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reading on one phone shows on the other after both sync (BI26121003)', () async {
    var now = DateTime(2026, 12, 10, 9);
    final server = _Server();
    final anA = Analytics(clock: () => now), anB = Analytics(clock: () => now);
    await anA.attach(_Mem());
    await anB.attach(_Mem());
    final a = LearningActivity(MemoryActivityStore(), clock: () => now, lifecycle: false, analytics: anA);
    final b = LearningActivity(MemoryActivityStore(), clock: () => now, lifecycle: false, analytics: anB);

    a.start(course: 'wabba', file: '20261114_module_12_your_position_today_v4_8_0.md', title: 'Your position', words: 800);
    final end = now.add(const Duration(minutes: 4));
    while (now.isBefore(end)) {
      now = now.add(const Duration(seconds: 5));
      a.interact(fraction: 0.5, scrolled: true);
    }
    await a.end();
    final local = (await a.sessionsSince(DateTime(2026, 12, 10))).single;

    expect(await anA.sync(get: server.get, post: server.post), isTrue);
    expect(await anB.sync(get: server.get, post: server.post), isTrue);

    final seen = await b.sessionsSince(DateTime(2026, 12, 10));
    expect(seen, hasLength(1));
    expect(seen.single.course, 'wabba');
    expect(seen.single.file, '20261114_module_12_your_position_today_v4_8_0.md');
    expect(seen.single.active.inSeconds, closeTo(local.active.inSeconds, 1));
    // Phone A does not count its own time twice.
    expect(await a.sessionsSince(DateTime(2026, 12, 10)), hasLength(1));
  });

  test('timer keys stay inside signal\'s 120-character limit and parse back', () {
    expect(parseStudyTimerKey(studyTimerKey('wabba', '01_intro.md')), (course: 'wabba', file: '01_intro.md'));
    expect(studyTimerKey('c', 'x' * 200).length, 120);
    expect(parseStudyTimerKey('app.time'), isNull);
  });
}

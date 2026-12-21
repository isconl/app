// BI26112933: analytics are never lost: changed days go up, other devices' days come back and add in, and a day sent
// twice never counts twice.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/console/console_mode.dart' show ConsoleKeyValue;
import 'package:isconl/data/analytics.dart';

class _Mem implements ConsoleKeyValue {
  final m = <String, String>{};
  @override
  Future<String?> read(String key) async => m[key];
  @override
  Future<void> write(String key, String value) async => m[key] = value;
}

/// A stand-in for signal's route: max per (device, day, kind, key).
class _Server {
  final held = <String, Map<String, dynamic>>{}; // device -> day -> record
  int posts = 0;
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    posts++;
    final dev = body['device'] as String;
    final days = held.putIfAbsent(dev, () => {});
    (body['days'] as Map).forEach((day, rec) {
      final have = AnalyticsDay.fromJson(DateTime.parse(day), days[day]);
      final next = AnalyticsDay.fromJson(DateTime.parse(day), rec);
      next.counts.forEach((k, v) => have.counts[k] = v > have.count(k) ? v : have.count(k));
      next.seconds.forEach((k, v) => have.seconds[k] = v > have.secs(k) ? v : have.secs(k));
      days[day] = have.toJson();
    });
    return {'ok': true};
  }

  Future<dynamic> get(String path) async => jsonDecode(jsonEncode({'devices': held}));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final day = DateTime(2026, 11, 30, 10);

  Future<Analytics> phone(_Mem store) async {
    final a = Analytics(clock: () => day);
    await a.attach(store);
    return a;
  }

  test('two phones see the same totals, and a re-sync adds nothing', () async {
    final server = _Server();
    final s1 = _Mem(), s2 = _Mem();
    final a = await phone(s1), b = await phone(s2);
    a.count('app.open', 3);
    b.count('app.open', 2);
    a.addSeconds('app.time', 60);
    expect(await a.sync(get: server.get, post: server.post), isTrue);
    expect(await b.sync(get: server.get, post: server.post), isTrue);
    expect(await a.sync(get: server.get, post: server.post), isTrue);
    expect(await a.sync(get: server.get, post: server.post), isTrue);
    final wa = (await a.window(1)).today, wb = (await b.window(1)).today;
    expect(wa.count('app.open'), 5);
    expect(wb.count('app.open'), 5);
    expect(wb.secs('app.time'), 60);
  });

  test('a fresh install pulls everything back', () async {
    final server = _Server();
    final old = await phone(_Mem());
    old.count('space.open:calendar', 4);
    await old.sync(get: server.get, post: server.post);
    final fresh = await phone(_Mem());
    await fresh.sync(get: server.get, post: server.post);
    expect((await fresh.window(1)).today.count('space.open:calendar'), 4);
  });

  test('offline: nothing is lost, it goes on the next sync', () async {
    final server = _Server();
    final store = _Mem();
    final a = await phone(store);
    a.count('act:ledger', 2);
    expect(await a.sync(get: (_) async => throw Exception('offline'), post: (_, _) async => throw Exception('offline')), isFalse);
    expect(server.posts, 0);
    expect(await a.sync(get: server.get, post: server.post), isTrue);
    expect((server.held.values.first.values.first as Map)['c']['act:ledger'], 2);
  });
}

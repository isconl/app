// BI26111590: one write the server cannot take never holds up the rest of the outbox.
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/api/client.dart';
import 'package:isconl/data/db.dart';
import 'package:isconl/data/outbox.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Api extends ApiClient {
  _Api(this.answer, {this.stateAlive = true}) : super(baseUrl: 'http://test', token: 'test');

  /// path -> what the server does with a POST there: 'ok', '404', '503', 'nothing'.
  final Map<String, String> answer;
  final bool stateAlive;
  final List<String> sent = [];

  @override
  Future<dynamic> postJson(String path, Map<String, dynamic> body, {bool cold = false, bool queueIfOffline = true}) async {
    switch (answer[path] ?? 'ok') {
      case '404':
        throw ApiException(404, 'Not found (or session expired)', authSuspect: true);
      case '503':
        throw ApiException(503, 'that part of iSconl is not running on this server', answered: true);
      case 'nothing':
        throw ApiException(502, 'Bad gateway');
      case '400':
        throw ApiException(400, 'a break needs an open day');
      case '503cfg':
        throw ApiException(503, 'the work-hours book is not configured for this hub', answered: true);
      case 'stepup':
        throw ApiException(403, 'confirm it is you first');
    }
    sent.add(path);
    return {'ok': true};
  }

  @override
  Future<dynamic> getJson(String path, {bool cold = false, bool stored = true}) async {
    if (path == '/api/state' && !stateAlive) throw ApiException(404, 'Session expired', authSuspect: true);
    return {};
  }
}

Future<AppDb> _db() async {
  final raw = await databaseFactory.openDatabase(inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false, version: 1, onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE outbox (
            id INTEGER PRIMARY KEY AUTOINCREMENT, method TEXT NOT NULL, path TEXT NOT NULL, body TEXT NOT NULL,
            label TEXT NOT NULL, view TEXT NOT NULL, created_at INTEGER NOT NULL,
            status TEXT NOT NULL DEFAULT 'pending', error TEXT)''');
        await db.execute('CREATE TABLE snapshots (key TEXT PRIMARY KEY, json TEXT NOT NULL, fetched_at INTEGER NOT NULL)');
      }));
  return AppDb.forTesting(raw);
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<OutboxService> queue(AppDb db, _Api api, List<String> paths, {DateTime Function()? now}) async {
    final o = OutboxService(db, () => api, now: now);
    for (final p in paths) {
      await o.enqueue(path: p, body: {'x': 1}, label: p, view: 'test');
    }
    return o;
  }

  test('a write to a part not on the server (404) is skipped, the rest go', () async {
    final db = await _db();
    final api = _Api({'/api/circle/touch': '404'});
    final o = await queue(db, api, ['/api/circle/touch', '/api/tasks/update', '/api/ideas/add']);
    final n = await o.drain();
    expect(n, 2);
    expect(api.sent, ['/api/tasks/update', '/api/ideas/add']);
    expect(o.pending, 1, reason: 'the skipped write waits for its engine, it is not lost');
    expect(o.failed, 0);
  });

  test('hub 503 "not running" is skipped and kept, never marked failed', () async {
    final db = await _db();
    final api = _Api({'/api/journal/add': '503'});
    final o = await queue(db, api, ['/api/journal/add', '/api/tasks/update']);
    expect(await o.drain(), 1);
    expect(o.pending, 1);
    expect(o.failed, 0);
  });

  test('a dead session still stops the drain', () async {
    final db = await _db();
    final api = _Api({'/api/tasks/update': '404'}, stateAlive: false);
    final o = await queue(db, api, ['/api/tasks/update', '/api/ideas/add']);
    expect(await o.drain(), 0);
    expect(o.lastError, 'session expired');
    expect(o.pending, 2);
  });

  test('no answer at all still stops the pass and keeps order', () async {
    final db = await _db();
    final api = _Api({'/a': 'nothing'});
    final o = await queue(db, api, ['/ok1', '/a', '/ok2']);
    await o.drain();
    expect(api.sent, ['/ok1']);
    expect(o.pending, 2);
  });

  // BI26121235: four writes (an xHold mkdir, clock in and out, and others) sat in the pending list for days.
  group('a write the server refuses for good leaves the queue', () {
    test('a final refusal (400) is set aside with a note, not left waiting', () async {
      final db = await _db();
      final api = _Api({'/api/ledger/time/entries': '400'});
      final o = await queue(db, api, ['/api/ledger/time/entries', '/api/tasks/update']);
      expect(await o.drain(), 1);
      expect(o.pending, 0);
      expect(o.failed, 0);
      expect(o.dropped, 1);
      final h = await o.history();
      final row = h.firstWhere((r) => r['path'] == '/api/ledger/time/entries');
      expect(row['status'], 'dropped');
      expect('${row['error']}', contains('a break needs an open day'));
      expect('${row['error']}', startsWith('set aside: '));
    });

    test('a 404 waits two days for its part of iSconl, then is set aside', () async {
      final db = await _db();
      var now = DateTime.now();
      final api = _Api({'/api/hold/mkdir': '404'});
      final o = await queue(db, api, ['/api/hold/mkdir'], now: () => now);
      await o.drain();
      expect(o.pending, 1, reason: 'still inside the wait');
      now = now.add(OutboxService.keepWaiting + const Duration(minutes: 1));
      await o.drain();
      expect(o.pending, 0);
      expect(o.dropped, 1);
    });

    test('an engine not configured (hub 503 answered) leaves the queue too', () async {
      final db = await _db();
      final api = _Api({'/api/ledger/time/entries': '503cfg'});
      final o = await queue(db, api, ['/api/ledger/time/entries']);
      await o.drain();
      expect(o.pending, 0);
      expect(o.dropped, 1);
    });

    test('a refusal waiting on a fresh passkey stays failed for "confirm and send"', () async {
      final db = await _db();
      final api = _Api({'/api/slate/done': 'stepup'});
      final o = await queue(db, api, ['/api/slate/done']);
      await o.drain();
      expect(o.failed, 1);
      expect(o.dropped, 0);
      expect((await o.waitingForConfirm('/api/slate')).length, 1);
    });

    test('old refusals are weighed once more and set aside', () async {
      final db = await _db();
      final api = _Api({'/api/hold/mkdir': '400'});
      final o = await queue(db, api, ['/api/hold/mkdir']);
      final id = (await o.history()).first['id'] as int;
      await db.markOutbox(id, 'failed', 'old refusal');
      await o.drain();
      expect(o.failed, 0);
      expect(o.dropped, 1);
    });
  });
}

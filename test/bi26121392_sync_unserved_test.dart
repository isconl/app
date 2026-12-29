// BI26121392 (Sconl, 13 Dec 2026): "the sync problem keeps persisting, there are four items that just don't seem to
// sync... audit, orientation, reference, tags", and the "mkdir" write that sat in the sync sheet for ever.
// Hub has no engine for audit, tags, refs or orientation (it answers 501), so those spaces read as "not on this
// server yet": never failed, never behind, never an error. An old write waiting on a part of iSconl the server does
// not run leaves the list once it is past the 48 hour wait, even when an earlier stop ends the drain.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:isconl/api/client.dart';
import 'package:isconl/data/app_errors.dart';
import 'package:isconl/data/outbox.dart';
import 'package:isconl/data/store.dart';
import 'package:isconl/data/sync_state.dart';

import 'support/test_services.dart';

ApiClient _api(Map<String, http.Response Function()> routes) => ApiClient(
  baseUrl: 'https://hub.test',
  token: 't',
  httpClient: MockClient((req) async {
    final h = routes[req.url.path];
    if (h != null) return h();
    if (req.url.path == '/health') return http.Response(jsonEncode({'status': 'ok'}), 200);
    return http.Response(jsonEncode({'error': 'Not Found'}), 404);
  }),
);

http.Response _notImplemented() =>
    http.Response(jsonEncode({'error': 'Not implemented -- no engine serves this route yet'}), 501);

void main() {
  final now = DateTime(2026, 12, 14, 21);

  test('a space the server does not serve is neither behind nor counted', () {
    final p = syncPicture([
      (key: 'state', at: now, error: null, notServed: false),
      (key: 'audit', at: null, error: null, notServed: true),
      (key: 'tags', at: now.subtract(const Duration(days: 30)), error: null, notServed: true),
    ], now: now);
    expect(p.total, 1);
    expect(p.allFresh, isTrue);
    expect(p.behind, isEmpty);
    expect(p.unserved.map((s) => s.label), ['Audit', 'Tags']);
    expect(p.spaces.last.state, SpaceSync.unserved, reason: 'shown once, at the foot of the list');
    expect(p.line, '1 of 1 spaces current');
  });

  test('404, 501 and "not running" are the server not serving a space; other refusals are errors', () {
    expect(Snapshot.isNotServed(501, 'Not implemented'), isTrue);
    expect(Snapshot.isNotServed(404, 'Not Found'), isTrue);
    expect(Snapshot.isNotServed(503, 'that part of iSconl is not running on this server'), isTrue);
    expect(Snapshot.isNotServed(500, 'boom'), isFalse);
    expect(Snapshot.isNotServed(403, 'forbidden'), isFalse);
  });

  testWidgets('audit, orientation, refs and tags answering 501 leave no error and nothing behind', (tester) async {
    await tester.runAsync(() async {
      final services = await buildTestServices(
        _api({
          '/api/audit': _notImplemented,
          '/api/orientation': _notImplemented,
          '/api/refs': _notImplemented,
          '/api/tags': _notImplemented,
          '/api/dates': () => http.Response(
            jsonEncode({'unavailable': true, 'reason': 'that part of iSconl is not running on this server'}),
            200,
          ),
        }),
      );
      final store = services.store;
      for (final s in [store.audit, store.orientation, store.refs, store.tags, store.dates]) {
        final ok = await s.refresh();
        expect(ok, isFalse);
        expect(s.error, isNull, reason: '${s.key} must not read as a failed pull');
        expect(s.notServed, isTrue, reason: s.key);
      }
      // A second sync within the recheck window does not ask again.
      expect(await store.audit.refresh(isFullPull: true), isFalse);
      expect(store.audit.loading, isFalse);
      expect(AppErrors.instance.any, isFalse);
    });
  });

  testWidgets('a 200 {unavailable: true} never overwrites what the phone already holds', (tester) async {
    await tester.runAsync(() async {
      final services = await buildTestServices(
        _api({
          '/api/dates': () => http.Response(jsonEncode({'unavailable': true}), 200),
        }),
      );
      await services.db.putSnapshot('dates', {
        'upcoming': [
          {'title': 'Kept'},
        ],
      });
      final s = services.store.dates;
      await s.refresh();
      expect((s.value as Map)['upcoming'], isNotEmpty);
      expect(s.notServed, isTrue);
    });
  });

  testWidgets('an old "mkdir" write waiting on a missing part leaves the list even when the drain stops early', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final services = await buildTestServices(
        _api({
          // The first item gets no answer (tunnel down), which stops the pass before the mkdir is reached.
          '/api/journal/add': () => http.Response('<html>Bad gateway</html>', 502),
        }),
      );
      final db = services.db;
      await services.outbox.enqueue(path: '/api/journal/add', body: {'t': 1}, label: 'journal', view: 'offline');
      await services.outbox.enqueue(
        path: '/api/onedrive/mkdir',
        body: {'folderName': 'x'},
        label: 'mkdir',
        view: 'offline',
      );
      final items = await db.pendingOutbox();
      final mkdirId = items.last['id'] as int;
      final old = now.subtract(const Duration(days: 5)).millisecondsSinceEpoch;
      await db.raw.update(
        'outbox',
        {'created_at': old, 'error': OutboxService.notRunningNote},
        where: 'id = ?',
        whereArgs: [mkdirId],
      );
      await services.outbox.drain();
      final left = (await db.pendingOutbox()).map((r) => r['label']).toList();
      expect(left, ['journal'], reason: 'the mkdir is set aside; the journal write keeps waiting in order');
    });
  });

  test('a 501 write is set aside with a plain reason', () {
    expect(
      OutboxService.setAsideNote(ApiException(501, 'Not implemented', answered: true)),
      contains('the server has no place for this'),
    );
  });

  test('isNotRunningHere still reads the hub wording', () {
    expect(
      OutboxService.isNotRunningHere(ApiException(503, 'that part of iSconl is not running on this server')),
      isTrue,
    );
  });
}

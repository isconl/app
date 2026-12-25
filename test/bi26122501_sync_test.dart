// BI26122501: every space in one request, only what changed, and a dropped connection carries on where it was.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/api/client.dart';
import 'package:isconl/data/store.dart';
import 'package:isconl/data/sync_state.dart';
import 'package:isconl/ui/widgets/sync_sheet.dart';

import 'support/test_services.dart';

/// A server with a body per path, that can drop the line after n spaces.
class _Hub extends ScriptedApi {
  _Hub() : super({});
  final asks = <List<Map<String, dynamic>>>[];
  final body = <String, Map<String, dynamic>>{};
  final broken = <String, int>{};
  int? dropAfter;
  bool old = false;
  String hash(String path) => 'h${jsonEncode(body[path] ?? {}).hashCode}';

  @override
  Stream<Map<String, dynamic>> syncPull(List<Map<String, dynamic>> spaces, {Duration first = Duration.zero, Duration quiet = Duration.zero}) async* {
    if (old) throw ApiException(404, 'Not found');
    asks.add(spaces);
    var n = 0;
    for (final s in spaces) {
      if (dropAfter != null && n++ >= dropAfter!) {
        dropAfter = null;
        throw OfflineException('cut');
      }
      final path = s['path'] as String;
      if ((broken[path] ?? 0) > 0) {
        broken[path] = broken[path]! - 1;
        yield {'key': s['key'], 'status': 502, 'error': 'that part of iSconl did not answer'};
      } else if (s['have'] == hash(path)) {
        yield {'key': s['key'], 'status': 200, 'same': true};
      } else {
        yield {'key': s['key'], 'status': 200, 'hash': hash(path), 'body': body[path] ?? {}};
      }
    }
  }

  @override
  Future<void> confirmReachable() async {}
}

void main() {
  Future<void> run(WidgetTester t, Future<void> Function(_Hub hub, dynamic s) f) => t.runAsync(() async {
        final hub = _Hub()..body['/api/ideas'] = {'ideas': ['one']};
        await f(hub, await buildTestServices(hub));
      });

  testWidgets('one request brings every space; the second sync sends their marks and moves no bodies', (t) async {
    await run(t, (hub, s) async {
      await s.sync.fullSync();
      expect(hub.asks.length, 1);
      expect(hub.asks.single.length, s.store.syncSet.length);
      expect(s.store.ideas.value['ideas'], ['one']);
      expect(s.sync.picture.allFresh, isTrue, reason: s.sync.picture.behind.map((x) => x.key).join(','));
      await s.sync.fullSync();
      expect(hub.asks.last.every((a) => a['have'] != null), isTrue);
      expect(s.store.ideas.value['ideas'], ['one']);
    });
  });

  testWidgets('a dropped line keeps what arrived and asks only for the rest', (t) async {
    await run(t, (hub, s) async {
      hub.dropAfter = 10;
      await s.sync.fullSync();
      expect(hub.asks.length, 2);
      expect(hub.asks[1].length, hub.asks[0].length - 10);
      expect(s.sync.picture.allFresh, isTrue);
    });
  });

  testWidgets('a part of the server that stumbles is asked once more; if it stays down only it is behind', (t) async {
    await run(t, (hub, s) async {
      hub.broken['/api/journal'] = 1;
      await s.sync.fullSync();
      expect(s.sync.picture.allFresh, isTrue);
      hub.broken['/api/journal'] = 9;
      await s.sync.fullSync();
      expect(s.sync.picture.behind.map((x) => x.key), ['journal']);
      hub.broken.clear();
      await s.sync.syncOne('journal');
      expect(s.sync.picture.allFresh, isTrue);
    });
  });

  testWidgets('an edit made here clears the mark, and one made mid-sync is not written over', (t) async {
    await run(t, (hub, s) async {
      final Snapshot ideas = s.store.ideas;
      await s.sync.fullSync();
      await ideas.patchLocal((v) => {'ideas': ['one', 'mine']});
      final a = await ideas.prepareAsk();
      expect(a.ask.containsKey('have'), isFalse);
      await ideas.patchLocal((v) => {'ideas': ['one', 'mine', 'later']});
      await ideas.applyLine({'key': 'ideas', 'status': 200, 'hash': 'x', 'body': {'ideas': ['one']}}, edits: a.edits);
      expect(ideas.value['ideas'], ['one', 'mine', 'later']);
    });
  });

  testWidgets('the space he has open comes first', (t) async {
    await run(t, (hub, s) async {
      await s.sync.touch(s.store.circle);
      await s.sync.fullSync();
      expect(hub.asks.last.first['key'], 'circle');
    });
  });

  testWidgets('an older server is asked space by space', (t) async {
    await run(t, (hub, s) async {
      hub.old = true;
      await s.sync.fullSync();
      expect(hub.asks, isEmpty);
      expect(hub.asked.length, s.store.syncSet.length);
      expect(s.sync.picture.allFresh, isTrue);
    });
  });

  test('a reason reads as words, never a code', () {
    for (final e in ['offline', 'Request timed out', 'HTTP 502', 'that part of iSconl did not answer', 'FormatException: x', 'Not found (or session expired)']) {
      expect(plainSyncReason(e), isNot(matches(RegExp(r'\d|Exception'))), reason: e);
      expect(plainSyncReason(e), isNotEmpty);
    }
    expect(plainSyncReason(null), '');
  });

  testWidgets('the sheet leads with what is behind, folds what is current, and a tap asks again', (t) async {
    final now = DateTime.now();
    final asked = <String>[];
    final p = syncPicture([
      (key: 'state', at: now, error: null, notServed: false),
      (key: 'day', at: now, error: null, notServed: false),
      (key: 'journal', at: now.subtract(const Duration(hours: 2)), error: 'HTTP 502', notServed: false),
    ], now: now);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SpacesSyncList(picture: p, onRetry: (k) async => asked.add(k)))));
    expect(find.text('Journal'), findsOneWidget);
    expect(find.text('its part of the server did not answer'), findsOneWidget);
    expect(find.text('2 spaces are current'), findsOneWidget);
    expect(find.text('Day plan'), findsNothing);
    await t.tap(find.byKey(const Key('sync-current')));
    await t.pumpAndSettle();
    expect(find.text('Day plan'), findsOneWidget);
    await t.tap(find.byKey(const Key('sync-space-journal')));
    await t.pumpAndSettle();
    expect(asked, ['journal']);
  });
}

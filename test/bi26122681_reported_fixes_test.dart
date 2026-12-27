import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:isconl/api/client.dart';
import 'package:isconl/data/outbox.dart';
import 'package:isconl/services/narration.dart' show speakable;
import 'package:isconl/services/session.dart';
import 'package:isconl/util/markdown.dart';
import 'package:isconl/features/spark/data/module_order.dart';

import 'support/test_services.dart';

/// Four things Sconl reported on 26 Dec 2026: the sync count, opening offline, module order, and the KEEP THIS headers.
const _keystore = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

void main() {
  group('BI26122681: a saved session survives a slow keystore', () {
    late Map<String, String> stored;
    late int cleared;
    late Future<void> Function(String key) onRead;

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      stored = {'serverUrl': 'https://server.example', 'token': 'saved'};
      cleared = 0;
      onRead = (_) async {};
      SessionService.storageWait = const Duration(milliseconds: 60);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_keystore, (call) async {
        final key = (call.arguments as Map?)?['key'] as String? ?? '';
        switch (call.method) {
          case 'read':
            await onRead(key);
            return stored[key];
          case 'deleteAll':
            cleared++;
            stored.clear();
        }
        return null;
      });
    });
    tearDown(() {
      SessionService.storageWait = const Duration(seconds: 6);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_keystore, null);
    });

    test('with no network, a saved session opens the app', () async {
      final s = SessionService();
      await s.load();
      expect(s.ready, isTrue);
      expect(s.authenticated, isTrue);
    });

    test('a slow answer deletes nothing, and the session comes in when the keystore answers', () async {
      final gate = Completer<void>();
      onRead = (_) => gate.future;
      final s = SessionService();
      await s.load();
      expect(s.ready, isTrue, reason: 'the first screen never waits for good');
      expect(s.authenticated, isFalse);
      expect(cleared, 0);
      gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(s.authenticated, isTrue);
      expect(stored['token'], 'saved');
      expect(cleared, 0);
    });

    test('the app stays shut while it cannot tell whether a lock was set', () async {
      stored['bioLock'] = '1';
      final gate = Completer<void>();
      onRead = (key) => key == 'bioLock' ? gate.future : Future.value();
      final s = SessionService();
      await s.load();
      expect(s.authenticated, isFalse);
      gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(s.authenticated, isTrue);
      expect(s.biometricLock, isTrue);
    });

    test('one failed read is tried again; a store that cannot be read is cleared, but never by a background task', () async {
      SessionService.storageWait = const Duration(seconds: 2);
      var fails = 1;
      onRead = (_) async {
        if (fails-- > 0) throw PlatformException(code: 'keystore');
      };
      final once = SessionService();
      await once.load();
      expect(once.authenticated, isTrue);
      expect(cleared, 0);

      onRead = (_) async => throw PlatformException(code: 'keystore');
      await SessionService().load(recover: false);
      expect(cleared, 0);
      final broken = SessionService();
      await broken.load();
      expect(broken.authenticated, isFalse);
      expect(cleared, 1);
    });
  });

  group('BI26122682: module order', () {
    Map<String, dynamic> m(String date, int n, [Map<String, dynamic> extra = const {}]) =>
        {'file': '${date}_track_course_module_${'$n'.padLeft(2, '0')}_name_v1_0_0.md', ...extra};
    List<int?> numbers(List<Map<String, dynamic>> l) => [for (final x in l) moduleNumberOf('${x['file']}')];

    test('a module rewritten later keeps its place', () {
      final list = [m('20261215', 2), m('20261215', 4), m('20261219', 8), m('20261220', 3)];
      expect(numbers(orderedModules(list)), [2, 3, 4, 8]);
    });

    test('a module placed after another reads there, with or without the server\'s sortKey', () {
      expect(numbers(orderedModules([m('20261215', 3), m('20261215', 4), m('20261221', 9, {'placeAfter': '03'})])), [3, 9, 4]);
      expect(numbers(orderedModules([
        m('20261215', 4, {'sortKey': 4000}),
        m('20261221', 9, {'sortKey': 3509}),
        m('20261215', 3, {'sortKey': 3000}),
      ])), [3, 9, 4]);
      expect(numbers(orderedModules([m('20261221', 9, {'placeAfter': 'end'}), m('20261215', 12)])), [12, 9]);
    });

    test('a long course and files with no number stay in a steady order', () {
      final long = [for (var i = 39; i >= 0; i--) m('20261215', i)];
      expect(numbers(orderedModules(long)), [for (var i = 0; i < 40; i++) i]);
      expect(orderedModules([{'file': 'b.md', 'position': 2}, {'file': 'a.md', 'position': 1}]).first['file'], 'a.md');
    });
  });

  testWidgets('BI26122683: Key Points and Three Questions are bold green headers, in both forms', (t) async {
    for (final (points, questions) in [
      ('+essentials Key Points:', '+check Three Questions:'),
      ('**{essentials} Key Points:**', '**{check} Three Questions:**'),
      ('**{keypoints} Key Points:**', '**{check} Three Questions:**'),
    ]) {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Markdown(
              '## {orient} Setting Out: Here\n\nText.\n\n## {anchor} Keep This: What To Carry Forward\n\n$points\n- One.\n\n$questions\n1. Why?\n',
              key: ValueKey(points),
              variant: MarkdownVariant.reading,
            ),
          ),
        ),
      ));
      final styles = <String, TextStyle?>{};
      var all = '';
      for (final r in t.widgetList<RichText>(find.byType(RichText))) {
        all += r.text.toPlainText();
        void walk(InlineSpan s, TextStyle? up) {
          if (s is! TextSpan) return;
          final style = up == null ? s.style : up.merge(s.style);
          if ((s.text ?? '').isNotEmpty) styles[s.text!] = style;
          for (final c in s.children ?? const <InlineSpan>[]) {
            walk(c, style);
          }
        }

        walk(r.text, null);
      }
      expect(all, isNot(contains('+')), reason: 'the marker is never shown');
      for (final label in ['Key Points', 'Three Questions']) {
        final entry = styles.entries.firstWhere((e) => e.key.startsWith(label), orElse: () => fail('$label not in ${styles.keys.toList()}'));
        expect(entry.value?.fontWeight, FontWeight.w700, reason: label);
        expect(entry.value?.color, const Color(0xFF3FB950), reason: label);
      }
    }
  });

  test('BI26122683: element markers are not read aloud', () {
    final said = speakable('## {anchor} Keep This: Now\n\n**{carry} The Takeaway:** Go.\n\n+essentials Key Points:\n- One.');
    expect(said, isNot(anyOf(contains('{'), contains('+'), contains('essentials'))));
    expect(said, allOf(contains('Keep This: Now'), contains('The Takeaway: Go.'), contains('Key Points:')));
  });

  testWidgets('BI26122684: a change the server has no part for is kept and named, not counted as waiting', (t) async {
    await t.runAsync(() async {
      var running = false;
      final api = ApiClient(
        baseUrl: 'http://test',
        token: 'test',
        httpClient: MockClient((req) async => req.url.path == '/api/journal/add' || req.url.path == '/api/state' || running
            ? http.Response(jsonEncode({'ok': true}), 200)
            : http.Response(jsonEncode({'error': 'Not implemented'}), 404)),
      );
      final services = await buildTestServices(api);
      final outbox = services.outbox;
      await outbox.enqueue(path: '/api/journal/add', body: {'t': 1}, label: 'journal', view: 'offline');
      await outbox.enqueue(path: '/api/later/part', body: {'a': 1}, label: 'later', view: 'offline');
      await outbox.drain();
      expect(outbox.pending, 0, reason: 'everything that could go has gone');
      expect(outbox.held, 1);
      expect((await services.db.pendingOutbox()).single['error'], OutboxService.notRunningNote);
      running = true;
      expect(await outbox.drain(), 1, reason: 'it still goes the moment that part is running');
      expect(outbox.held, 0);
      expect(outbox.pending, 0);
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:isconl/api/client.dart';
import 'package:isconl/app_scope.dart' show offlineLabel;

/// BI26112928: a write made offline anywhere in the app waits in the outbox instead of failing.
void main() {
  ApiClient offline(List<String> queued) => ApiClient(
        baseUrl: 'https://hub.test',
        token: 't',
        httpClient: MockClient((_) async => throw http.ClientException('no network')),
      )..offlineQueue = (path, body) async => queued.add(path);

  test('an offline write is queued once and answered as queued', () async {
    final q = <String>[];
    final r = await offline(q).postJson('/api/slate/rows/sconl/BI1/claim', {});
    expect(r, ApiClient.queuedAnswer);
    expect(q, ['/api/slate/rows/sconl/BI1/claim']);
  });

  test('the outbox replaying (queueIfOffline false) is not queued again', () async {
    final q = <String>[];
    await expectLater(offline(q).postJson('/api/compass/plans', {}, queueIfOffline: false), throwsA(isA<OfflineException>()));
    expect(q, isEmpty);
  });

  test('sign-in, passkeys, uploads, the tutor and searches still need the server', () async {
    final q = <String>[];
    for (final p in ['/api/auth/passkey/options', '/auth/login', '/api/hold/upload/begin', '/api/learning/tutor', '/api/search']) {
      await expectLater(offline(q).postJson(p, {}), throwsA(isA<OfflineException>()), reason: p);
    }
    expect(q, isEmpty);
    expect(offlineQueueable('/api/slate/commands'), isTrue);
    expect(offlineQueueable('/api/finance/transactions'), isTrue);
  });

  test('a queued write reads plainly in the outbox', () {
    expect(offlineLabel('/api/slate/rows/sconl/BI1/claim'), 'slate: claim BI1');
    expect(offlineLabel('/api/compass/plans'), 'compass: plans');
  });
}

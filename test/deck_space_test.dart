import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/api/client.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/ui/views/channel_subs.dart';
import 'package:isconl/ui/views/deck_live.dart';

import 'support/test_services.dart';

class _Api extends ApiClient {
  _Api() : super(baseUrl: 'http://test', token: 'test');
  @override
  Future<dynamic> getJson(String path, {bool cold = false, bool stored = true}) async => <String, dynamic>{};
}

void main() {
  test('deckEvents puts drafts and sent documents newest first', () {
    final now = DateTime(2026, 12, 23, 18);
    final ev = deckEvents([('d1', 'Pricing', now.subtract(const Duration(hours: 1))), ('d2', 'No date', null)], [
      {'id': 's1', 'title': 'Review W51', 'space': 'wabba', 'version': 'v2', 'updated': now.toIso8601String()},
    ]);
    expect(ev.map((e) => e.id), ['s1', 'd1']);
    expect(ev.first.sent, true);
    expect(ev.first.detail, 'sent · wabba · v2');
  });

  test('deckDoNext restates the counts, three lines at most', () {
    expect(deckDoNext(drafts: 2, staleDrafts: 1, boardsWithWork: 1, stagedCards: 4, sentThisWeek: 0), [
      '1 draft has waited over 3 days for approval',
      '4 cards are staged on 1 board, ready to compose',
      'Nothing sent this week: approve one of 2 drafts',
    ]);
    expect(deckDoNext(drafts: 0, staleDrafts: 0, boardsWithWork: 0, stagedCards: 0, sentThisWeek: 3), isEmpty);
  });

  testWidgets('the Deck overview opens on do next and what waits on him, and Activity is last', (t) async {
    t.view.physicalSize = const Size(600, 1600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    final services = (await t.runAsync(() => buildTestServices(_Api(), online: false)))!;
    services.store.deckStudio.value = {
      'boards': [{'id': 'b1', 'title': 'Work review: Joel', 'staged': 4}],
      'drafts': [{'id': 'd1', 'title': 'Pricing note', 'updatedAt': DateTime.now().subtract(const Duration(days: 5)).toIso8601String()}],
    };
    await t.pumpWidget(AppScope(services: services, child: const MaterialApp(home: Scaffold(body: DeckChannelView()))));
    await t.pump();
    expect(find.byKey(const Key('deck-do-next')), findsOneWidget);
    expect(find.byKey(const Key('deck-needs-you')), findsOneWidget);
    expect(find.byKey(const Key('deck-ready')), findsOneWidget);
    expect(find.text('1 draft has waited over 3 days for approval'), findsOneWidget);
    await t.tap(find.byKey(const Key('deck-tab-activity')));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('deck-activity')), findsOneWidget);
    expect(find.byKey(const Key('deck-ev-d-d1')), findsOneWidget);
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
    await t.pumpWidget(const SizedBox());
  });
}

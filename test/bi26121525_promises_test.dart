// BI26121525: a promise reminds from its day until it is kept, and belongs to one person.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/services/promises.dart';
import 'package:isconl/services/reminders.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/ui/widgets/promises_card.dart';

import 'support/test_services.dart';

void main() {
  final now = DateTime(2026, 12, 20, 7);
  ReminderItem make({bool mine = true, String id = 'p1'}) => newPromise(personId: id, name: 'Ann', what: 'the sheet: v2', due: DateTime(2026, 12, 22), mine: mine, now: now);

  test('due on its day and every day after until kept, across a save', () {
    final r = ReminderItem.fromJson(make().toJson());
    expect(r.dueOn(DateTime(2026, 12, 21)), isFalse);
    expect(r.dueOn(DateTime(2026, 12, 22)), isTrue);
    expect(r.dueOn(DateTime(2026, 12, 29)), isTrue);
    r.done.add('2026-12-24');
    expect(r.dueOn(DateTime(2026, 12, 25)), isFalse);
    expect(PromiseEntry(r).kept, isTrue);
  });

  test('an ordinary one-off still lapses', () {
    final r = ReminderItem(id: 'x', title: 'x', hour: 9, minute: 0, once: DateTime(2026, 12, 22));
    expect(r.dueOn(DateTime(2026, 12, 23)), isFalse);
  });

  test('one person at a time, each way, and the logged line', () {
    final items = [make(), make(mine: false), make(id: 'p2')];
    expect(promisesOf(items, personId: 'p1').map((p) => p.mine), [true, false]);
    expect(promisesOf(items).length, 3);
    expect(PromiseEntry(items.first).what, 'the sheet: v2');
    expect(promiseLine('the sheet', DateTime(2026, 12, 22), mine: true), 'I promised: the sheet, by 2026-12-22');
  });

  testWidgets('add one from the person page', (t) async {
    ReminderStore.instance.useForTest([]);
    final services = (await t.runAsync(() => buildTestServices(ScriptedApi({}))))!;
    await t.pumpWidget(AppScope(services: services, child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: SingleChildScrollView(child: PromisesCard(personId: 'p1', name: 'Ann'))))));
    await t.tap(find.byKey(const Key('promise-add')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('promise-what')), 'Send the draft');
    await t.tap(find.byKey(const Key('promise-save')));
    await t.pump(const Duration(milliseconds: 400));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Send the draft'), findsOneWidget);
    expect(find.text('you to them · tomorrow'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 11));
  });
}

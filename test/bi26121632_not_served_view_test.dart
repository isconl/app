// BI26121632: a server that does not have the Codex route must not read as "No books yet", and a pull asks again at once.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/ui/widgets/common.dart';

import 'support/test_services.dart';

void main() {
  Future<void> show(WidgetTester t, {required bool notServed}) async {
    final services = (await t.runAsync(() => buildTestServices(ScriptedApi({}))))!;
    final snap = services.store.detail('codex', 'index', '/api/codex');
    await t.runAsync(() => snap.hydrate());
    snap.notServed = notServed;
    snap.notServedAt = notServed ? DateTime.now() : null;
    if (!notServed) snap.value = {'books': <dynamic>[]};
    await t.pumpWidget(AppScope(
      services: services,
      child: MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SnapshotView(
            snapshot: snap,
            empty: const EmptyState('No books yet', ''),
            builder: (_, __) => const EmptyState('No books yet', ''),
          ),
        ),
      ),
    ));
    await t.pump();
  }

  testWidgets('not served says so', (t) async {
    await show(t, notServed: true);
    expect(find.text('Not on this server yet'), findsOneWidget);
    expect(find.text('No books yet'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 11));
  });

  testWidgets('served and empty still says the shelf is empty', (t) async {
    await show(t, notServed: false);
    expect(find.text('No books yet'), findsOneWidget);
    expect(find.text('Not on this server yet'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 11));
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/ui/widgets/world_clock.dart';

import 'support/test_services.dart';

/// BI26122701: three pins, set from the tile, in the order pinned, the fourth replacing one, kept on the phone.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('pin from the tile: order, the limit of three, replacing one, and kept', (t) async {
    final services = (await t.runAsync(() => buildTestServices(ScriptedApi({}))))!;
    t.view.physicalSize = const Size(400, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final pins = WorldClockPins.instance;
    Future<void> settle() async {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await t.pumpAndSettle();
    }

    await t.pumpWidget(AppScope(services: services, child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: WorldClockStrip(now: () => DateTime.utc(2026, 1, 15, 5)))))));
    await settle();
    expect(pins.value, ['dubai', 'bucharest', 'sofia']);
    await t.tap(find.byKey(const Key('world-clock-pin-bucharest')));
    await settle();
    expect(pins.value, ['dubai', 'sofia']);
    await t.runAsync(() => pins.pin(services.db, 'cairo'));
    await settle();
    expect(pins.value, ['dubai', 'sofia', 'cairo']);

    await t.tap(find.byKey(const Key('world-clock-strip')));
    await settle();
    expect(find.text('PINNED'), findsOneWidget);
    await t.longPress(find.byKey(const Key('world-clock-card-paris')));
    await settle();
    await t.tap(find.byKey(const Key('replace-pin-dubai')));
    await settle();
    expect(pins.value, ['sofia', 'cairo', 'paris']);
    final saved = await t.runAsync(() => services.db.getSnapshot('worldclock.pins'));
    expect(saved!.$1, ['sofia', 'cairo', 'paris']);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
}

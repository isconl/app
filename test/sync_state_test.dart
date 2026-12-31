// BI26121220: sync says which spaces are behind, and Settings shows Sync, Version and Backup as three tiles in a row.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/data/hold_data.dart';
import 'package:isconl/data/portable_backup.dart';
import 'package:isconl/data/sync_state.dart';
import 'package:isconl/services/restore.dart';
import 'package:isconl/ui/widgets/sync_update_hero.dart';

import 'support/test_services.dart';

void main() {
  final now = DateTime(2026, 12, 12, 12);

  test('every space is placed fresh, stale, failed or never, behind first', () {
    final p = syncPicture([
      (key: 'state', at: now.subtract(const Duration(minutes: 2)), error: null, notServed: false),
      (key: 'learning', at: now.subtract(const Duration(hours: 3)), error: null, notServed: false),
      (key: 'rhythm', at: null, error: null, notServed: false),
      (key: 'finance', at: now.subtract(const Duration(minutes: 1)), error: 'HTTP 500', notServed: false),
      (key: 'circle', at: now.subtract(const Duration(minutes: 4)), error: 'offline', notServed: false),
    ], now: now, pending: 2);
    expect(p.total, 5);
    expect(p.fresh, 2);
    expect(p.allFresh, isFalse);
    expect(p.spaces.first.label, 'Money');
    expect(p.spaces.first.state, SpaceSync.failed);
    expect(p.spaces[1].state, SpaceSync.never);
    expect(p.spaces[2].label, 'Study progress');
    expect(p.spaces[2].state, SpaceSync.stale);
    expect(p.line, '2 of 5 current · 3 behind');
    expect(p.pending, 2);
  });

  test('all current reads plainly', () {
    final p = syncPicture([(key: 'state', at: now, error: null, notServed: false)], now: now);
    expect(p.allFresh, isTrue);
    expect(p.line, '1 of 1 spaces current');
  });

  testWidgets('Settings leads with three tappable tiles in one row: Sync, Version, Backup', (tester) async {
    tester.view.physicalSize = const Size(380, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final services = (await tester.runAsync(() => buildTestServices(ScriptedApi({}))))!;
    final restore = RestoreService(db: services.db, backup: PortableBackup(services.db, FakeHoldApi()), steps: () => []);
    await tester.pumpWidget(AppScope(
      services: services,
      child: MaterialApp(home: Scaffold(body: SyncUpdateHero(restore: restore))),
    ));
    await tester.pump(const Duration(milliseconds: 50));

    final sync = find.byKey(const ValueKey('hero-sync'));
    final version = find.byKey(const ValueKey('hero-version'));
    final backup = find.byKey(const ValueKey('hero-backup'));
    expect(sync, findsOneWidget);
    expect(version, findsOneWidget);
    expect(backup, findsOneWidget);
    // One row on a phone-width screen.
    expect(tester.getTopLeft(sync).dy, tester.getTopLeft(version).dy);
    expect(tester.getTopLeft(version).dy, tester.getTopLeft(backup).dy);
    expect(tester.getTopLeft(sync).dx, lessThan(tester.getTopLeft(version).dx));

    await tester.tap(backup);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('backup-sheet')), findsOneWidget);
    expect(find.byKey(const Key('hero-restore')), findsOneWidget);
  });
}

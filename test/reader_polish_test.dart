import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/api/client.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/services/narration.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/ui/shell.dart';
import 'package:isconl/features/spark/screens/learning.dart';
import 'package:isconl/ui/widgets/global_fab.dart';
import 'package:isconl/util/reader_prefs.dart';

import 'support/test_services.dart';

// BI26101804: the module reader's chrome. Items 1 to 7 of the row; section 0 and the probe answers are in
// reader_callouts_test.dart.

class _Api extends ApiClient {
  _Api() : super(baseUrl: 'http://test', token: 'test');
  @override
  Future<dynamic> getJson(String path, {bool cold = false, bool stored = true}) async => <String, dynamic>{};
  @override
  Future<dynamic> postJson(String path, Map<String, dynamic> body, {bool cold = false, bool queueIfOffline = true}) async => <String, dynamic>{'ok': true};
}

final _doc = List.generate(40, (i) => 'Paragraph $i: detailed content designed to take up vertical height on the page.').join('\n\n');

Future<void> settle(WidgetTester t) async {
  await t.pumpAndSettle();
  await t.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
  await t.pump();
}

void main() {
  tearDown(() => ReaderPrefs.instance.update(size: 1, relaxed: false, focus: false));

  Future<AppServices> pumpLesson(WidgetTester t) async {
    t.view.physicalSize = const Size(600, 1000);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    final services = (await t.runAsync(() => buildTestServices(_Api(), online: false)))!;
    final data = {'content': _doc, 'status': 'new'};
    await t.runAsync(() => services.db.putSnapshot('lesson:c/f.md', data));
    services.store.detail('lesson', 'c/f.md', '/api/learning/lesson?course=c&file=f.md').value = data;
    await t.pumpWidget(AppScope(
      services: services,
      child: const MaterialApp(home: LessonScreen(course: 'c', file: 'f.md', title: 'Test', status: 'new')),
    ));
    await t.pump();
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
    await t.pump();
    return services;
  }

  test('there are three narration speeds and any other speed snaps to the nearest', () {
    expect(Narrator.speeds, [1.0, 1.25, 1.5]);
    expect(Narrator.snapSpeed(0.9), 1.0);
    expect(Narrator.snapSpeed(1.15), 1.25);
    expect(Narrator.snapSpeed(1.3), 1.25);
    expect(Narrator.snapSpeed(1.4), 1.5);
    expect(Narrator.snapSpeed(2.0), 1.5);
    expect(Narrator.snapSpeed(0.7), 1.0);
  });

  // 5 Dec 2026 (Sconl): one button shape across the app, rounded like the iSpark status pills, never a full pill.
  testWidgets('the Listen button wears the one app button shape', (t) async {
    await pumpLesson(t);
    final button = t.widget<FilledButton>(find.byType(FilledButton).first);
    final shape = button.style!.shape!.resolve(<WidgetState>{});
    expect(shape, Sz.buttonShape);
    await settle(t);
  });

  testWidgets('speed and Aa both open one centred dialog holding the three speeds and the text controls', (t) async {
    final services = await pumpLesson(t);
    // BI26121505: the buttons beside Listen are squircles, square and as tall as Listen.
    for (final key in ['listen-speed', 'reader-aa', 'reader-changes']) {
      final r = t.getRect(find.byKey(Key(key)));
      expect((r.width - r.height).abs(), lessThan(1), reason: key);
      final m = t.widget<Material>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(Material)).first);
      expect(m.shape, isA<ContinuousRectangleBorder>(), reason: key);
    }
    for (final key in ['listen-speed', 'reader-aa']) {
      await t.tap(find.byKey(Key(key)));
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget, reason: key);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byKey(const Key('speed-segments')), findsOneWidget);
      for (final s in ['1.0', '1.25', '1.5']) {
        expect(find.byKey(Key('speed-$s')), findsOneWidget, reason: s);
      }
      expect(find.byKey(const Key('size-M')), findsOneWidget);
      expect(find.byKey(const Key('spacing-relaxed')), findsOneWidget);
      // centred: the dialog's middle is near the screen's middle
      final c = t.getCenter(find.byKey(const Key('reader-comfort-dialog')));
      expect((c.dx - 300).abs(), lessThan(40));
      if (key == 'listen-speed') {
        await t.tap(find.byKey(const Key('speed-1.5')));
        await t.pumpAndSettle();
        expect(services.narrator.speed, 1.5);
      }
      await t.tap(find.byKey(const Key('reader-comfort-done')));
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    }
    await settle(t);
  });

  testWidgets('BI26111891: the app bar holds the status icon in place of the offline pin; its menu says saved and exports', (t) async {
    await pumpLesson(t);
    final bar = find.byType(AppBar);
    expect(find.descendant(of: bar, matching: find.byKey(const Key('reader-aa'))), findsNothing);
    expect(find.descendant(of: bar, matching: find.byKey(const Key('reader-tutor'))), findsNothing);
    expect(find.descendant(of: bar, matching: find.byKey(const Key('module-status-action'))), findsOneWidget);
    expect(find.byIcon(Icons.offline_pin_rounded), findsNothing, reason: 'the white pin is gone from the bar');
    await t.tap(find.byKey(const Key('module-status-action')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('module-saved-here')), findsOneWidget);
    expect(find.byKey(const Key('module-export-pdf')), findsOneWidget);
    await t.tapAt(const Offset(5, 500));
    await t.pumpAndSettle();
    // one sync cloud in the bar
    expect(find.descendant(of: bar, matching: find.byType(SyncCloud)), findsOneWidget);
    await settle(t);
  });

  // 5 Dec 2026: notes moved to the pen on the app-wide logo button; the tutor is the module's own secondary FAB.
  testWidgets('BI26120611: tutor and scroll to top join the logo fan, and the tutor shows a selected state', (t) async {
    await pumpLesson(t);
    expect(find.byType(FloatingActionButton), findsNothing, reason: 'the module view has no FAB of its own');
    List<GlobalFabExtra> extras() => GlobalFab.instance.extras;
    await t.pump();
    // BI26121517: scroll to top/bottom comes from ScrollEnds only on a long list; the module's own extra is the tutor.
    expect(extras().map((e) => e.tip).where((t) => !t.startsWith('Scroll to the')), ['Ask the tutor']);
    GlobalFabExtra tutor() => extras().firstWhere((e) => e.tip == 'Ask the tutor');
    expect(tutor().selected, isFalse);
    tutor().onTap();
    await t.pump();
    await t.pump();
    expect(tutor().selected, isTrue);
    tutor().onTap();
    await t.pump();
    await t.pump();
    expect(tutor().selected, isFalse);
    await settle(t);
  });

  testWidgets('the fan buttons share the nav tint and are solid', (t) async {
    await pumpLesson(t);
    expect(NavTint.bg, C.greenBg);
    // BI26111599: the floating buttons are solid, never see-through.
    expect(NavTint.fabBg.a, 1.0);
    expect(NavTint.fabBgOn.a, 1.0);
    expect(NavTint.fg, C.greenBright);
    await settle(t);
  });
}

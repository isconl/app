import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/features/spark/data/learning_activity.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/features/spark/screens/ispark_dashboard.dart';

/// BI26112914: the dashboard draws every chart from a realistic month without overflow or error.
void main() {
  testWidgets('the iSpark dashboard draws every chart', (t) async {
    t.view.physicalSize = const Size(420, 3400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final now = DateTime(2026, 11, 29, 20);
    final rnd = math.Random(7);
    final sessions = <ActivitySession>[];
    for (var d = 0; d < 120; d++) {
      if (rnd.nextDouble() < 0.3) continue;
      for (var k = 0; k < 1 + rnd.nextInt(3); k++) {
        final start = DateTime(now.year, now.month, now.day - d, 6 + rnd.nextInt(16), rnd.nextInt(60));
        final m = 5 + rnd.nextInt(50);
        sessions.add(ActivitySession(
          course: ['wabba', 'negotiation', 'rust', 'finance'][rnd.nextInt(4)],
          file: 'm$d$k.md',
          title: 'Module $d.$k',
          kind: rnd.nextDouble() < 0.2 ? 'listen' : 'read',
          started: start,
          ended: start.add(Duration(minutes: m)),
          activeMs: m * 60000,
          maxFraction: rnd.nextDouble(),
          finished: rnd.nextDouble() < 0.35,
          words: 1500 + rnd.nextInt(3000),
        ));
      }
    }
    final stats = LearningStats.compute(
      sessions: sessions,
      now: now,
      serverDays: {for (var d = 130; d < 300; d += 3) now.subtract(Duration(days: d)).toIso8601String().substring(0, 10): 1 + d % 4},
      modules: [
        for (var i = 0; i < 40; i++)
          ModuleFact(course: 'c$i', file: 'f', track: ['T1', 'T2', 'T3'][i % 3], status: ['done', 'learning', 'new', 'done'][i % 4]),
      ],
      courseTrack: const {'wabba': 'T1', 'negotiation': 'T1', 'rust': 'T2', 'finance': 'T3'},
    );
    final tracks = {
      'T1': const TrackInfo('T1', 'Wabba', 0xFF3FB950),
      'T2': const TrackInfo('T2', 'Engineering', 0xFF58A6FF),
      'T3': const TrackInfo('T3', 'Money', 0xFFD29922),
    };
    final a = LearningActivity(MemoryActivityStore(), clock: () => now, lifecycle: false);
    await t.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        backgroundColor: C.bg,
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: RepaintBoundary(key: const Key('shot'), child: ColoredBox(color: C.bg, child: IsparkCharts(stats: stats, tracks: tracks, activity: a))),
        ),
      ),
    ));
    await t.pump(const Duration(seconds: 2));
    await t.pump(const Duration(seconds: 1));
    final err = t.takeException();
    if (err is FlutterError) debugPrint(err.toStringDeep());
    expect(err, isNull);
    expect(find.text('LAST 30 DAYS'), findsOneWidget);
    expect(find.text('WHEN YOU LEARN'), findsOneWidget);
    expect(find.text('TRACK PROGRESS'), findsOneWidget);
    await expectLater(find.byKey(const Key('shot')), matchesGoldenFile('goldens/ispark_dashboard.png'));
  });
}

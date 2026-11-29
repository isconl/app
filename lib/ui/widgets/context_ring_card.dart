import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../app_scope.dart';
import '../../console/console_lines.dart';
import '../../console/console_mode.dart';
import '../../console/console_services.dart';
import '../../theme.dart';
import '../../util/current_block.dart' show nairobiClock;
import '../../util/day_blocks.dart';
import '../../util/fmt.dart' as fmt;
import 'common.dart';
import 'console_faces.dart';

/// Context ring widget atop the Command tab: countdown ring for the current
/// block, 3 corner readouts, urgency-based color theming, and the particle-network
/// background. Ported from web console's context-ring and ctxField implementations.
class ContextRingCard extends StatefulWidget {
  const ContextRingCard({super.key, this.clock});

  /// BI26101805: the time source (tests pass a fixed one). Defaults to the real clock.
  final DateTime Function()? clock;

  @override
  State<ContextRingCard> createState() => _ContextRingCardState();
}

class _ContextRingCardState extends State<ContextRingCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;

  // BI26092648: the card's face, and the double-tap that cycles it.
  ConsoleServices? _console;
  ConsoleMode _mode = ConsoleMode.progress;
  final _taps = DoubleTapDetector();

  /// BI26101805: the ring follows the live clock. Without this it only recalculated when the day snapshot
  /// or the state changed, so the ring, the time left and the next block froze between fetches.
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 40),
    )..repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_console != null) return;
    final c = ConsoleServices.of(AppScope.of(context));
    _console = c;
    _mode = c.mode.mode;
    c.mode.addListener(_onMode);
    c.restore();
  }

  void _onMode(ConsoleMode m) {
    if (mounted && m != _mode) setState(() => _mode = m);
  }

  void _onCardTap() {
    if (_taps.tap(DateTime.now())) {
      HapticFeedback.lightImpact();
      _console?.mode.cycle();
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _console?.mode.removeListener(_onMode);
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([services.store.dayBlock, services.store.state]),
      builder: (context, _) {
        final rawBlocks = fmt.lm(fmt.m(services.store.dayBlock.value)['blocks']);
        final dayNow = _calculateDayNow(rawBlocks);

        final curBlock = dayNow.current;
        final nextBlock = dayNow.next;

        final double blockLeftFrac = curBlock != null && curBlock.minutes > 0
            ? (curBlock.leftMins / curBlock.minutes).clamp(0.0, 1.0)
            : (1.0 - dayNow.fraction).clamp(0.0, 1.0);

        final urgency = _Urgency.fromFrac(blockLeftFrac);

        final cornerElapsed = curBlock != null
            ? _formatMinutes((curBlock.minutes - curBlock.leftMins).clamp(0, 9999).toDouble())
            : '';
        final cornerLength = curBlock != null
            ? '${(curBlock.minutes / 60).toStringAsFixed(1)}h · ${curBlock.third}'
            : (dayNow.before ? 'Day ahead' : (dayNow.after ? 'Day done' : 'Active day'));
        final cornerLoad = curBlock != null
            ? (curBlock.placeable
                ? '${curBlock.tasksCount}/${curBlock.slots} slots'
                : 'personal')
            : '';

        // BI26101806: the two lines under the ring (the current block and time left; the next block and its start).
        final pulse = pulseLines(
          currentName: curBlock?.name,
          leftMins: curBlock?.leftMins,
          nextName: nextBlock?.name,
          nextStart: nextBlock?.startClock,
          before: dayNow.before,
          after: dayNow.after,
          load: cornerLoad,
        );

        final centerBig = curBlock != null
            ? _formatMinutes(curBlock.leftMins)
            : (nextBlock != null
                ? _formatMinutes(nextBlock.inMins)
                : (dayNow.before ? 'Starts 08:00' : 'Closed'));
        final centerLabel = curBlock != null
            ? curBlock.name.toUpperCase()
            : (nextBlock != null ? 'NEXT: ${nextBlock.name.toUpperCase()}' : (dayNow.after ? 'DAY DONE' : 'COMMAND'));
        final centerSub = curBlock != null
            ? '${curBlock.startClock} - ${curBlock.endClock}'
            : (nextBlock != null ? 'starts ${nextBlock.startClock}' : '08:00 - 17:00');

        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: _onCardTap,
          child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: C.panel,
            borderRadius: BorderRadius.circular(Sz.rLg),
            // no border — console ring floats without a hard edge
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _anim,
                  builder: (context, _) => CustomPaint(
                    painter: _ParticleNetworkPainter(
                      progress: _anim.value,
                      color: urgency.primary,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // BI26112903: the mode dots sit beside the pill, not under it.
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: _mode == ConsoleMode.recorder ? C.redBg : urgency.bg,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    'Console · ${_mode.pillSuffix}',
                                    key: const ValueKey('console-pill'),
                                    style: T.monoSmall.copyWith(
                                      fontSize: 10,
                                      color: _mode == ConsoleMode.recorder ? C.red : urgency.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ConsoleModeDots(mode: _mode, color: _mode == ConsoleMode.recorder ? C.red : urgency.primary),
                              ],
                            ),
                            if (_mode == ConsoleMode.progress && cornerElapsed.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text('$cornerElapsed elapsed', style: T.tiny),
                              ),
                            ],
                          ],
                        ),
                        if (_mode == ConsoleMode.progress) Text(cornerLength, style: T.tiny),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // A double-tap cycles the faces; the cross-fade keeps the card's size steady.
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: KeyedSubtree(
                        key: ValueKey(_mode),
                        child: switch (_mode) {
                          ConsoleMode.progress => ConsoleFaceLayout(
                              ring: CustomPaint(
                                painter: _RingPainter(fraction: blockLeftFrac, urgency: urgency),
                                child: Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        centerBig,
                                        style: T.headline.copyWith(
                                          fontSize: 22,
                                          fontWeight: FontWeight.w700,
                                          color: urgency.primary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        centerLabel,
                                        style: T.tiny.copyWith(
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: 0.5,
                                          color: C.text,
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        centerSub,
                                        style: T.tiny.copyWith(fontSize: 10, color: C.text3),
                                        textAlign: TextAlign.center,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              line1: consoleLine1(pulse.line1, key: const ValueKey('console-pulse-line1')),
                              line2: Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
                                Flexible(child: consoleLine2(pulse.line2, key: const ValueKey('console-pulse-line2'))),
                                if (pulse.chip.isNotEmpty) ...[
                                  const SizedBox(width: 8),
                                  Badge2(pulse.chip, color: C.surface, textColor: C.text2),
                                ],
                              ]),
                            ),
                          ConsoleMode.player => PlayerFace(player: _console!.player, services: _console!),
                          ConsoleMode.recorder => RecorderFace(recorder: _console!.recorder, services: _console!),
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ));
      },
    );
  }

  String _formatMinutes(double mins) {
    if (mins >= 60) {
      final h = mins ~/ 60;
      final m = (mins % 60).toInt();
      return m > 0 ? '${h}h ${m}m' : '${h}h';
    }
    if (mins >= 1) return '${mins.toInt()}m';
    return '${(mins * 60).round()}s';
  }

  _DayCalc _calculateDayNow(List<Map<String, dynamic>> rawBlocks) {
    // Africa/Nairobi wall clock, the same one the block card uses, wherever the phone is set.
    final now = nairobiClock((widget.clock ?? DateTime.now)());
    final mins = now.hour * 60.0 + now.minute + now.second / 60.0;

    final blockList = rawBlocks.isNotEmpty ? rawBlocks : kDefaultDayBlocks;
    final List<_BlockInfo> parsed = [];

    for (final b in blockList) {
      final s = fmt.i(b['start'], fmt.i(b['START']));
      final e = fmt.i(b['end'], fmt.i(b['END']));
      final name = fmt.s(b['name'] ?? b['NAME'] ?? 'Block');
      final axis = fmt.s(b['axis'] ?? b['AXIS'] ?? 'work');
      final third = fmt.s(b['third'] ?? b['THIRD'] ?? 'Work');
      final slots = fmt.i(b['slots'] ?? b['SLOTS'], 0);
      final placeable = fmt.b(b['placeable'] ?? b['PLACEABLE'] ?? (slots > 0));

      final startClock = '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
      final endClock = '${(e ~/ 60).toString().padLeft(2, '0')}:${(e % 60).toString().padLeft(2, '0')}';
      final duration = e <= s ? (e + 1440 - s) : (e - s);

      parsed.add(_BlockInfo(
        start: s,
        end: e,
        name: name,
        axis: axis,
        third: third,
        slots: slots,
        placeable: placeable,
        minutes: duration,
        startClock: startClock,
        endClock: endClock,
      ));
    }

    _BlockInfo? current;
    _BlockInfo? next;

    for (final b in parsed) {
      final wraps = b.end <= b.start;
      final inside = wraps ? (mins >= b.start || mins < b.end) : (mins >= b.start && mins < b.end);
      if (inside) {
        final left = wraps && mins >= b.start ? (b.end + 1440.0) - mins : (b.end - mins);
        current = b.copyWith(leftMins: left);
      }
      if (b.start > mins && next == null) {
        next = b.copyWith(inMins: b.start - mins);
      }
    }

    final dayStart = 480.0; // 08:00
    final dayEnd = 1020.0;  // 17:00
    final frac = ((mins - dayStart) / (dayEnd - dayStart)).clamp(0.0, 1.0);

    return _DayCalc(
      mins: mins,
      fraction: frac,
      before: mins < dayStart,
      after: mins >= dayEnd,
      current: current,
      next: next ?? (parsed.isNotEmpty ? parsed[0].copyWith(inMins: (parsed[0].start + 1440) - mins) : null),
    );
  }
}

class _BlockInfo {
  const _BlockInfo({
    required this.start,
    required this.end,
    required this.name,
    required this.axis,
    required this.third,
    required this.slots,
    required this.placeable,
    required this.minutes,
    required this.startClock,
    required this.endClock,
    this.leftMins = 0.0,
    this.inMins = 0.0,
    this.tasksCount = 0,
  });

  final int start;
  final int end;
  final String name;
  final String axis;
  final String third;
  final int slots;
  final bool placeable;
  final int minutes;
  final String startClock;
  final String endClock;
  final double leftMins;
  final double inMins;
  final int tasksCount;

  _BlockInfo copyWith({double? leftMins, double? inMins, int? tasksCount}) =>
      _BlockInfo(
        start: start,
        end: end,
        name: name,
        axis: axis,
        third: third,
        slots: slots,
        placeable: placeable,
        minutes: minutes,
        startClock: startClock,
        endClock: endClock,
        leftMins: leftMins ?? this.leftMins,
        inMins: inMins ?? this.inMins,
        tasksCount: tasksCount ?? this.tasksCount,
      );
}

class _DayCalc {
  const _DayCalc({
    required this.mins,
    required this.fraction,
    required this.before,
    required this.after,
    this.current,
    this.next,
  });

  final double mins;
  final double fraction;
  final bool before;
  final bool after;
  final _BlockInfo? current;
  final _BlockInfo? next;
}

class _Urgency {
  const _Urgency(this.primary, this.dim, this.bg);
  final Color primary;
  final Color dim;
  final Color bg;

  factory _Urgency.fromFrac(double frac) {
    if (frac > 0.5) {
      return const _Urgency(C.greenBright, C.greenDim, C.greenBg);
    }
    if (frac > 0.2) {
      return const _Urgency(C.amber, Color(0xFF9E6A03), C.amberBg);
    }
    return const _Urgency(C.red, Color(0xFF8B1E17), C.redBg);
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.fraction, required this.urgency});
  final double fraction;
  final _Urgency urgency;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width / 2) - 10;

    // Track circle
    final trackPaint = Paint()
      ..color = C.border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6;
    canvas.drawCircle(center, radius, trackPaint);

    // Countdown arc starting at top (-pi/2)
    final sweepAngle = 2 * math.pi * fraction;
    final arcPaint = Paint()
      ..shader = LinearGradient(
        colors: [urgency.dim, urgency.primary],
      ).createShader(Rect.fromCircle(center: center, radius: radius))
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 6;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweepAngle,
      false,
      arcPaint,
    );

    // Inner glow
    final glowPaint = Paint()
      ..color = urgency.bg
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, radius - 16, glowPaint);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.fraction != fraction || old.urgency.primary != urgency.primary;
}

class _ParticleNetworkPainter extends CustomPainter {
  const _ParticleNetworkPainter({required this.progress, required this.color});
  final double progress;
  final Color color;

  // Exact coordinates from web console's CTX_FIELD on 200x400 viewBox
  static const _nodesA = [
    [100 / 200, 120 / 400],
    [148 / 200, 158 / 400],
    [60 / 200, 168 / 400],
    [122 / 200, 206 / 400],
    [74 / 200, 232 / 400],
    [142 / 200, 252 / 400],
    [100 / 200, 290 / 400],
    [56 / 200, 124 / 400],
  ];
  static const _edgesA = [
    [0, 1], [0, 2], [1, 3], [2, 4], [3, 4], [3, 5], [4, 6], [5, 6], [0, 7], [2, 7]
  ];

  static const _nodesB = [
    [80 / 200, 150 / 400],
    [130 / 200, 186 / 400],
    [92 / 200, 224 / 400],
    [136 / 200, 236 / 400],
    [64 / 200, 196 / 400],
    [112 / 200, 268 / 400],
    [86 / 200, 102 / 400],
  ];
  static const _edgesB = [
    [0, 1], [1, 2], [2, 3], [0, 4], [4, 2], [2, 5], [3, 5], [0, 6]
  ];

  @override
  void paint(Canvas canvas, Size size) {
    _drawLayer(canvas, size, _nodesA, _edgesA, progress * 2 * math.pi, 1.0, 0);
    _drawLayer(canvas, size, _nodesB, _edgesB, -progress * 2 * math.pi, 0.85, 5);
  }

  void _drawLayer(
    Canvas canvas,
    Size size,
    List<List<double>> nodes,
    List<List<int>> edges,
    double angle,
    double scale,
    int offsetSeed,
  ) {
    final cx = size.width / 2;
    final cy = size.height / 2;

    final points = <Offset>[];
    for (int i = 0; i < nodes.length; i++) {
      final n = nodes[i];
      // subtle drift around center
      final x = (n[0] - 0.5) * size.width;
      final y = (n[1] - 0.5) * size.height;
      final cosA = math.cos(angle * 0.15);
      final sinA = math.sin(angle * 0.15);
      final rx = cx + (x * cosA - y * sinA);
      final ry = cy + (x * sinA + y * cosA);
      points.add(Offset(rx, ry));
    }

    // Edges with animated opacity pulses
    for (int i = 0; i < edges.length; i++) {
      final e = edges[i];
      if (e[0] < points.length && e[1] < points.length) {
        final p1 = points[e[0]];
        final p2 = points[e[1]];
        final wave = 0.5 + 0.5 * math.sin(progress * 2 * math.pi * 3 + (i + offsetSeed) * 1.4);
        final lineAlpha = (0.05 + 0.10 * wave).clamp(0.0, 1.0);
        final linePaint = Paint()
          ..color = color.withValues(alpha: lineAlpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0;
        canvas.drawLine(p1, p2, linePaint);
      }
    }

    // Nodes with glowing halos and pulsing scale
    for (int i = 0; i < points.length; i++) {
      final p = points[i];
      final nodeWave = 0.5 + 0.5 * math.sin(progress * 2 * math.pi * 2.5 + (i + offsetSeed) * 2.1);
      final dotAlpha = (0.15 + 0.25 * nodeWave).clamp(0.0, 1.0);
      final radius = (i % 3 == 0 ? 2.5 : 1.8) * (0.85 + 0.35 * nodeWave);

      // Outer halo
      final haloPaint = Paint()
        ..color = color.withValues(alpha: dotAlpha * 0.25)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(p, radius * 2.8, haloPaint);

      // Core dot
      final dotPaint = Paint()
        ..color = color.withValues(alpha: dotAlpha)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(p, radius, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ParticleNetworkPainter old) =>
      old.progress != progress || old.color != color;
}

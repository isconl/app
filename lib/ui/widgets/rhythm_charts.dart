/// BI26121219 (Sconl, 12 Dec 2026): more and better graphs in Rhythm, and the mental state line graph.
///
/// [MentalStateChart] reads `GET /api/personal/mood` (BI26121227 writes it from the notes analysis on every pull):
/// `{"days": [{"date": "2026-12-12", "mood": 6.5, "energy": 5, "stress": 7, "focus": 6, "rest": 4}, ...],
///   "method": "..."}`, each aspect 0 to 10. Until that route answers, the chart says so plainly and shows nothing invented.
library;

import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../theme.dart';
import '../../util/fmt.dart' as fmt;

/// One aspect of mental state, its label and line colour.
class MoodAspect {
  const MoodAspect(this.key, this.label, this.color);
  final String key, label;
  final Color color;
}

const moodAspects = <MoodAspect>[
  MoodAspect('mood', 'Mood', Color(0xFF3FB950)),
  MoodAspect('energy', 'Energy', Color(0xFFD29922)),
  MoodAspect('stress', 'Stress', Color(0xFFF85149)),
  MoodAspect('focus', 'Focus', Color(0xFF58A6FF)),
  MoodAspect('rest', 'Rest', Color(0xFFA371F7)),
];

/// The time ranges the chart can cover.
/// BI26121325 (Sconl, 13 Dec 2026): 28 and 84 days are exactly one and three Equicycle cycles; ten years for the long view.
const moodRanges = <(String, int)>[('7d', 7), ('28d', 28), ('84d', 84), ('1y', 365), ('10y', 3650)];

/// Per-aspect points for the last [days] days ending [today], x = day index from the range start. Missing days are
/// gaps, never zeros.
Map<String, List<FlSpot>> moodSeries(List<Map<String, dynamic>> rows, DateTime today, int days) {
  final start = DateTime(today.year, today.month, today.day).subtract(Duration(days: days - 1));
  final out = {for (final a in moodAspects) a.key: <FlSpot>[]};
  final sorted = [...rows]..sort((a, b) => fmt.s(a['date']).compareTo(fmt.s(b['date'])));
  for (final r in sorted) {
    final d = DateTime.tryParse(fmt.s(r['date']));
    if (d == null) continue;
    final x = DateTime(d.year, d.month, d.day).difference(start).inDays;
    if (x < 0 || x >= days) continue;
    for (final a in moodAspects) {
      final v = r[a.key];
      final n = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
      if (n != null) out[a.key]!.add(FlSpot(x.toDouble(), n.clamp(0, 10).toDouble()));
    }
  }
  return out;
}

class MentalStateChart extends StatefulWidget {
  const MentalStateChart({super.key, required this.rows, this.today, this.unavailable = false});
  final List<Map<String, dynamic>> rows;
  final DateTime? today;

  /// True when the metrics route has not answered yet (BI26121227 not live): say so instead of an empty grid.
  final bool unavailable;

  @override
  State<MentalStateChart> createState() => _MentalStateChartState();
}

class _MentalStateChartState extends State<MentalStateChart> {
  int _range = 1;
  final Set<String> _hidden = {};

  @override
  Widget build(BuildContext context) {
    final days = moodRanges[_range].$2;
    final series = moodSeries(widget.rows, widget.today ?? DateTime.now(), days);
    final any = series.values.any((s) => s.isNotEmpty);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // Five ranges: a wrap, so a narrow card never clips 10y.
      Wrap(runSpacing: 4, children: [
        for (var i = 0; i < moodRanges.length; i++)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(
              key: Key('mood-range-${moodRanges[i].$1}'),
              label: Text(moodRanges[i].$1, style: T.tiny),
              selected: _range == i,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => setState(() => _range = i),
            ),
          ),
      ]),
      const SizedBox(height: 8),
      SizedBox(
        height: 170,
        child: !any
            ? Center(
                key: const Key('mood-empty'),
                child: Text(
                  widget.unavailable
                      ? 'The notes analysis has not sent its first day yet. The lines start when it does.'
                      : 'No readings in this range yet.',
                  textAlign: TextAlign.center,
                  style: T.small.copyWith(color: C.text3),
                ),
              )
            : LineChart(
                key: const Key('mood-chart'),
                LineChartData(
                  minX: 0,
                  maxX: (days - 1).toDouble(),
                  minY: 0,
                  maxY: 10,
                  gridData: FlGridData(
                    drawVerticalLine: false,
                    horizontalInterval: 2.5,
                    getDrawingHorizontalLine: (_) => FlLine(color: C.border.withValues(alpha: 0.6), strokeWidth: 0.6),
                  ),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 22,
                        interval: 5,
                        getTitlesWidget: (v, _) => Text(v.round().toString(), style: T.tiny.copyWith(color: C.text3, fontSize: 9)),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 18,
                        interval: math.max(1, (days / 4).floorToDouble()),
                        getTitlesWidget: (v, _) {
                          final d = (widget.today ?? DateTime.now()).subtract(Duration(days: days - 1 - v.round()));
                          return Text('${d.day}/${d.month}', style: T.tiny.copyWith(color: C.text3, fontSize: 9));
                        },
                      ),
                    ),
                  ),
                  lineBarsData: [
                    for (final a in moodAspects)
                      if (!_hidden.contains(a.key) && series[a.key]!.isNotEmpty)
                        LineChartBarData(
                          spots: series[a.key]!,
                          isCurved: true,
                          curveSmoothness: 0.25,
                          preventCurveOverShooting: true,
                          color: a.color,
                          barWidth: 2.2,
                          dotData: FlDotData(show: days <= 30),
                          belowBarData: BarAreaData(show: a.key == 'mood', color: a.color.withValues(alpha: 0.08)),
                        ),
                  ],
                ),
              ),
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 10, runSpacing: 4, children: [
        for (final a in moodAspects)
          InkWell(
            key: Key('mood-legend-${a.key}'),
            onTap: () => setState(() => _hidden.contains(a.key) ? _hidden.remove(a.key) : _hidden.add(a.key)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 10, height: 3, color: _hidden.contains(a.key) ? C.text3 : a.color),
              const SizedBox(width: 4),
              Text(a.label, style: T.tiny.copyWith(color: _hidden.contains(a.key) ? C.text3 : C.text2)),
            ]),
          ),
      ]),
    ]);
  }
}

/// A single smooth trend line (0..max), for kept-per-day and similar daily series.
class TrendLine extends StatelessWidget {
  const TrendLine({super.key, required this.values, this.color = C.greenBright, this.maxY = 100, this.height = 120});
  final List<double> values;
  final Color color;
  final double maxY;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) return SizedBox(height: height);
    return SizedBox(
      height: height,
      child: LineChart(LineChartData(
        minX: 0,
        maxX: (values.length - 1).toDouble(),
        minY: 0,
        maxY: maxY,
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
        titlesData: const FlTitlesData(show: false),
        lineTouchData: const LineTouchData(enabled: false),
        lineBarsData: [
          LineChartBarData(
            spots: [for (var i = 0; i < values.length; i++) FlSpot(i.toDouble(), values[i].clamp(0, maxY).toDouble())],
            isCurved: true,
            preventCurveOverShooting: true,
            color: color,
            barWidth: 2.4,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0.0)],
              ),
            ),
          ),
        ],
      )),
    );
  }
}

/// Seven bars, Monday to Sunday, each the share (0..100) of due days kept on that weekday; the best in green.
class WeekdayBars extends StatelessWidget {
  const WeekdayBars({super.key, required this.shares});
  final List<double> shares;

  static const _names = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final best = shares.isEmpty ? 0.0 : shares.reduce(math.max);
    return SizedBox(
      height: 110,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                Text(i < shares.length ? '${shares[i].round()}' : '', style: T.tiny.copyWith(color: C.text3, fontSize: 9)),
                const SizedBox(height: 2),
                Container(
                  height: 70 * ((i < shares.length ? shares[i] : 0) / 100).clamp(0.02, 1.0),
                  decoration: BoxDecoration(
                    color: i < shares.length && shares[i] == best && best > 0 ? C.greenBright : C.cyan.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 4),
                Text(_names[i], style: T.tiny.copyWith(color: C.text3)),
              ]),
            ),
          ),
      ]),
    );
  }
}

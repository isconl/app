/// BI26121394 (Sconl, 13 Dec 2026: "a dedicated view for the mental state/mood... rationale for each value... the
/// lines, they are to be smooth, when i hover i should see the exact values... for longer periods of time, i need the
/// values averaged out for the line to still maintain its elegance").
///
/// Reads `GET /api/personal/mood` (vault personal/mood.json): `days` of up to eight dimensions (0 to 10) with `why`
/// (a reason per dimension), `summary`, `source` (claude, groq, heuristic), `confidence` and `patterns`; top-level
/// `patterns` [{id, title, text, days}] and `method`. Long ranges are drawn from bucket means so the line stays smooth;
/// the exact numbers are always one touch away. Private, under the veil; offline from the last snapshot.
library;

import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../widgets/common.dart';
import '../widgets/privacy_veil.dart';
import '../widgets/rhythm_charts.dart' show MoodAspect, moodAspects, moodRanges;

/// The eight dimensions: the first five keep the colours the Rhythm card already uses.
const mindAspects = <MoodAspect>[
  ...moodAspects,
  MoodAspect('agency', 'Agency', Color(0xFF4FB0A5)),
  MoodAspect('connection', 'Connection', Color(0xFFD98A4F)),
  MoodAspect('worth', 'Worth', Color(0xFFD9C15C)),
];

/// Days per point for a range: daily up to 28 days, then 3-day, weekly and cycle (28-day) means.
int bucketDays(int rangeDays) => rangeDays <= 28 ? 1 : rangeDays <= 84 ? 3 : rangeDays <= 365 ? 7 : 28;

class MoodBucket {
  MoodBucket(this.index, this.start, this.end, this.rows, this.means);
  final int index;
  final DateTime start, end;

  /// The days in this bucket that have a reading, oldest first.
  final List<Map<String, dynamic>> rows;

  /// Mean per dimension over the days that have it; a dimension with no reading is absent (a gap, never a zero).
  final Map<String, double> means;

  int get n => rows.length;
}

double? _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

/// Splits the [rangeDays] days ending [today] into buckets of [bucketDays] days, counted back from today, and averages
/// each dimension over the days that have it. Pure, so it is tested.
List<MoodBucket> moodBuckets(List<Map<String, dynamic>> rows, DateTime today, int rangeDays, {List<MoodAspect> aspects = mindAspects}) {
  final size = bucketDays(rangeDays);
  final end = DateTime(today.year, today.month, today.day);
  final count = (rangeDays / size).ceil();
  final byDay = <String, Map<String, dynamic>>{};
  for (final r in rows) {
    final d = DateTime.tryParse(fmt.s(r['date']));
    if (d != null) byDay[fmt.isoDate(d)] = r;
  }
  final out = <MoodBucket>[];
  for (var b = 0; b < count; b++) {
    // Bucket 0 is the oldest.
    final bEnd = end.subtract(Duration(days: (count - 1 - b) * size));
    final bStart = bEnd.subtract(Duration(days: size - 1));
    final inside = <Map<String, dynamic>>[];
    for (var k = 0; k < size; k++) {
      final r = byDay[fmt.isoDate(bStart.add(Duration(days: k)))];
      if (r != null) inside.add(r);
    }
    final means = <String, double>{};
    for (final a in aspects) {
      final vs = [for (final r in inside) if (_num(r[a.key]) != null) _num(r[a.key])!.clamp(0, 10).toDouble()];
      if (vs.isNotEmpty) means[a.key] = vs.reduce((x, y) => x + y) / vs.length;
    }
    out.add(MoodBucket(b, bStart, bEnd, inside, means));
  }
  return out;
}

/// Mean of a dimension over buckets weighted by their days, or null.
double? rangeMean(List<MoodBucket> buckets, String key) {
  var sum = 0.0, n = 0;
  for (final b in buckets) {
    for (final r in b.rows) {
      final v = _num(r[key]);
      if (v != null) {
        sum += v;
        n++;
      }
    }
  }
  return n == 0 ? null : sum / n;
}

String _d(DateTime d) => '${d.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]}';

String bucketLabel(MoodBucket b) => b.start == b.end ? _d(b.end) : '${_d(b.start)} to ${_d(b.end)}';

class MindView extends StatefulWidget {
  const MindView({super.key, this.today});
  final DateTime? today;

  @override
  State<MindView> createState() => _MindViewState();
}

class _MindViewState extends State<MindView> {
  int _range = 1;
  final Set<String> _hidden = {'agency', 'connection', 'worth'};
  String _lead = 'mood';
  bool _method = false;

  @override
  Widget build(BuildContext context) {
    final snap = AppScope.of(context).store.moodMetrics;
    if (!snap.hasData && !snap.loading) snap.refresh();
    return Veiled(
      child: ListenableBuilder(
        listenable: snap,
        builder: (context, _) {
          final data = fmt.m(snap.value);
          final rows = fmt.lm(data['days']);
          final today = widget.today ?? DateTime.now();
          final days = moodRanges[_range].$2;
          final buckets = moodBuckets(rows, today, days);
          final previous = moodBuckets(rows, today.subtract(Duration(days: days)), days);
          final patterns = fmt.lm(data['patterns']);
          final shown = [for (final a in mindAspects) if (!_hidden.contains(a.key)) a];
          return ListView(
            key: const Key('mind-view'),
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 96),
            children: [
              Wrap(runSpacing: 4, children: [
                for (var i = 0; i < moodRanges.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      key: Key('mind-range-${moodRanges[i].$1}'),
                      label: Text(moodRanges[i].$1, style: T.tiny),
                      selected: _range == i,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _range = i),
                    ),
                  ),
              ]),
              const SizedBox(height: 10),
              _summary(buckets, previous, shown),
              const SizedBox(height: 12),
              Panel(
                padding: const EdgeInsets.fromLTRB(6, 14, 12, 8),
                child: SizedBox(
                  height: 220,
                  child: buckets.every((b) => b.n == 0)
                      ? Center(
                          key: const Key('mind-empty'),
                          child: Text(snap.hasData ? 'No readings in this range yet.' : 'The notes analysis has not answered yet.',
                              style: T.small.copyWith(color: C.text3)),
                        )
                      : _chart(context, buckets, shown),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 10, runSpacing: 6, children: [
                for (final a in mindAspects)
                  GestureDetector(
                    key: Key('mind-legend-${a.key}'),
                    onTap: () => setState(() {
                      if (_hidden.contains(a.key)) {
                        _hidden.remove(a.key);
                        _lead = a.key;
                      } else if (_lead == a.key) {
                        _hidden.add(a.key);
                        _lead = mindAspects.firstWhere((x) => !_hidden.contains(x.key), orElse: () => a).key;
                      } else {
                        _lead = a.key;
                      }
                    }),
                    onLongPress: () => setState(() => _hidden.contains(a.key) ? _hidden.remove(a.key) : _hidden.add(a.key)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Container(width: 12, height: 3, decoration: BoxDecoration(color: _hidden.contains(a.key) ? C.text3 : a.color, borderRadius: BorderRadius.circular(2))),
                      const SizedBox(width: 5),
                      Text(a.label, style: T.tiny.copyWith(color: _hidden.contains(a.key) ? C.text3 : (a.key == _lead ? C.text : C.text2), fontWeight: a.key == _lead ? FontWeight.w700 : null)),
                    ]),
                  ),
              ]),
              const SizedBox(height: 4),
              Text('Tap a name to show it or lead with it; touch the chart for the exact values.', style: T.tiny.copyWith(color: C.text3)),
              if (patterns.isNotEmpty) ...[
                const SectionLabel('Patterns'),
                for (final p in patterns.take(8))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Panel(
                      key: Key('mind-pattern-${fmt.s(p['id'])}'),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(fmt.s(p['title']), style: T.w600(T.body2)),
                        if (fmt.s(p['text']).isNotEmpty)
                          Padding(padding: const EdgeInsets.only(top: 3), child: VeilText(fmt.s(p['text']), style: T.small.copyWith(color: C.text2, height: 1.45))),
                        if (fmt.lm(p['days']).isNotEmpty || (p['days'] is List && (p['days'] as List).isNotEmpty))
                          Padding(padding: const EdgeInsets.only(top: 4), child: Text('${(p['days'] as List).length} days', style: T.tiny.copyWith(color: C.text3))),
                      ]),
                    ),
                  ),
              ],
              const SectionLabel('Days'),
              for (final r in [...rows]..sort((a, b) => fmt.s(b['date']).compareTo(fmt.s(a['date']))))
                if (_inRange(r, today, days)) _dayRow(context, r),
              const SizedBox(height: 14),
              GestureDetector(
                key: const Key('mind-honesty'),
                onTap: () => setState(() => _method = !_method),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text('A record from your notes and work times, not a diagnosis.', style: T.tiny.copyWith(color: C.text3))),
                    Icon(_method ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 16, color: C.text3),
                  ]),
                  if (_method && fmt.s(data['method']).isNotEmpty)
                    Padding(padding: const EdgeInsets.only(top: 6), child: Text(fmt.s(data['method']), style: T.tiny.copyWith(color: C.text3, height: 1.5))),
                ]),
              ),
            ],
          );
        },
      ),
    );
  }

  bool _inRange(Map<String, dynamic> r, DateTime today, int days) {
    final d = DateTime.tryParse(fmt.s(r['date']));
    if (d == null) return false;
    final diff = DateTime(today.year, today.month, today.day).difference(DateTime(d.year, d.month, d.day)).inDays;
    return diff >= 0 && diff < days;
  }

  Widget _summary(List<MoodBucket> now, List<MoodBucket> before, List<MoodAspect> shown) {
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final a in shown)
        Builder(builder: (context) {
          final m = rangeMean(now, a.key);
          final p = rangeMean(before, a.key);
          final delta = m == null || p == null ? null : m - p;
          return Container(
            key: Key('mind-summary-${a.key}'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: a.color.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: a.color.withValues(alpha: 0.30)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(a.label.toUpperCase(), style: T.monoSmall.copyWith(fontSize: 9, color: a.color, letterSpacing: 0.8)),
              Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                VeilText(m == null ? '-' : m.toStringAsFixed(1), style: T.title.copyWith(fontWeight: FontWeight.w700)),
                if (delta != null) ...[
                  const SizedBox(width: 6),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: VeilText('${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(1)}',
                        style: T.tiny.copyWith(color: (a.key == 'stress' ? -delta : delta) >= 0 ? C.greenBright : C.amber)),
                  ),
                ],
              ]),
            ]),
          );
        }),
    ]);
  }

  Widget _chart(BuildContext context, List<MoodBucket> buckets, List<MoodAspect> shown) {
    final order = [...shown]..sort((a, b) => a.key == _lead ? 1 : (b.key == _lead ? -1 : 0));
    final bars = <LineChartBarData>[];
    final barAspect = <MoodAspect>[];
    for (final a in order) {
      // A gap breaks the line: consecutive runs become their own segments.
      final spots = <FlSpot>[];
      for (final b in buckets) {
        final v = b.means[a.key];
        spots.add(v == null ? FlSpot.nullSpot : FlSpot(b.index.toDouble(), v));
      }
      if (spots.every((s) => s.isNull())) continue;
      final lead = a.key == _lead;
      bars.add(LineChartBarData(
        spots: spots,
        isCurved: true,
        curveSmoothness: 0.35,
        preventCurveOverShooting: true,
        color: lead ? a.color : a.color.withValues(alpha: 0.75),
        barWidth: lead ? 2.4 : 1.8,
        isStrokeCapRound: true,
        dotData: const FlDotData(show: false),
        belowBarData: BarAreaData(
          show: lead,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [a.color.withValues(alpha: 0.22), a.color.withValues(alpha: 0.0)],
          ),
        ),
      ));
      barAspect.add(a);
    }
    final n = buckets.length;
    return VeilValue(
      sigma: 8,
      child: LineChart(
        key: const Key('mind-chart'),
        LineChartData(
          minX: 0,
          maxX: math.max(1, n - 1).toDouble(),
          minY: 0,
          maxY: 10,
          gridData: FlGridData(
            drawVerticalLine: false,
            horizontalInterval: 2.5,
            checkToShowHorizontalLine: (v) => v > 0 && v < 10,
            getDrawingHorizontalLine: (_) => FlLine(color: C.border.withValues(alpha: 0.55), strokeWidth: 0.6, dashArray: const [3, 4]),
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
                interval: math.max(1, (n / 4).floorToDouble()),
                getTitlesWidget: (v, _) {
                  final i = v.round();
                  if (i < 0 || i >= n) return const SizedBox.shrink();
                  final d = buckets[i].end;
                  return Text(n > 60 ? '${d.month}/${d.year % 100}' : '${d.day}/${d.month}', style: T.tiny.copyWith(color: C.text3, fontSize: 9));
                },
              ),
            ),
          ),
          lineTouchData: LineTouchData(
            handleBuiltInTouches: true,
            getTouchedSpotIndicator: (bar, idx) => [
              for (final _ in idx)
                TouchedSpotIndicatorData(
                  FlLine(color: C.text3.withValues(alpha: 0.6), strokeWidth: 1),
                  FlDotData(getDotPainter: (s, p, b, i) => FlDotCirclePainter(radius: 3, color: b.color ?? C.text, strokeWidth: 0)),
                ),
            ],
            touchTooltipData: LineTouchTooltipData(
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipColor: (_) => C.surface.withValues(alpha: 0.96),
              getTooltipItems: (spots) {
                final out = <LineTooltipItem?>[];
                for (var k = 0; k < spots.length; k++) {
                  final s = spots[k];
                  final a = barAspect[s.barIndex];
                  final b = buckets[s.x.round()];
                  final head = k == 0 ? '${bucketLabel(b)}${b.n > 1 || bucketDays(n) > 1 ? ' · average of ${b.n} ${b.n == 1 ? 'day' : 'days'}' : ''}\n' : '';
                  out.add(LineTooltipItem(head, T.tiny.copyWith(color: C.text3), textAlign: TextAlign.left, children: [
                    TextSpan(text: '${a.label} ${s.y.toStringAsFixed(1)}', style: T.tiny.copyWith(color: a.color, fontWeight: FontWeight.w700)),
                  ]));
                }
                return out;
              },
            ),
            touchCallback: (event, resp) {
              if (event is FlTapUpEvent) {
                final s = resp?.lineBarSpots;
                if (s != null && s.isNotEmpty) _openBucket(context, buckets[s.first.x.round()]);
              }
            },
          ),
          lineBarsData: bars,
        ),
        duration: const Duration(milliseconds: 280),
      ),
    );
  }

  Widget _dayRow(BuildContext context, Map<String, dynamic> r) {
    final d = DateTime.tryParse(fmt.s(r['date']));
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Panel(
        key: Key('mind-day-${fmt.s(r['date'])}'),
        onTap: () => openMindDay(context, r),
        child: Row(children: [
          SizedBox(width: 56, child: Text(d == null ? fmt.s(r['date']) : _d(d), style: T.monoSmall.copyWith(color: C.text2))),
          Expanded(
            child: VeilText(fmt.s(r['summary']).isEmpty ? 'No summary' : fmt.s(r['summary']), maxLines: 2, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text2)),
          ),
          const SizedBox(width: 6),
          for (final a in moodAspects.take(3))
            if (_num(r[a.key]) != null)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: VeilText(_num(r[a.key])!.toStringAsFixed(1), style: T.monoSmall.copyWith(color: a.color)),
              ),
        ]),
      ),
    );
  }

  void _openBucket(BuildContext context, MoodBucket b) {
    if (b.n == 0) return;
    if (b.n == 1) return openMindDay(context, b.rows.single);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: C.panel,
      builder: (ctx) => SafeArea(
        child: ListView(
          key: const Key('mind-bucket-sheet'),
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text(bucketLabel(b), style: T.title),
            Text('average of ${b.n} days', style: T.tiny.copyWith(color: C.text3)),
            const SizedBox(height: 10),
            for (final r in b.rows.reversed) _dayRow(ctx, r),
          ],
        ),
      ),
    );
  }
}

/// One day's reading: every dimension with its reason, where the reading came from and how sure it is.
void openMindDay(BuildContext context, Map<String, dynamic> r) {
  final why = fmt.m(r['why']);
  final d = DateTime.tryParse(fmt.s(r['date']));
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: C.panel,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
        child: ListView(
          key: const Key('mind-day-sheet'),
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
          children: [
            Row(children: [
              Expanded(child: Text(d == null ? fmt.s(r['date']) : '${_d(d)} ${d.year}', style: T.title)),
              if (fmt.s(r['source']).isNotEmpty) _chip(fmt.s(r['source']), C.cyan),
              if (fmt.s(r['confidence']).isNotEmpty) ...[const SizedBox(width: 6), _chip('${fmt.s(r['confidence'])} confidence', C.text3)],
            ]),
            if (fmt.s(r['summary']).isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 8), child: Text(fmt.s(r['summary']), style: T.body2.copyWith(color: C.text2, height: 1.5))),
            const SizedBox(height: 12),
            for (final a in mindAspects)
              if (_num(r[a.key]) != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(
                      width: 92,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(a.label.toUpperCase(), style: T.monoSmall.copyWith(fontSize: 9.5, color: a.color, letterSpacing: 0.8)),
                        Text(_num(r[a.key])!.toStringAsFixed(1), style: T.title.copyWith(fontWeight: FontWeight.w700)),
                      ]),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          fmt.s(why[a.key]).isEmpty ? 'No reason recorded for this day.' : fmt.s(why[a.key]),
                          style: T.small.copyWith(color: fmt.s(why[a.key]).isEmpty ? C.text3 : C.text2, height: 1.45),
                        ),
                      ),
                    ),
                  ]),
                ),
          ],
        ),
      ),
    ),
  );
}

Widget _chip(String s, Color c) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(20)),
      child: Text(s, style: T.tiny.copyWith(color: c)),
    );

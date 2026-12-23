/// BI26121394 (Sconl, 13 Dec 2026: "a dedicated view for the mental state/mood... rationale for each value... the
/// lines, they are to be smooth, when i hover i should see the exact values... for longer periods of time, i need the
/// values averaged out for the line to still maintain its elegance").
///
/// BI26121514 (Sconl, 15 Dec 2026), the Mind view (was "Mental state", now one word):
/// - every value on a -5..+5 scale with zero as the neutral centre line (old 5 is 0, old 0 is -5, old 10 is +5);
///   stress is plotted inverted, so high stress pulls below zero and subtracts from the average;
/// - an Average line, thicker and in full colour, the others thinner and muted; tap any card above the chart to focus
///   its line (the coloured cards are the key, no legend under the chart);
/// - pinch (phone) or scroll and drag (web and desktop) to zoom, from ten years down to single days, with a reset;
/// - patterns open one at a time, speak to him ("You ...") and show their evidence; days open as a pop-up card.
///
/// BI26121605 (Sconl, 16 Dec 2026), v2: the feature is called **Wellbeing** (one word for mood, energy, stress, focus,
/// rest, agency, connection and worth). Rhythm's overview shows one combined graph with the Average as its focus and no
/// key; Insights holds everything inline (stats, graph, patterns, days) and only a chosen day pops up. Cards show the
/// day's actual value in white and the change from the day before in yellow. Yesterday and Today buttons sit under
/// every graph, Today at the right edge in primary green. Pattern titles are exactly five words, spoken to "you".
///
/// Reads `GET /api/personal/mood` (vault personal/mood.json): `days` of up to eight dimensions (0 to 10 as stored) with
/// `why`, `summary`, `source`, `confidence`; top-level `patterns` [{id, title, text, days, evidence?}] and `method`.
/// Private, under the veil; offline from the last snapshot.
library;

import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../app_scope.dart';
import '../../services/habit_center.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../widgets/common.dart';
import '../widgets/privacy_veil.dart';
import '../widgets/rhythm_charts.dart' show MoodAspect, moodAspects, moodRanges;

/// BI26121523 (Sconl, 15 Dec 2026: the watch's data "contributing to the mental state graph"): last night's sleep from
/// the watch (Health Connect), as a line beside the read ones and a part of the average on the days it exists.
const sleepAspect = MoodAspect('sleep', 'Sleep', Color(0xFF8C7CF0));

/// Sleep minutes on the 0..10 scale the readings use: 3 hours or less is 0, 8 hours or more is 10.
double sleepScore(int minutes) => ((minutes / 60 - 3) * 2).clamp(0, 10).toDouble();

/// The mood rows with the watch's sleep for that day added as `sleep`, where the day has a reading of each.
List<Map<String, dynamic>> withSleep(List<Map<String, dynamic>> rows, Map<String, int?> sleepByDay) => [
      for (final r in rows)
        if (sleepByDay[fmt.s(r['date'])] case final int m when m > 0) {...r, 'sleep': sleepScore(m)} else r,
    ];

/// The dimensions: the first five keep the colours the Rhythm card already uses, then the self lines and sleep.
const mindAspects = <MoodAspect>[
  ...moodAspects,
  sleepAspect,
  MoodAspect('agency', 'Agency', Color(0xFF4FB0A5)),
  MoodAspect('connection', 'Connection', Color(0xFFD98A4F)),
  MoodAspect('worth', 'Worth', Color(0xFFD9C15C)),
];

/// The state lines (Rhythm's Mind card) and the self lines (its Worth card).
const mindStateAspects = <MoodAspect>[...moodAspects, sleepAspect];
const mindSelfAspects = <MoodAspect>[
  MoodAspect('worth', 'Worth', Color(0xFFD9C15C)),
  MoodAspect('connection', 'Connection', Color(0xFFD98A4F)),
  MoodAspect('agency', 'Agency', Color(0xFF4FB0A5)),
];

/// The average line: white-ish so it reads above every colour.
const mindAverage = MoodAspect('avg', 'Average', Color(0xFFE6EDF3));

/// Dimensions where more is worse: plotted inverted so they pull the average down.
const mindInverted = {'stress'};

/// Days per point for a range: daily up to 28 days, then 3-day, weekly and cycle (28-day) means.
int bucketDays(int rangeDays) => rangeDays <= 28 ? 1 : rangeDays <= 84 ? 3 : rangeDays <= 365 ? 7 : 28;

double? _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

/// A stored 0..10 reading on the -5..+5 scale (stress inverted). Pure, so it is tested.
double centred(String key, double raw) {
  final v = raw.clamp(0, 10).toDouble() - 5;
  return mindInverted.contains(key) ? -v : v;
}

/// A day's value for [key] on the -5..+5 scale; for `avg`, the mean of [aspects] that have a reading.
double? dayValue(Map<String, dynamic> r, String key, {List<MoodAspect> aspects = mindAspects}) {
  if (key == mindAverage.key) {
    final vs = [for (final a in aspects) if (_num(r[a.key]) != null) centred(a.key, _num(r[a.key])!)];
    return vs.isEmpty ? null : vs.reduce((x, y) => x + y) / vs.length;
  }
  final v = _num(r[key]);
  return v == null ? null : centred(key, v);
}

/// BI26121801 (Sconl, 18 Dec 2026: "improve the patterns in wellbeing"): the newest day a pattern names, or ''.
String patternLatest(Map<String, dynamic> p) {
  final ds = p['days'] is List ? [for (final e in p['days'] as List) '$e'] : const <String>[];
  return ds.isEmpty ? '' : ds.reduce((a, b) => a.compareTo(b) > 0 ? a : b);
}

/// Is a pattern still live: seen within [withinDays] of [today]? One with no dated days counts as live.
bool patternActive(Map<String, dynamic> p, DateTime today, {int withinDays = 7}) {
  final d = DateTime.tryParse(patternLatest(p));
  if (d == null) return true;
  return DateTime(today.year, today.month, today.day).difference(DateTime(d.year, d.month, d.day)).inDays <= withinDays;
}

/// Patterns in the order worth reading: live ones first, then the one seen most recently, then the one seen on the
/// most days, then high confidence over medium over low. Pure, so it is tested.
List<Map<String, dynamic>> orderPatterns(List<Map<String, dynamic>> ps, DateTime today) {
  int conf(Map<String, dynamic> p) => switch (fmt.s(p['confidence']).toLowerCase()) { 'high' => 2, 'medium' => 1, _ => 0 };
  int n(Map<String, dynamic> p) => p['days'] is List ? (p['days'] as List).length : 0;
  return [...ps]..sort((a, b) {
      final la = patternActive(a, today), lb = patternActive(b, today);
      if (la != lb) return la ? -1 : 1;
      final byDate = patternLatest(b).compareTo(patternLatest(a));
      if (byDate != 0) return byDate;
      final byDays = n(b).compareTo(n(a));
      return byDays != 0 ? byDays : conf(b).compareTo(conf(a));
    });
}

class MoodBucket {
  MoodBucket(this.index, this.start, this.end, this.rows, this.means);
  final int index;
  final DateTime start, end;

  /// The days in this bucket that have a reading, oldest first.
  final List<Map<String, dynamic>> rows;

  /// Mean per dimension (stored 0..10 scale) over the days that have it; absent means a gap, never a zero.
  final Map<String, double> means;

  int get n => rows.length;
}

/// Splits the [rangeDays] days ending [today] into buckets of [size] days (default [bucketDays]), counted back from
/// today, and averages each dimension over the days that have it. Pure, so it is tested.
List<MoodBucket> moodBuckets(List<Map<String, dynamic>> rows, DateTime today, int rangeDays,
    {List<MoodAspect> aspects = mindAspects, int? size}) {
  final sz = size ?? bucketDays(rangeDays);
  final end = DateTime(today.year, today.month, today.day);
  final count = (rangeDays / sz).ceil();
  final byDay = <String, Map<String, dynamic>>{};
  for (final r in rows) {
    final d = DateTime.tryParse(fmt.s(r['date']));
    if (d != null) byDay[fmt.isoDate(d)] = r;
  }
  final out = <MoodBucket>[];
  for (var b = 0; b < count; b++) {
    final bEnd = end.subtract(Duration(days: (count - 1 - b) * sz));
    final bStart = bEnd.subtract(Duration(days: sz - 1));
    final inside = <Map<String, dynamic>>[];
    for (var k = 0; k < sz; k++) {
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

/// Mean of a dimension (stored scale) over buckets weighted by their days, or null.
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

/// Mean on the -5..+5 scale of [key] (or `avg` over [aspects]) across the buckets' days, or null.
double? rangeCentred(List<MoodBucket> buckets, String key, {List<MoodAspect> aspects = mindAspects}) {
  var sum = 0.0, n = 0;
  for (final b in buckets) {
    for (final r in b.rows) {
      final v = dayValue(r, key, aspects: aspects);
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

String signed(double v) => '${v > 0.05 ? '+' : ''}${v.toStringAsFixed(1)}';

/// Speaks a pattern to him: "He does", "his", "him" become "You do", "your", "you". Pure, so it is tested.
String toSecondPerson(String s) {
  var t = s;
  const pairs = [
    ('Sconl is', 'You are'), ('Sconl has', 'You have'), ('Sconl does', 'You do'), ("Sconl's", 'Your'),
    ('He is', 'You are'), ('he is', 'you are'), ('He has', 'You have'), ('he has', 'you have'),
    ('He does', 'You do'), ('he does', 'you do'), ('He was', 'You were'), ('he was', 'you were'),
    ("He's", "You're"), ("he's", "you're"), ('himself', 'yourself'),
  ];
  for (final (a, b) in pairs) {
    t = t.replaceAll(RegExp('\\b${RegExp.escape(a)}\\b'), b);
  }
  t = t.replaceAllMapped(RegExp(r'\bHis\b'), (_) => 'Your');
  t = t.replaceAllMapped(RegExp(r'\bhis\b'), (_) => 'your');
  t = t.replaceAllMapped(RegExp(r'\bhim\b'), (_) => 'you');
  t = t.replaceAllMapped(RegExp(r'\bHe (\w+?)s\b'), (m) => 'You ${m.group(1)}');
  t = t.replaceAllMapped(RegExp(r'\bhe (\w+?)s\b'), (m) => 'you ${m.group(1)}');
  t = t.replaceAllMapped(RegExp(r'\bSconl (\w+?)s\b'), (m) => 'You ${m.group(1)}');
  return t;
}

/// The feature's name wherever it is printed (BI26121605).
const wellbeingName = 'Wellbeing';

/// A pattern title as exactly its first five words, no ellipsis and no trailing punctuation (Sconl, 16 Dec 2026:
/// "limit them at exactly five words long"). Shorter titles stay as they are. Pure, so it is tested.
String fiveWords(String s) {
  final w = s.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
  final t = w.take(5).join(' ');
  return t.replaceAll(RegExp(r'[\s,;:.\-–—]+$'), '');
}

/// The row for [day], or null.
Map<String, dynamic>? rowOn(List<Map<String, dynamic>> rows, DateTime day) {
  final k = fmt.isoDate(day);
  for (final r in rows) {
    final d = DateTime.tryParse(fmt.s(r['date']));
    if (d != null && fmt.isoDate(d) == k) return r;
  }
  return null;
}

/// The latest reading of [key] on or before [today] and its change from the reading before it, both on the -5..+5
/// scale. Pure, so it is tested.
(double?, double?) latestWithChange(List<Map<String, dynamic>> rows, String key, DateTime today, {List<MoodAspect> aspects = mindAspects}) {
  final end = fmt.isoDate(today);
  final sorted = [for (final r in rows) if (fmt.s(r['date']).compareTo(end) <= 0 && fmt.s(r['date']).length >= 10) r]
    ..sort((a, b) => fmt.s(b['date']).compareTo(fmt.s(a['date'])));
  final vs = <double>[];
  for (final r in sorted) {
    final v = dayValue(r, key, aspects: aspects);
    if (v != null) vs.add(v);
    if (vs.length == 2) break;
  }
  if (vs.isEmpty) return (null, null);
  return (vs.first, vs.length < 2 ? null : vs.first - vs[1]);
}

/// The best and worst days by Average over the [days] days ending [today]. Pure, so it is tested.
(Map<String, dynamic>?, Map<String, dynamic>?) bestAndWorst(List<Map<String, dynamic>> rows, DateTime today, int days) {
  final end = DateTime(today.year, today.month, today.day);
  final start = end.subtract(Duration(days: days - 1));
  Map<String, dynamic>? best, worst;
  double? hi, lo;
  for (final r in rows) {
    final d = DateTime.tryParse(fmt.s(r['date']));
    if (d == null || d.isBefore(start) || d.isAfter(end)) continue;
    final v = dayValue(r, mindAverage.key);
    if (v == null) continue;
    if (hi == null || v > hi) (hi, best) = (v, r);
    if (lo == null || v < lo) (lo, worst) = (v, r);
  }
  return (best, worst);
}

// ── the shared chart ─────────────────────────────────────────────────────────

/// The Mind chart: cards on top (Average first), a -5..+5 graph with a zero line, zoom and reset. Used full size in
/// [MindView] and compact on Rhythm, where a tap anywhere on it opens the full view.
class MindChart extends StatefulWidget {
  const MindChart({
    super.key,
    required this.rows,
    this.aspects = mindAspects,
    this.today,
    this.compact = false,
    this.onOpen,
    this.unavailable = false,
    this.onBucket,
    this.keyPrefix = 'mind',
    this.showCards = true,
    this.onDay,
  });

  final List<Map<String, dynamic>> rows;
  final List<MoodAspect> aspects;
  final DateTime? today;
  final bool compact;

  /// Compact only: tap on the chart opens the full view.
  final VoidCallback? onOpen;
  final bool unavailable;
  final void Function(MoodBucket b)? onBucket;
  final String keyPrefix;

  /// BI26121605: the overview's combined graph has no key; the colour and label on the cards do that job in Insights.
  final bool showCards;

  /// BI26121605: Yesterday and Today under the graph; the day's row is null when it has no reading yet.
  final void Function(DateTime day, Map<String, dynamic>? row)? onDay;

  @override
  State<MindChart> createState() => _MindChartState();
}

class _MindChartState extends State<MindChart> {
  int _range = 1;
  String _focus = mindAverage.key;
  final _zoom = TransformationController();
  double _scale = 1;

  @override
  void initState() {
    super.initState();
    _zoom.addListener(_onZoom);
  }

  void _onZoom() {
    final s = _zoom.value.getMaxScaleOnAxis();
    // Re-bucket only when the level of detail changes, not on every frame of a pinch.
    if (bucketDays(_visibleDays(s)) != bucketDays(_visibleDays(_scale))) setState(() => _scale = s);
    _scale = s;
  }

  int get _days => moodRanges[_range].$2;
  int _visibleDays(double scale) => math.max(1, (_days / scale).ceil());

  @override
  void dispose() {
    _zoom.removeListener(_onZoom);
    _zoom.dispose();
    super.dispose();
  }

  void _reset() {
    _zoom.value = Matrix4.identity();
    setState(() => _scale = 1);
  }

  @override
  Widget build(BuildContext context) {
    final today = widget.today ?? DateTime.now();
    final size = bucketDays(_visibleDays(_scale));
    final buckets = moodBuckets(widget.rows, today, _days, aspects: widget.aspects, size: size);
    final empty = buckets.every((b) => b.n == 0);
    final chart = SizedBox(
      height: widget.compact ? 180 : 240,
      child: empty
          ? Center(
              key: Key('${widget.keyPrefix}-empty'),
              child: Text(
                widget.unavailable ? 'The notes analysis has not sent its first day yet. The lines start when it does.' : 'No readings in this range yet.',
                textAlign: TextAlign.center,
                style: T.small.copyWith(color: C.text3),
              ),
            )
          : _chart(buckets, today, size),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _rangeRow(),
      const SizedBox(height: 10),
      if (widget.showCards) ...[_cards(today), const SizedBox(height: 10)],
      if (widget.compact && widget.onOpen != null)
        // The whole chart opens the full view (no separate button), Sconl 15 Dec 2026.
        GestureDetector(key: Key('${widget.keyPrefix}-open'), behavior: HitTestBehavior.opaque, onTap: widget.onOpen, child: AbsorbPointer(child: chart))
      else
        chart,
      if (!widget.compact && !empty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(children: [
            Expanded(
              child: Text(
                _scale > 1.05 ? 'Zoomed to about ${_visibleDays(_scale)} days${size == 1 ? ', each point a day' : ''}' : 'Pinch or scroll to zoom; drag to move',
                style: T.tiny.copyWith(color: C.text3),
              ),
            ),
            if (_scale > 1.05)
              TextButton.icon(
                key: Key('${widget.keyPrefix}-zoom-reset'),
                onPressed: _reset,
                icon: const Icon(Icons.zoom_out_map_rounded, size: 15),
                label: const Text('Reset'),
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              ),
          ]),
        ),
      if (widget.onDay != null) ...[const SizedBox(height: 8), _dayButtons(today)],
    ]);
  }

  /// Yesterday in secondary grey, Today in primary green at the right edge, under the thumb (Sconl, 16 Dec 2026).
  Widget _dayButtons(DateTime today) {
    final t = DateTime(today.year, today.month, today.day);
    final y = t.subtract(const Duration(days: 1));
    const shape = StadiumBorder();
    return Row(children: [
      const Spacer(),
      FilledButton.tonal(
        key: Key('${widget.keyPrefix}-yesterday'),
        style: FilledButton.styleFrom(backgroundColor: C.surface, foregroundColor: C.text2, shape: shape, visualDensity: VisualDensity.compact),
        onPressed: () => widget.onDay!(y, rowOn(widget.rows, y)),
        child: const Text('Yesterday'),
      ),
      const SizedBox(width: 8),
      FilledButton(
        key: Key('${widget.keyPrefix}-today'),
        style: FilledButton.styleFrom(backgroundColor: C.green, foregroundColor: C.textInverse, shape: shape, visualDensity: VisualDensity.compact),
        onPressed: () => widget.onDay!(t, rowOn(widget.rows, t)),
        child: const Text('Today'),
      ),
    ]);
  }

  /// The ranges on one row, Sconl 15 Dec 2026.
  Widget _rangeRow() => Row(children: [
        for (var i = 0; i < moodRanges.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Material(
              color: _range == i ? C.greenBg2 : C.surface,
              shape: StadiumBorder(side: BorderSide(color: _range == i ? C.greenDim : C.border)),
              child: InkWell(
                key: Key('${widget.keyPrefix}-range-${moodRanges[i].$1}'),
                customBorder: const StadiumBorder(),
                onTap: () {
                  HapticFeedback.selectionClick();
                  _zoom.value = Matrix4.identity();
                  setState(() {
                    _range = i;
                    _scale = 1;
                  });
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Center(
                    child: Text(moodRanges[i].$1,
                        style: T.tiny.copyWith(color: _range == i ? C.greenBright : C.text2, fontWeight: _range == i ? FontWeight.w700 : FontWeight.w500)),
                  ),
                ),
              ),
            ),
          ),
        ],
      ]);

  List<MoodAspect> get _all => [mindAverage, ...widget.aspects];

  /// The key: each card's label in its own colour, the day's actual value in white and the change from the day before
  /// in yellow (Sconl, 16 Dec 2026). Tap a card to bring its line forward.
  Widget _cards(DateTime today) {
    return LayoutBuilder(builder: (context, c) {
      final per = c.maxWidth >= 520 ? 5 : (widget.aspects.length <= 3 ? 4 : 3);
      final w = (c.maxWidth - 8 * (per - 1)) / per;
      return Wrap(spacing: 8, runSpacing: 8, children: [
        for (final a in _all)
          SizedBox(
            width: w,
            child: Builder(builder: (context) {
              final (m, delta) = latestWithChange(widget.rows, a.key, today, aspects: widget.aspects);
              final on = _focus == a.key;
              return Material(
                color: a.color.withValues(alpha: on ? 0.16 : 0.06),
                shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: a.color.withValues(alpha: on ? 0.75 : 0.22), width: on ? 1.4 : 1),
                ),
                child: InkWell(
                  key: Key('${widget.keyPrefix}-summary-${a.key}'),
                  customBorder: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(12)),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _focus = on && a.key != mindAverage.key ? mindAverage.key : a.key);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(a.label.toUpperCase(), maxLines: 1, overflow: TextOverflow.fade, softWrap: false,
                          style: T.monoSmall.copyWith(fontSize: 9.5, color: a.color, letterSpacing: 0.6)),
                      const SizedBox(height: 2),
                      Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                        VeilText(m == null ? '-' : signed(m), style: T.title.copyWith(fontWeight: FontWeight.w700, color: C.text)),
                        if (delta != null) ...[
                          const SizedBox(width: 5),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: VeilText(signed(delta), style: T.tiny.copyWith(color: C.amber, fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ]),
                    ]),
                  ),
                ),
              );
            }),
          ),
      ]);
    });
  }

  Widget _chart(List<MoodBucket> buckets, DateTime today, int size) {
    final end = DateTime(today.year, today.month, today.day);
    final start = end.subtract(Duration(days: _days - 1));
    // x is days from the range's first day, so zoom and re-bucketing share one axis.
    double xOf(MoodBucket b) => b.end.difference(start).inDays - (size - 1) / 2;
    final order = [..._all]..sort((a, b) => a.key == _focus ? 1 : (b.key == _focus ? -1 : 0));
    final bars = <LineChartBarData>[];
    final barAspect = <MoodAspect>[];
    for (final a in order) {
      final spots = <FlSpot>[];
      for (final b in buckets) {
        double? v;
        if (a.key == mindAverage.key) {
          final vs = [for (final x in widget.aspects) if (b.means[x.key] != null) centred(x.key, b.means[x.key]!)];
          v = vs.isEmpty ? null : vs.reduce((p, q) => p + q) / vs.length;
        } else if (b.means[a.key] != null) {
          v = centred(a.key, b.means[a.key]!);
        }
        spots.add(v == null ? FlSpot.nullSpot : FlSpot(xOf(b), v));
      }
      if (spots.every((s) => s.isNull())) continue;
      final focus = a.key == _focus;
      final avg = a.key == mindAverage.key;
      bars.add(LineChartBarData(
        spots: spots,
        isCurved: true,
        curveSmoothness: 0.35,
        preventCurveOverShooting: true,
        // BI26121605: with one line chosen, the rest fall further back.
        color: focus ? a.color : a.color.withValues(alpha: _focus == mindAverage.key ? (avg ? 0.45 : 0.28) : (avg ? 0.22 : 0.10)),
        barWidth: focus ? (avg ? 3.2 : 2.8) : (avg ? 2.0 : 1.3),
        isStrokeCapRound: true,
        dotData: const FlDotData(show: false),
        belowBarData: BarAreaData(
          show: focus,
          cutOffY: 0,
          applyCutOffY: true,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [a.color.withValues(alpha: 0.20), a.color.withValues(alpha: 0.0)],
          ),
        ),
        aboveBarData: BarAreaData(
          show: focus,
          cutOffY: 0,
          applyCutOffY: true,
          color: C.amber.withValues(alpha: 0.10),
        ),
      ));
      barAspect.add(a);
    }
    final span = (_days - 1).toDouble();
    return VeilValue(
      sigma: 8,
      child: LineChart(
        key: Key('${widget.keyPrefix}-chart'),
        transformationConfig: FlTransformationConfig(
          scaleAxis: FlScaleAxis.horizontal,
          minScale: 1,
          maxScale: math.max(2.5, _days / 1.5),
          panEnabled: !widget.compact,
          scaleEnabled: !widget.compact,
          trackpadScrollCausesScale: true,
          transformationController: _zoom,
        ),
        LineChartData(
          minX: 0,
          maxX: math.max(1, span),
          minY: -5,
          maxY: 5,
          clipData: const FlClipData.horizontal(),
          gridData: FlGridData(
            drawVerticalLine: false,
            horizontalInterval: 2.5,
            checkToShowHorizontalLine: (v) => v > -5 && v < 5,
            getDrawingHorizontalLine: (v) => v.abs() < 0.01
                ? FlLine(color: C.text3.withValues(alpha: 0.85), strokeWidth: 1.1)
                : FlLine(color: C.border.withValues(alpha: 0.55), strokeWidth: 0.6, dashArray: const [3, 4]),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 24,
                interval: 5,
                getTitlesWidget: (v, _) => Text(v.round() == 0 ? '0' : signed(v).replaceAll('.0', ''), style: T.tiny.copyWith(color: C.text3, fontSize: 9)),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 18,
                interval: math.max(1, (_visibleDays(_scale) / 4).floorToDouble()),
                getTitlesWidget: (v, _) {
                  final d = start.add(Duration(days: v.round()));
                  if (d.isAfter(end)) return const SizedBox.shrink();
                  return Text(_visibleDays(_scale) > 400 ? '${d.month}/${d.year % 100}' : '${d.day}/${d.month}',
                      style: T.tiny.copyWith(color: C.text3, fontSize: 9));
                },
              ),
            ),
          ),
          lineTouchData: LineTouchData(
            enabled: !widget.compact,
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
                  final b = buckets.firstWhere((x) => (xOf(x) - s.x).abs() < 0.01, orElse: () => buckets.last);
                  final head = k == 0 ? '${bucketLabel(b)}${size > 1 ? ' · average of ${b.n} ${b.n == 1 ? 'day' : 'days'}' : ''}\n' : '';
                  out.add(LineTooltipItem(head, T.tiny.copyWith(color: C.text3), textAlign: TextAlign.left, children: [
                    TextSpan(text: '${a.label} ${signed(s.y)}', style: T.tiny.copyWith(color: a.color, fontWeight: FontWeight.w700)),
                  ]));
                }
                return out;
              },
            ),
            touchCallback: (event, resp) {
              if (event is FlTapUpEvent && widget.onBucket != null) {
                final s = resp?.lineBarSpots;
                if (s != null && s.isNotEmpty) {
                  final b = buckets.firstWhere((x) => (xOf(x) - s.first.x).abs() < 0.01, orElse: () => buckets.last);
                  widget.onBucket!(b);
                }
              }
            },
          ),
          lineBarsData: bars,
        ),
        duration: const Duration(milliseconds: 280),
      ),
    );
  }
}

// ── the full view ────────────────────────────────────────────────────────────

/// The Wellbeing body as a column, so Rhythm's Insights can hold it inline (BI26121605): the graph with its key and
/// day buttons, the patterns, the days and the honest line about method. [MindView] wraps it in a scroll view.
class MindInsights extends StatefulWidget {
  const MindInsights({super.key, this.today});
  final DateTime? today;

  @override
  State<MindInsights> createState() => _MindInsightsState();
}

class _MindInsightsState extends State<MindInsights> {
  bool _method = false;
  bool _pastDays = false;
  bool _allPatterns = false;
  final Set<String> _open = {};

  @override
  Widget build(BuildContext context) {
    final snap = AppScope.of(context).store.moodMetrics;
    snap.ensureFresh();
    return Veiled(
      child: ListenableBuilder(
        listenable: snap,
        builder: (context, _) {
          final data = fmt.m(snap.value);
          final rows = withSleep(fmt.lm(data['days']), {
            for (final e in HabitCenter.instance.evidence.entries) e.key: e.value.sleepMin,
          });
          final today = widget.today ?? DateTime.now();
          final patterns = orderPatterns(fmt.lm(data['patterns']), today);
          final byDate = {for (final r in rows) fmt.s(r['date']): r};
          final days = [...rows]..sort((a, b) => fmt.s(b['date']).compareTo(fmt.s(a['date'])));
          final recent = days.take(7).toList();
          final older = days.skip(7).toList();
          return Column(
            key: const Key('mind-view'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Panel(
                padding: const EdgeInsets.fromLTRB(10, 12, 12, 10),
                child: MindChart(
                  rows: rows,
                  today: today,
                  unavailable: !snap.hasData,
                  onBucket: (b) => _openBucket(context, b),
                  onDay: (d, r) => openMindDayOn(context, d, r),
                ),
              ),
              if (patterns.isNotEmpty) ...[
                const SectionLabel('Patterns'),
                for (final p in (_allPatterns ? patterns : patterns.take(5))) _pattern(context, p, today, byDate),
                if (patterns.length > 5)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const Key('mind-all-patterns'),
                      onPressed: () => setState(() => _allPatterns = !_allPatterns),
                      icon: Icon(_allPatterns ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 16),
                      label: Text(_allPatterns ? 'Fewer patterns' : 'All patterns (${patterns.length})'),
                    ),
                  ),
              ],
              const SectionLabel('Days'),
              Wrap(spacing: 8, runSpacing: 8, children: [for (final r in recent) _dayTile(context, r)]),
              if (older.isNotEmpty) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('mind-past-days'),
                    onPressed: () => setState(() => _pastDays = !_pastDays),
                    icon: Icon(_pastDays ? Icons.expand_less_rounded : Icons.history_rounded, size: 16),
                    label: Text(_pastDays ? 'Hide past days' : 'Past days (${older.length})'),
                  ),
                ),
                if (_pastDays) Wrap(spacing: 8, runSpacing: 8, children: [for (final r in older.take(120)) _dayTile(context, r)]),
              ],
              const SizedBox(height: 14),
              GestureDetector(
                key: const Key('mind-honesty'),
                onTap: () => setState(() => _method = !_method),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text('A record from your notes and work times, not a diagnosis. Zero is your neutral; stress is drawn upside down.',
                          style: T.small.copyWith(color: C.text3, height: 1.5)),
                    ),
                    Icon(_method ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 16, color: C.text3),
                  ]),
                  if (_method && fmt.s(data['method']).isNotEmpty)
                    Padding(padding: const EdgeInsets.only(top: 6), child: Text(fmt.s(data['method']), style: T.small.copyWith(color: C.text3, height: 1.55))),
                ]),
              ),
            ],
          );
        },
      ),
    );
  }

  /// One pattern: a five-word title beside a soft accent, the reading spoken to you, and the evidence set apart as a
  /// quiet quote (BI26121605: "improve the aesthetic... how the patterns explanations are also rendered").
  Widget _pattern(BuildContext context, Map<String, dynamic> p, DateTime today, Map<String, Map<String, dynamic>> byDate) {
    final id = fmt.s(p['id']);
    final active = patternActive(p, today);
    final latest = DateTime.tryParse(patternLatest(p));
    final open = _open.contains(id);
    final daysList = p['days'] is List ? (p['days'] as List).map((e) => '$e').toList() : const <String>[];
    final evidence = fmt.s(p['evidence']).isNotEmpty ? fmt.s(p['evidence']) : fmt.s(p['rationale']);
    final dims = p['dimensions'] is List ? (p['dimensions'] as List).map((e) => '$e').toList() : const <String>[];
    MoodAspect? aspectOf(String d) {
      for (final a in mindAspects) {
        if (a.key == d.toLowerCase() || a.label.toLowerCase() == d.toLowerCase()) return a;
      }
      return null;
    }
    final lively = dims.isEmpty ? C.violet : (aspectOf(dims.first)?.color ?? C.violet);
    // A pattern not seen for a week is drawn quieter, so the live ones lead.
    final accent = active ? lively : C.text3;
    final conf = fmt.s(p['confidence']).toLowerCase();
    final subtitle = [
      for (final d in dims.take(3)) aspectOf(d)?.label ?? d,
      if (latest != null) (active ? 'last seen ' : 'quieter since ') + _d(latest),
      if (conf.isNotEmpty) '$conf confidence',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: C.panel,
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: open ? accent.withValues(alpha: 0.45) : C.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('mind-pattern-$id'),
          onTap: () => setState(() => open ? _open.remove(id) : _open.add(id)),
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(width: 4, color: accent.withValues(alpha: open ? 0.9 : 0.5)),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(fiveWords(toSecondPerson(fmt.s(p['title']))), style: T.body.copyWith(fontWeight: FontWeight.w700, color: C.text))),
                      if (daysList.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(color: accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
                          child: Text('${daysList.length} days', style: T.tiny.copyWith(color: accent, fontWeight: FontWeight.w600)),
                        ),
                      const SizedBox(width: 2),
                      Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 20, color: C.text3),
                    ]),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(subtitle, key: Key('mind-pattern-sub-$id'), style: T.tiny.copyWith(color: C.text3)),
                    ],
                    AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: !open
                          ? const SizedBox(width: double.infinity)
                          : Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                if (fmt.s(p['text']).isNotEmpty)
                                  VeilText(toSecondPerson(fmt.s(p['text'])), style: T.prose.copyWith(color: C.text)),
                                if (evidence.isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                                    decoration: BoxDecoration(
                                      color: accent.withValues(alpha: 0.06),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border(left: BorderSide(color: accent.withValues(alpha: 0.6), width: 2)),
                                    ),
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text('THE EVIDENCE', style: T.monoSmall.copyWith(fontSize: 9.5, color: accent, letterSpacing: 0.9)),
                                      const SizedBox(height: 4),
                                      VeilText(toSecondPerson(evidence), style: T.prose),
                                    ]),
                                  ),
                                ],
                                const SizedBox(height: 10),
                                if (daysList.isNotEmpty) ...[
                                  Text('SEEN ON', style: T.monoSmall.copyWith(fontSize: 9.5, color: C.text3, letterSpacing: 0.9)),
                                  const SizedBox(height: 6),
                                ],
                                Wrap(spacing: 6, runSpacing: 6, children: [
                                  // Newest first; a tap opens that day, where the phone holds its reading.
                                  for (final ds in ([...daysList]..sort((a, b) => b.compareTo(a))))
                                    _dayChip(context, ds, byDate[ds], accent),
                                ]),
                              ]),
                            ),
                    ),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _dayChip(BuildContext context, String ds, Map<String, dynamic>? r, Color accent) {
    final d = DateTime.tryParse(ds);
    final label = d == null ? ds : '${_wd(d)} ${_d(d)}';
    if (d == null) return _chip(label, C.text3);
    return InkWell(
      key: Key('mind-pattern-day-$ds'),
      borderRadius: BorderRadius.circular(20),
      onTap: () => openMindDayOn(context, d, r),
      child: _chip(label, r == null ? C.text3 : accent),
    );
  }

  /// A day at a glance: date, its average on the -5..+5 scale, three small bars and the first line of the summary.
  Widget _dayTile(BuildContext context, Map<String, dynamic> r) {
    final d = DateTime.tryParse(fmt.s(r['date']));
    final avg = dayValue(r, mindAverage.key);
    final w = MediaQuery.of(context).size.width >= 700 ? 200.0 : (MediaQuery.of(context).size.width - 28 - 8) / 2;
    return SizedBox(
      width: w,
      child: Panel(
        key: Key('mind-day-${fmt.s(r['date'])}'),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        onTap: () => openMindDay(context, r),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(d == null ? fmt.s(r['date']) : '${_wd(d)} ${_d(d)}', style: T.small.copyWith(color: C.text, fontWeight: FontWeight.w600)),
            ),
            if (avg != null) VeilText(signed(avg), style: T.monoSmall.copyWith(color: avg < 0 ? C.amber : C.greenBright, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 6),
          for (final a in moodAspects.take(3))
            if (dayValue(r, a.key) != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(children: [
                  SizedBox(width: 48, child: Text(a.label, style: T.tiny.copyWith(color: C.text3, fontSize: 10))),
                  Expanded(child: _MiniBar(value: dayValue(r, a.key)!, color: a.color)),
                ]),
              ),
          if (fmt.s(r['summary']).isNotEmpty) ...[
            const SizedBox(height: 4),
            VeilText(fmt.s(r['summary']), maxLines: 2, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text2, height: 1.4)),
          ],
        ]),
      ),
    );
  }

  void _openBucket(BuildContext context, MoodBucket b) {
    if (b.n == 0) return;
    if (b.n == 1) return openMindDay(context, b.rows.single);
    _popup(
      context,
      key: const Key('mind-bucket-sheet'),
      children: [
        Text(bucketLabel(b), style: T.title),
        Text('average of ${b.n} days', style: T.small.copyWith(color: C.text3)),
        const SizedBox(height: 10),
        for (final r in b.rows.reversed)
          Padding(
            padding: const EdgeInsets.only(bottom: Sz.cardGap),
            child: Panel(
              onTap: () => openMindDay(context, r),
              child: Row(children: [
                Expanded(child: Text(fmt.s(r['date']), style: T.monoSmall.copyWith(color: C.text2))),
                if (dayValue(r, mindAverage.key) != null) VeilText(signed(dayValue(r, mindAverage.key)!), style: T.monoSmall),
              ]),
            ),
          ),
      ],
    );
  }
}

/// Wellbeing on its own screen (deep links and search land here); the same body Insights holds inline.
class MindView extends StatelessWidget {
  const MindView({super.key, this.today});
  final DateTime? today;

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 96),
        children: [MindInsights(today: today)],
      );
}

String _wd(DateTime d) => const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d.weekday - 1];

/// A -5..+5 bar around a centre tick.
class _MiniBar extends StatelessWidget {
  const _MiniBar({required this.value, required this.color, this.height = 6});
  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: LayoutBuilder(builder: (context, c) {
          final half = c.maxWidth / 2;
          final len = (value.abs() / 5).clamp(0, 1) * half;
          return Stack(children: [
            Positioned.fill(child: Container(decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(height / 2)))),
            Positioned(
              left: value >= 0 ? half : half - len,
              width: math.max(1.5, len.toDouble()),
              top: 0,
              bottom: 0,
              child: Container(decoration: BoxDecoration(color: value >= 0 ? color : C.amber, borderRadius: BorderRadius.circular(height / 2))),
            ),
            Positioned(left: half - 0.5, width: 1, top: 0, bottom: 0, child: Container(color: C.text3)),
          ]);
        }),
      );
}

/// A pop-up card (Sconl, 15 Dec 2026: "instead of a bottom drawer, a pop up card, and made aesthetic").
void _popup(BuildContext context, {Key? key, required List<Widget> children}) {
  showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: C.panel,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 40),
      shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(24), side: const BorderSide(color: C.border)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 560, maxHeight: MediaQuery.of(ctx).size.height * 0.86),
        child: Stack(children: [
          ListView(key: key, shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 18, 20, 22), children: children),
          Positioned(
            right: 6,
            top: 6,
            child: IconButton(
              tooltip: 'Close',
              onPressed: () => Navigator.pop(ctx),
              icon: const Icon(Icons.close_rounded, size: 18, color: C.text3),
            ),
          ),
        ]),
      ),
    ),
  );
}

/// Today or Yesterday from the buttons: the day's card, or a plain line when it has no reading yet.
void openMindDayOn(BuildContext context, DateTime day, Map<String, dynamic>? r) {
  if (r != null) return openMindDay(context, r);
  _popup(context, key: const Key('mind-day-empty'), children: [
    Padding(padding: const EdgeInsets.only(right: 30), child: Text('${_wd(day)} ${_d(day)}', style: T.title)),
    const SizedBox(height: 10),
    Text('No reading for this day yet. It is written once the day\'s notes have been read.', style: T.prose),
  ]);
}

/// A word for a day's average, so the number has a meaning at a glance.
String dayWord(double avg) => avg >= 2.5
    ? 'A strong day'
    : avg >= 1
        ? 'A good day'
        : avg > -1
            ? 'An even day'
            : avg > -2.5
                ? 'A heavy day'
                : 'A hard day';

/// One day's reading (BI26121605, "this view is very important because it actually helps me understand how my day
/// actually went"): the date, the average with a plain word, the day's summary, then two groups (how you felt; how you
/// stood) where each value has its bar and its reason in readable body text.
void openMindDay(BuildContext context, Map<String, dynamic> r, {String? heading}) {
  final why = fmt.m(r['why']);
  final d = DateTime.tryParse(fmt.s(r['date']));
  final avg = dayValue(r, mindAverage.key);
  Widget group(String title, List<MoodAspect> aspects) {
    final present = [for (final a in aspects) if (_num(r[a.key]) != null) a];
    if (present.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 18),
      Text(title.toUpperCase(), style: T.label.copyWith(color: C.text3, letterSpacing: 1)),
      const SizedBox(height: 8),
      for (final a in present)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: BoxDecoration(color: a.color.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(12), border: Border.all(color: a.color.withValues(alpha: 0.18))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text(a.label, style: T.body2.copyWith(color: a.color, fontWeight: FontWeight.w700)),
              const SizedBox(width: 10),
              Expanded(child: _MiniBar(value: centred(a.key, _num(r[a.key])!), color: a.color, height: 7)),
              const SizedBox(width: 10),
              VeilText(signed(centred(a.key, _num(r[a.key])!)), style: T.body2.copyWith(fontWeight: FontWeight.w700, color: C.text)),
            ]),
            const SizedBox(height: 6),
            Text(
              fmt.s(why[a.key]).isEmpty ? 'No reason recorded for this day.' : toSecondPerson(fmt.s(why[a.key])),
              style: T.prose.copyWith(color: fmt.s(why[a.key]).isEmpty ? C.text3 : C.text2),
            ),
          ]),
        ),
    ]);
  }

  _popup(context, key: const Key('mind-day-sheet'), children: [
    if (heading != null) Text(heading.toUpperCase(), style: T.label.copyWith(color: C.greenBright, letterSpacing: 1)),
    Padding(
      padding: const EdgeInsets.only(right: 30),
      child: Text(d == null ? fmt.s(r['date']) : '${_wd(d)} ${_d(d)} ${d.year}', style: T.title),
    ),
    if (avg != null) ...[
      const SizedBox(height: 10),
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        VeilText(signed(avg), style: T.headline.copyWith(fontSize: 30, fontWeight: FontWeight.w800, color: avg < 0 ? C.amber : C.greenBright)),
        const SizedBox(width: 10),
        Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(dayWord(avg), style: T.body.copyWith(color: C.text2))),
      ]),
    ],
    const SizedBox(height: 8),
    Wrap(spacing: 6, runSpacing: 6, children: [
      if (fmt.s(r['source']).isNotEmpty) _chip(fmt.s(r['source']), C.cyan),
      if (fmt.s(r['confidence']).isNotEmpty) _chip('${fmt.s(r['confidence'])} confidence', C.text3),
    ]),
    if (fmt.s(r['summary']).isNotEmpty)
      Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(12)),
        child: VeilText(toSecondPerson(fmt.s(r['summary'])), style: T.prose.copyWith(color: C.text)),
      ),
    group('How you felt', mindStateAspects),
    group('How you stood', mindSelfAspects),
  ]);
}

Widget _chip(String s, Color c) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(20)),
      child: Text(s, style: T.tiny.copyWith(color: c)),
    );

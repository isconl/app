// BI26121520 (Sconl, 15 Dec 2026): notes analytics in the iSpark overview. Notes per day and over any period, word
// counts, writing time, where notes are taken, when, which courses, the streak and what has been distilled. Every
// number comes from NotesStats (lib/data/notes_analytics.dart); this file only draws.

import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../app_scope.dart';
import '../../data/lesson_notes.dart';
import '../../data/note_entries.dart' show parseNoteEntries, noteWordCount, noteLongDate, noteTime;
import '../../data/note_time.dart';
import '../../data/notes_analytics.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../views/study_notes_view.dart' show openStudyNotes;

const _spaceColors = [
  Color(0xFF3FB950), Color(0xFF58A6FF), Color(0xFFD29922), Color(0xFFBC8CFF),
  Color(0xFFF778BA), Color(0xFF39C5CF), Color(0xFFFF7B72), Color(0xFFA8C95A),
];

/// Flattens note files into pages, the shape the analytics read. Pure, so it is tested.
List<NotePoint> notePointsOf(List<LessonNote> notes, {Map<String, int> writeMs = const {}, Map<String, String> courseTitles = const {}}) {
  final out = <NotePoint>[];
  for (final n in notes) {
    for (final e in parseNoteEntries(n.text)) {
      final text = e.text.trim();
      if (text.isEmpty) continue;
      final at = e.created ?? e.edited ?? n.updatedAt;
      if (at == null) continue;
      String space;
      var course = '', title = '';
      if (n.course == 'app-notes') {
        final head = (n.title ?? '').trim();
        final i = head.indexOf(':');
        space = i > 0 ? head.substring(0, i).trim() : (head.isEmpty ? _pretty(n.file.replaceAll('.md', '')) : head);
      } else {
        space = 'iSpark';
        course = n.course;
        title = courseTitles[n.course] ?? _pretty(n.course);
      }
      final flat = text.replaceAll(RegExp(r'\s+'), ' ');
      out.add(NotePoint(
        id: e.id,
        at: at,
        words: e.locked ? 0 : noteWordCount(text),
        space: space.isEmpty ? 'Other' : space,
        course: course,
        courseTitle: title,
        distilled: e.distilled,
        writeMs: writeMs[e.id] ?? 0,
        preview: e.locked ? 'Private note' : flat.length > 140 ? '${flat.substring(0, 140)}…' : flat,
      ));
    }
  }
  return out;
}

String _pretty(String key) {
  final s = key.replaceAll(RegExp(r'[-_]+'), ' ').trim();
  return s.isEmpty ? key : s[0].toUpperCase() + s.substring(1);
}

String _compact(num v) {
  if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(1)}M';
  if (v >= 10000) return '${(v / 1000).round()}k';
  if (v >= 1000) return '${(v / 1000).toStringAsFixed(1)}k';
  return '${v.round()}';
}

String _mins(double m) {
  if (m < 1) return m <= 0 ? '0 min' : '<1 min';
  if (m < 60) return '${m.round()} min';
  final h = m ~/ 60, r = (m % 60).round();
  return r == 0 ? '$h h' : '$h h $r';
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _dm(DateTime d) => '${d.day} ${_months[d.month - 1]}';

/// The loading shell: reads the phone's notes, the writing times and (when online) the course titles.
class NotesAnalyticsPanel extends StatefulWidget {
  const NotesAnalyticsPanel({super.key});

  @override
  State<NotesAnalyticsPanel> createState() => _NotesAnalyticsPanelState();
}

class _NotesAnalyticsPanelState extends State<NotesAnalyticsPanel> {
  List<NotePoint>? _points;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final services = AppScope.maybeOf(context);
    if (services == null) return;
    final notes = await services.lessonNotes.allNotes();
    final times = await NoteTime.instance.load(services.db);
    final titles = <String, String>{};
    try {
      final res = await services.api.getJson('/api/learning/notes/all');
      for (final n in fmt.lm(fmt.m(res)['notes'])) {
        final t = fmt.s(n['courseTitle']);
        if (t.isNotEmpty) titles[fmt.s(n['course'])] = t;
      }
    } catch (_) {
      // Offline: course keys read as titles.
    }
    if (!mounted) return;
    setState(() => _points = notePointsOf(notes, writeMs: times, courseTitles: titles));
  }

  @override
  Widget build(BuildContext context) {
    final p = _points;
    if (p == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }
    return NotesAnalytics(points: p, onChanged: _load);
  }
}

/// The analytics for given pages (no loading), so it can be drawn from a test.
class NotesAnalytics extends StatefulWidget {
  const NotesAnalytics({super.key, required this.points, this.now, this.onChanged});
  final List<NotePoint> points;
  final DateTime? now;
  final VoidCallback? onChanged;

  @override
  State<NotesAnalytics> createState() => _NotesAnalyticsState();
}

class _NotesAnalyticsState extends State<NotesAnalytics> {
  NotesPeriod _period = NotesPeriod.presets[1];
  int? _focusSpace;

  DateTime get _now => widget.now ?? DateTime.now();

  Future<void> _pickRange() async {
    final now = _now;
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: DateTimeRange(start: now.subtract(const Duration(days: 13)), end: now),
    );
    if (r == null || !mounted) return;
    setState(() => _period = NotesPeriod('${_dm(r.start)} to ${_dm(r.end)}', from: r.start, to: r.end));
  }

  @override
  Widget build(BuildContext context) {
    final s = NotesStats.compute(widget.points, _period, now: _now);
    final spaces = s.notesBySpace.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return Column(
      key: const Key('notes-analytics'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _periodChips(),
        const SizedBox(height: 12),
        _kpis(s),
        const SizedBox(height: 16),
        _NCard(
          title: 'Notes per day',
          caption: _caption(s),
          accent: C.greenBright,
          child: _dailyBars(s),
        ),
        _NCard(
          title: 'Words written',
          caption: '${_compact(s.words)} words · ${s.avgWords.round()} a note on average · longest ${s.longestNoteWords}',
          accent: const Color(0xFF58A6FF),
          child: _wordsLine(s),
        ),
        _NCard(
          title: 'Where you take notes',
          caption: spaces.isEmpty ? 'No notes in this period' : 'Tap a space to see its share of the words',
          accent: const Color(0xFFBC8CFF),
          child: _spaces(s, spaces),
        ),
        _NCard(
          title: 'When you write',
          caption: s.peakHour == null ? 'No notes in this period' : 'Most notes around ${s.peakHour}:00',
          accent: C.amber,
          child: _heat(s),
        ),
        if (s.notesByCourse.isNotEmpty)
          _NCard(title: 'Courses you annotate most', accent: const Color(0xFFF778BA), child: _courses(s)),
        _NCard(
          title: 'Distilled',
          caption: 'Notes a session has read and acted on, and those still waiting',
          accent: C.cyan,
          child: _distilled(s),
        ),
        _NCard(
          title: 'Time writing',
          caption: s.writeMs == 0
              ? 'Timed from 15 Dec 2026, as you type; older notes have no time'
              : '${_mins(s.writeMinutes)} in all · ${_mins(s.notes == 0 ? 0 : s.writeMinutes / s.notes)} a note',
          accent: const Color(0xFF39C5CF),
          child: _writeBars(s),
        ),
      ],
    );
  }

  String _caption(NotesStats s) {
    final ch = NotesStats.change(s.notes, s.prevNotes);
    final cmp = ch == null ? '' : ' · ${ch >= 0 ? '+' : ''}${(ch * 100).round()}% vs the ${s.days} days before';
    final busy = s.busiestDay == null ? '' : ' · busiest ${_dm(s.busiestDay!)} (${s.busiestDayNotes})';
    return '${s.notes} notes in ${s.days} days$cmp$busy. Tap a bar for that day.';
  }

  Widget _periodChips() => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final p in NotesPeriod.presets) _chip(p.label, _period.label == p.label, () => setState(() => _period = p)),
          _chip(_period.from != null ? _period.label : 'Custom', _period.from != null, _pickRange, icon: Icons.date_range_rounded),
        ]),
      );

  Widget _chip(String label, bool on, VoidCallback tap, {IconData? icon}) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Material(
          color: on ? C.greenBg2 : C.surface,
          shape: StadiumBorder(side: BorderSide(color: on ? C.greenDim : C.border)),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () {
              HapticFeedback.selectionClick();
              tap();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (icon != null) ...[Icon(icon, size: 14, color: on ? C.greenBright : C.text2), const SizedBox(width: 6)],
                Text(label, style: T.small.copyWith(color: on ? C.greenBright : C.text2, fontWeight: on ? FontWeight.w600 : FontWeight.w500)),
              ]),
            ),
          ),
        ),
      );

  Widget _kpis(NotesStats s) => LayoutBuilder(builder: (context, c) {
        final w = (c.maxWidth - 10) / 2;
        final tiles = [
          _NKpi('Notes', '${s.notes}', '${s.notesPerDay.toStringAsFixed(1)} a day', C.greenBright, Icons.sticky_note_2_rounded,
              NotesStats.change(s.notes, s.prevNotes)),
          _NKpi('Words', _compact(s.words), '${s.avgWords.round()} per note', const Color(0xFF58A6FF), Icons.notes_rounded,
              NotesStats.change(s.words, s.prevWords)),
          _NKpi('Streak', '${s.currentStreak} d', 'best ${s.longestStreak} d · ${s.activeDays} of ${s.days} days', C.amber,
              Icons.local_fire_department_rounded, null),
          _NKpi('Writing', _mins(s.writeMinutes), s.pending == 0 ? 'all distilled' : '${s.pending} waiting to distil',
              const Color(0xFF39C5CF), Icons.timer_outlined, null),
        ];
        return Wrap(spacing: 10, runSpacing: 10, children: [for (final t in tiles) SizedBox(width: w, child: t)]);
      });

  Widget _dailyBars(NotesStats s) {
    final (vals, per) = NotesStats.bucket(s.notesByDay);
    final maxV = vals.fold<int>(0, math.max);
    final top = maxV <= 0 ? 4.0 : (maxV * 1.25).ceilToDouble();
    final width = math.max(3.0, math.min(14.0, 220 / math.max(1, vals.length)));
    return SizedBox(
      height: 170,
      child: BarChart(
        BarChartData(
          maxY: top,
          gridData: FlGridData(
            drawVerticalLine: false,
            horizontalInterval: math.max(1, top / 3),
            getDrawingHorizontalLine: (_) => const FlLine(color: C.border, strokeWidth: 0.6, dashArray: [3, 4]),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 26,
                interval: math.max(1, top / 3),
                getTitlesWidget: (v, m) => Text('${v.round()}', style: T.tiny.copyWith(color: C.text3, fontSize: 9)),
              ),
            ),
            bottomTitles: AxisTitles(sideTitles: _bottom(s, vals.length, per)),
          ),
          barTouchData: BarTouchData(
            touchCallback: (e, r) {
              if (e is FlTapUpEvent && r?.spot != null && per == 1) _openDay(s, r!.spot!.touchedBarGroupIndex);
            },
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => C.surface,
              getTooltipItem: (g, _, r, _) {
                final d = s.dayAt(g.x * per);
                final label = per == 1 ? _dm(d) : 'from ${_dm(d)}';
                return BarTooltipItem('$label\n${r.toY.round()} notes', T.tiny.copyWith(color: C.text));
              },
            ),
          ),
          barGroups: [
            for (var i = 0; i < vals.length; i++)
              BarChartGroupData(x: i, barRods: [
                BarChartRodData(
                  toY: vals[i].toDouble(),
                  width: width,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: i == vals.length - 1
                        ? const [Color(0xFFD29922), Color(0xFFF2CC60)]
                        : [C.green.withValues(alpha: 0.55), C.greenBright],
                  ),
                  backDrawRodData: BackgroundBarChartRodData(show: true, toY: top, color: C.surface.withValues(alpha: 0.35)),
                ),
              ]),
          ],
        ),
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  SideTitles _bottom(NotesStats s, int n, int per) => SideTitles(
        showTitles: true,
        interval: 1,
        reservedSize: 22,
        getTitlesWidget: (v, m) {
          final i = v.toInt();
          final step = math.max(1, (n / 5).ceil());
          if (i != n - 1 && i % step != 0) return const SizedBox.shrink();
          final d = s.dayAt(i * per);
          return Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(_dm(d), style: T.tiny.copyWith(color: C.text3, fontSize: 9)),
          );
        },
      );

  Widget _wordsLine(NotesStats s) {
    final (vals, per) = NotesStats.bucket(s.wordsByDay, maxBars: 60);
    final maxV = vals.fold<int>(0, math.max);
    final top = maxV <= 0 ? 100.0 : maxV * 1.2;
    const c = Color(0xFF58A6FF);
    return SizedBox(
      height: 150,
      child: LineChart(
        LineChartData(
          minY: 0,
          maxY: top,
          gridData: FlGridData(
            drawVerticalLine: false,
            horizontalInterval: top / 3,
            getDrawingHorizontalLine: (_) => const FlLine(color: C.border, strokeWidth: 0.6, dashArray: [3, 4]),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 32,
                interval: top / 3,
                getTitlesWidget: (v, m) => Text(_compact(v), style: T.tiny.copyWith(color: C.text3, fontSize: 9)),
              ),
            ),
            bottomTitles: AxisTitles(sideTitles: _bottom(s, vals.length, per)),
          ),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => C.surface,
              getTooltipItems: (spots) => [
                for (final sp in spots)
                  LineTooltipItem('${_dm(s.dayAt(sp.x.toInt() * per))}\n${sp.y.round()} words', T.tiny.copyWith(color: C.text)),
              ],
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: [for (var i = 0; i < vals.length; i++) FlSpot(i.toDouble(), vals[i].toDouble())],
              isCurved: true,
              curveSmoothness: 0.3,
              preventCurveOverShooting: true,
              color: c,
              barWidth: 2.4,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [c.withValues(alpha: 0.30), c.withValues(alpha: 0.0)],
                ),
              ),
            ),
          ],
        ),
        duration: const Duration(milliseconds: 500),
      ),
    );
  }

  Widget _spaces(NotesStats s, List<MapEntry<String, int>> spaces) {
    if (spaces.isEmpty) return Text('Nothing yet', style: T.small.copyWith(color: C.text3));
    final total = spaces.fold<int>(0, (a, e) => a + e.value);
    return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
      SizedBox(
        width: 120,
        height: 120,
        child: PieChart(
          PieChartData(
            sectionsSpace: 2,
            centerSpaceRadius: 34,
            pieTouchData: PieTouchData(touchCallback: (e, r) {
              if (e is FlTapUpEvent) {
                final i = r?.touchedSection?.touchedSectionIndex;
                setState(() => _focusSpace = (i == null || i < 0 || i == _focusSpace) ? null : i);
              }
            }),
            sections: [
              for (var i = 0; i < spaces.length; i++)
                PieChartSectionData(
                  value: spaces[i].value.toDouble(),
                  color: _spaceColors[i % _spaceColors.length]
                      .withValues(alpha: _focusSpace == null || _focusSpace == i ? 1 : 0.3),
                  radius: _focusSpace == i ? 22 : 18,
                  showTitle: false,
                ),
            ],
          ),
        ),
      ),
      const SizedBox(width: 16),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < math.min(spaces.length, 7); i++)
            InkWell(
              onTap: () => setState(() => _focusSpace = _focusSpace == i ? null : i),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(color: _spaceColors[i % _spaceColors.length], borderRadius: BorderRadius.circular(3)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(spaces[i].key,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: T.small.copyWith(color: _focusSpace == null || _focusSpace == i ? C.text : C.text3)),
                  ),
                  Text(
                    _focusSpace == i
                        ? '${_compact(s.wordsBySpace[spaces[i].key] ?? 0)} words'
                        : '${spaces[i].value} · ${(spaces[i].value * 100 / total).round()}%',
                    style: T.tiny.copyWith(color: C.text2, fontWeight: FontWeight.w600),
                  ),
                ]),
              ),
            ),
        ]),
      ),
    ]);
  }

  Widget _heat(NotesStats s) {
    const days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    var maxV = 0;
    for (final r in s.hourByWeekday) {
      for (final v in r) {
        maxV = math.max(maxV, v);
      }
    }
    return Column(children: [
      for (var d = 0; d < 7; d++)
        Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Row(children: [
            SizedBox(width: 14, child: Text(days[d], style: T.tiny.copyWith(color: C.text3, fontSize: 9))),
            for (var h = 0; h < 24; h++)
              Expanded(
                child: Tooltip(
                  message: '${s.hourByWeekday[d][h]} at $h:00',
                  child: Container(
                    height: 13,
                    margin: const EdgeInsets.symmetric(horizontal: 0.8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(2.5),
                      color: s.hourByWeekday[d][h] == 0
                          ? C.surface.withValues(alpha: 0.6)
                          : Color.lerp(const Color(0xFF5C4813), const Color(0xFFF2CC60), maxV == 0 ? 0 : s.hourByWeekday[d][h] / maxV),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      const SizedBox(height: 4),
      Row(children: [
        const SizedBox(width: 14),
        for (final h in const [0, 6, 12, 18, 23])
          Expanded(
            flex: h == 23 ? 1 : 6,
            child: Text(h == 23 ? '' : '$h:00', style: T.tiny.copyWith(color: C.text3, fontSize: 9)),
          ),
      ]),
    ]);
  }

  Widget _courses(NotesStats s) {
    final list = s.notesByCourse.values.toList()..sort((a, b) => b.$2.compareTo(a.$2));
    final top = list.take(6).toList();
    final maxV = top.isEmpty ? 1 : top.first.$2;
    return Column(children: [
      for (final (title, n) in top)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text))),
              Text('$n', style: T.tiny.copyWith(color: C.text2, fontWeight: FontWeight.w600)),
            ]),
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: n / maxV,
                minHeight: 6,
                backgroundColor: C.surface,
                valueColor: const AlwaysStoppedAnimation(Color(0xFFF778BA)),
              ),
            ),
          ]),
        ),
    ]);
  }

  Widget _distilled(NotesStats s) {
    final parts = <(String, int, Color)>[
      ('Acted', s.distilled['acted'] ?? 0, C.greenBright),
      ('Filed', s.distilled['filed'] ?? 0, const Color(0xFF58A6FF)),
      ('Read', s.distilled['read'] ?? 0, const Color(0xFFBC8CFF)),
      ('Dropped', s.distilled['dropped'] ?? 0, C.text3),
      ('Waiting', s.pending, C.amber),
    ].where((p) => p.$2 > 0).toList();
    final total = parts.fold<int>(0, (a, p) => a + p.$2);
    if (total == 0) return Text('No notes in this period', style: T.small.copyWith(color: C.text3));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          height: 12,
          child: Row(children: [
            for (final p in parts) Expanded(flex: p.$2, child: Container(color: p.$3)),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      Wrap(spacing: 14, runSpacing: 8, children: [
        for (final p in parts)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 8, height: 8, decoration: BoxDecoration(color: p.$3, shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Text('${p.$1} ${p.$2}', style: T.tiny.copyWith(color: C.text2)),
          ]),
      ]),
    ]);
  }

  Widget _writeBars(NotesStats s) {
    final mins = [for (final ms in s.writeMsByDay) (ms / 60000).round()];
    final (vals, per) = NotesStats.bucket(mins);
    final maxV = vals.fold<int>(0, math.max);
    if (maxV == 0) return Text('Start a note and the time you spend writing shows here.', style: T.small.copyWith(color: C.text3));
    final top = (maxV * 1.25).ceilToDouble();
    return SizedBox(
      height: 120,
      child: BarChart(BarChartData(
        maxY: top,
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: const AxisTitles(),
          bottomTitles: AxisTitles(sideTitles: _bottom(s, vals.length, per)),
        ),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => C.surface,
            getTooltipItem: (g, _, r, _) =>
                BarTooltipItem('${_dm(s.dayAt(g.x * per))}\n${_mins(r.toY)}', T.tiny.copyWith(color: C.text)),
          ),
        ),
        barGroups: [
          for (var i = 0; i < vals.length; i++)
            BarChartGroupData(x: i, barRods: [
              BarChartRodData(
                toY: vals[i].toDouble(),
                width: math.max(3.0, math.min(12.0, 220 / math.max(1, vals.length))),
                color: const Color(0xFF39C5CF),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
              ),
            ]),
        ],
      )),
    );
  }

  /// A day's notes as a pop-up card (Sconl prefers pop-up cards to bottom drawers).
  void _openDay(NotesStats s, int i) {
    final pages = s.pagesOn(widget.points, i);
    final d = s.dayAt(i);
    HapticFeedback.selectionClick();
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: C.panel,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 60),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: C.border)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520, maxHeight: 560),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Text(noteLongDate(d), style: T.title.copyWith(color: C.text)),
              const SizedBox(height: 4),
              Text(
                '${pages.length} notes · ${pages.fold<int>(0, (a, p) => a + p.words)} words',
                style: T.tiny.copyWith(color: C.text3),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: pages.isEmpty
                    ? Text('No notes this day.', style: T.small.copyWith(color: C.text3))
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: pages.length,
                        separatorBuilder: (_, _) => const Divider(color: C.border, height: 16),
                        itemBuilder: (_, k) {
                          final p = pages[k];
                          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Text(noteTime(p.at), style: T.tiny.copyWith(color: C.greenBright, fontWeight: FontWeight.w600)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(p.course.isEmpty ? p.space : p.courseTitle,
                                    maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text2)),
                              ),
                              Text('${p.words} w', style: T.tiny.copyWith(color: C.text3)),
                            ]),
                            const SizedBox(height: 4),
                            Text(p.preview, style: T.small.copyWith(color: C.text)),
                          ]);
                        },
                      ),
              ),
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
                const SizedBox(width: 4),
                FilledButton.tonal(
                  onPressed: () {
                    Navigator.pop(ctx);
                    openStudyNotes(context);
                  },
                  child: const Text('All notes'),
                ),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

class _NCard extends StatelessWidget {
  const _NCard({required this.title, this.caption, required this.child, required this.accent});
  final String title;
  final String? caption;
  final Widget child;
  final Color accent;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        decoration: BoxDecoration(
          color: C.panel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: C.border),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [accent.withValues(alpha: 0.06), C.panel],
          ),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(width: 3, height: 14, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 8),
            Expanded(child: Text(title.toUpperCase(), style: T.label.copyWith(letterSpacing: 0.9, color: C.text2))),
          ]),
          if (caption != null) ...[
            const SizedBox(height: 6),
            Text(caption!, style: T.tiny.copyWith(color: C.text3)),
          ],
          const SizedBox(height: 14),
          child,
        ]),
      );
}

class _NKpi extends StatelessWidget {
  const _NKpi(this.label, this.value, this.sub, this.color, this.icon, this.delta);
  final String label, value, sub;
  final Color color;
  final IconData icon;
  final double? delta;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 5),
            Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text2))),
            if (delta != null)
              Text('${delta! >= 0 ? '▲' : '▼'} ${(delta!.abs() * 100).round()}%',
                  style: T.tiny.copyWith(color: delta! >= 0 ? C.green : C.red, fontWeight: FontWeight.w600, fontSize: 10)),
          ]),
          const SizedBox(height: 6),
          Text(value, style: T.headline.copyWith(fontSize: 21, fontWeight: FontWeight.w700, color: C.text)),
          const SizedBox(height: 2),
          Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text3)),
        ]),
      );
}

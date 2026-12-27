/// BI26112914: the iSpark dashboard (Study > Overview) and the Activity destination.
///
/// Sconl, 29 Nov 2026: "the dashboard view for the ispark is to be redesigned well to show all these analytics, in a
/// well thought out layout, different chart types, subtle animation and use of color, i want this data as granular as
/// possible."
///
/// Layout, top to bottom, most glanceable first:
///  1. Now: the session running this minute, live.
///  2. Six figures that count up: today, this week (against last week), streak, modules done, sessions, words read.
///  3. Last 30 days: bars of active minutes, today highlighted.
///  4. When you learn: weekday by hour grid over 90 days, with the peak hour.
///  5. Where the time goes: a donut by track in each track's own colour, then the top courses as bars.
///  6. Track progress: a ring per track, done of total.
///  7. Finishing pace: modules finished per week, 12 weeks, as a filled line.
///  8. How deep: depth reached per session, and reading against listening.
///  9. The year: a 365-day map, minutes from this phone, events from the server for the days before it recorded.
/// Activity has the year map and every session, newest first, with module, time, length and depth.
///
/// Everything recomputes when a session is written (every 30 seconds while reading) and every 30 seconds while open.
library;

import 'package:kit_ui/kit_ui.dart' show KitTile;

import '../../../ui/widgets/app_tiles.dart';
import '../../../ui/widgets/come_back_card.dart';
import '../../../ui/widgets/dashboard/space_dashboard.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../../app_scope.dart';
import '../data/study_extras.dart';
import '../data/learning_activity.dart';
import '../../../theme.dart';
import '../../../util/fmt.dart' as fmt;
import '../../../ui/widgets/common.dart' show MiniSpinner;
import 'learning.dart' show LearningGroup;
import '../../../ui/widgets/activity_timeline.dart';
import '../../../ui/widgets/notes_analytics.dart' show NotesAnalyticsPanel;

/// Builds [LearningStats] for the library snapshot [data], live.
class LearningStatsBuilder extends StatefulWidget {
  const LearningStatsBuilder({super.key, required this.data, required this.builder, this.showSources = false});
  final dynamic data;

  /// BI26121104: a line under the charts naming where the numbers came from (this phone, the server), with a retry
  /// when the server could not be read, so empty charts are never a mystery.
  final bool showSources;
  final Widget Function(BuildContext context, LearningStats stats, Map<String, TrackInfo> tracks, LearningActivity a) builder;

  @override
  State<LearningStatsBuilder> createState() => _LearningStatsBuilderState();
}

class _LearningStatsBuilderState extends State<LearningStatsBuilder> {
  LearningActivity? _a;
  LearningStats? _stats;
  Map<String, TrackInfo> _tracks = const {};
  Map<String, int> _server = const {};
  bool _serverLoaded = false;
  String? _serverError;
  int _serverTries = 0;
  Timer? _timer;
  Timer? _retry;
  int _seen = -1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_a != null) return;
    final services = AppScope.of(context);
    _a = LearningActivity.of(services)..addListener(_maybe);
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _compute());
    _loadServer(services);
    _compute();
  }

  @override
  void didUpdateWidget(covariant LearningStatsBuilder old) {
    super.didUpdateWidget(old);
    if (!identical(old.data, widget.data)) _compute();
  }

  @override
  void dispose() {
    _a?.removeListener(_maybe);
    _timer?.cancel();
    _retry?.cancel();
    super.dispose();
  }

  void _maybe() {
    if (_a!.version != _seen) _compute();
  }

  // BI26121104 (Sconl, 11 Dec 2026: "the data and analytics here need to work"): the server's activity days used to
  // be read once, and a failure was swallowed, so a bad network at open left the year and the totals short with no
  // sign why. Now a failure is kept, shown on the sources line, and retried three times (15 s, 45 s, 2 min 15 s).
  Future<void> _loadServer(AppServices services) async {
    _serverTries++;
    try {
      final c = await HubStudyExtrasApi(services.api).studyContributions();
      _server = {for (final d in c.days) d.date: d.count};
      _serverError = null;
    } catch (e) {
      _serverError = _plainError(e);
      if (_serverTries < 4 && mounted) {
        _retry?.cancel();
        _retry = Timer(Duration(seconds: 15 * math.pow(3, _serverTries - 1).toInt()), () {
          if (mounted) _loadServer(services);
        });
      }
    }
    _serverLoaded = true;
    if (mounted) _compute();
  }

  void _retryNow() {
    _retry?.cancel();
    _serverTries = 0;
    setState(() => _serverError = null);
    _loadServer(AppScope.of(context));
  }

  Future<void> _compute() async {
    final a = _a;
    if (a == null) return;
    _seen = a.version;
    final now = DateTime.now();
    // A database without the sessions table yet (a first launch mid-migration, a test) shows an empty year, not an error.
    List<ActivitySession> sessions;
    try {
      sessions = await a.sessionsSince(now.subtract(const Duration(days: 366)));
    } catch (_) {
      sessions = const [];
    }
    final data = fmt.m(widget.data);
    final groups = fmt.lm(data['groups']).map(LearningGroup.fromApi).toList();
    final tracks = {for (final g in groups) g.id: TrackInfo(g.id, g.label, g.color.toARGB32())};
    final courseTrack = <String, String>{};
    final modules = <ModuleFact>[];
    for (final c in fmt.lm(data['courses'])) {
      final id = fmt.s(c['ID']).isEmpty ? fmt.s(c['id']) : fmt.s(c['ID']);
      final track = fmt.s(c['GROUP_ID']);
      courseTrack[id] = track;
      for (final l in fmt.lm(c['lessons'])) {
        final upd = fmt.s(l['updated'] ?? l['UPDATED_AT'] ?? l['updatedAt']);
        modules.add(ModuleFact(
          course: id,
          file: fmt.s(l['file']),
          track: track,
          status: fmt.s(l['status']).toLowerCase().isEmpty ? 'new' : fmt.s(l['status']).toLowerCase(),
          updated: upd.isEmpty ? null : DateTime.tryParse(upd),
          touched: DateTime.tryParse(fmt.s(l['touchedAt'])),
        ));
      }
    }
    final stats = LearningStats.compute(
      sessions: sessions,
      now: now,
      serverDays: _server,
      modules: modules,
      courseTrack: courseTrack,
    );
    for (final c in fmt.lm(data['courses'])) {
      final id = fmt.s(c['ID']).isEmpty ? fmt.s(c['id']) : fmt.s(c['ID']);
      stats.courseTitles[id] = fmt.s(c['TITLE'] ?? c['title'] ?? id);
    }
    if (mounted) {
      setState(() {
        _stats = stats;
        _tracks = tracks;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _stats;
    if (s == null || !_serverLoaded && s.sessionsCount == 0) {
      return const Padding(padding: EdgeInsets.all(40), child: Center(child: MiniSpinner(size: 20)));
    }
    final body = widget.builder(context, s, _tracks, _a!);
    if (!widget.showSources) return body;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      body,
      LearningSourcesLine(
        sessions: s.sessionsCount,
        serverDays: _server.values.where((v) => v > 0).length,
        serverError: _serverError,
        onRetry: _retryNow,
      ),
    ]);
  }
}

String _plainError(Object e) {
  final t = e.toString();
  if (RegExp(r'SocketException|Failed host lookup|Connection (refused|reset)|Network', caseSensitive: false).hasMatch(t)) {
    return 'no connection to the server';
  }
  if (RegExp(r'\b401\b|\b403\b|unauthori|sign in', caseSensitive: false).hasMatch(t)) return 'signed out of the server';
  if (RegExp(r'\b404\b').hasMatch(t)) return 'the server does not serve study activity yet';
  if (RegExp(r'Timeout', caseSensitive: false).hasMatch(t)) return 'the server took too long';
  return 'the server could not be read';
}

/// BI26121104: where the dashboard's numbers come from, in one quiet line, and a retry when the server failed.
class LearningSourcesLine extends StatelessWidget {
  const LearningSourcesLine({super.key, required this.sessions, required this.serverDays, this.serverError, this.onRetry});
  final int sessions;
  final int serverDays;
  final String? serverError;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final bad = serverError != null;
    return Padding(
      key: const Key('ispark-sources'),
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 24),
      child: Row(children: [
        Icon(bad ? Icons.cloud_off_rounded : Icons.cloud_done_rounded, size: 14, color: bad ? C.amber : C.text3),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '$sessions ${sessions == 1 ? 'session' : 'sessions'} from your phones · '
            '${bad ? 'server: $serverError' : '$serverDays active ${serverDays == 1 ? 'day' : 'days'} from the server'}',
            style: T.tiny.copyWith(color: bad ? C.amber : C.text3),
          ),
        ),
        if (bad && onRetry != null)
          TextButton(key: const Key('ispark-sources-retry'), onPressed: onRetry, child: const Text('Retry')),
      ]),
    );
  }
}

// ── shared pieces ──────────────────────────────────────────────────────────

String _mins(double m) {
  if (m < 1) return m <= 0 ? '0 min' : '<1 min';
  if (m < 60) return '${m.round()} min';
  final h = m ~/ 60, r = (m % 60).round();
  return r == 0 ? '$h h' : '$h h $r m';
}

String _compact(int n) => n >= 1000000
    ? '${(n / 1000000).toStringAsFixed(1)}M'
    : n >= 10000
        ? '${(n / 1000).round()}k'
        : n >= 1000
            ? '${(n / 1000).toStringAsFixed(1)}k'
            : '$n';

const _palette = [
  Color(0xFF3FB950), Color(0xFF58A6FF), Color(0xFFD29922), Color(0xFFBC8CFF), Color(0xFFF778BA), Color(0xFF39C5CF),
  Color(0xFFFF7B72), Color(0xFFA8C95A),
];

/// BI26121323: the [n] courses with time on them, most recently read first.
List<MapEntry<String, double>> recentCourses(LearningStats s, int n) {
  final all = s.minutesByCourse.entries.where((e) => e.value > 0).toList()
    ..sort((a, b) {
      final la = s.lastByCourse[a.key], lb = s.lastByCourse[b.key];
      if (la != null && lb != null && la != lb) return lb.compareTo(la);
      return b.value.compareTo(a.value);
    });
  return all.take(n).toList();
}

/// BI26121323: how many course bars "Where the time goes" draws.
const kCourseBarsShown = 5;

/// BI26121323: a course bar's colour is its track's, matching that track's slice (its place in [trackOrder]).
Color courseBarColor(Map<String, TrackInfo> tracks, List<String> trackOrder, String track) {
  final i = trackOrder.indexOf(track);
  return _trackColor(tracks, track, i < 0 ? 0 : i);
}

Color _trackColor(Map<String, TrackInfo> tracks, String id, int i) {
  final t = tracks[id];
  if (t != null && t.colorValue != 0 && (t.colorValue & 0xFFFFFF) != 0) return Color(t.colorValue);
  return _palette[i % _palette.length];
}

class _Card extends StatelessWidget {
  const _Card({required this.title, this.caption, required this.child, this.accent = C.greenBright});
  final String title;
  final String? caption;
  final Widget child;
  final Color accent;

  @override
  Widget build(BuildContext context) => Container(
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

/// A number that counts up when it first shows and when it changes.
class _CountUp extends StatelessWidget {
  const _CountUp(this.value, {required this.format, this.style});
  final double value;
  final String Function(double) format;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (_, v, _) => Text(format(v), style: style),
      );
}

class _Kpi extends StatelessWidget {
  const _Kpi({required this.label, required this.value, required this.format, required this.color, this.sub, this.delta, this.icon});
  final String label;
  final double value;
  final String Function(double) format;
  final Color color;
  final String? sub;
  final double? delta;
  final IconData? icon;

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
            if (icon != null) ...[Icon(icon, size: 13, color: color), const SizedBox(width: 5)],
            Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text2))),
          ]),
          const SizedBox(height: 6),
          _CountUp(value, format: format, style: T.headline.copyWith(fontSize: 21, fontWeight: FontWeight.w700, color: C.text)),
          const SizedBox(height: 2),
          Row(children: [
            if (delta != null) ...[
              Icon(delta! >= 0 ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                  size: 11, color: delta! >= 0 ? C.green : C.red),
              Text('${(delta!.abs() * 100).round()}%',
                  style: T.tiny.copyWith(color: delta! >= 0 ? C.green : C.red, fontWeight: FontWeight.w600)),
              const SizedBox(width: 4),
            ],
            if (sub != null) Expanded(child: Text(sub!, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text3))),
          ]),
        ]),
      );
}

/// The two small cards after each large iSpark card.
class _DashPairs {
  static List<DashStat> after30(LearningStats s) => [
        DashStat(label: 'Last 30 days', value: s.month, format: _mins, icon: Icons.calendar_month_rounded,
            delta: LearningStats.change(s.month, s.prevMonth), sub: 'vs the 30 before'),
        DashStat(label: 'Reading and listening', value: s.listenMinutes, format: _mins, icon: Icons.headphones_rounded,
            color: C.cyan, sub: '${_mins(s.readMinutes)} reading'),
      ];

  static List<DashStat> afterWhen(LearningStats s) => [
        DashStat(label: 'Strongest hour', value: (s.peakHour ?? 0).toDouble(), format: (v) => s.peakHour == null ? '-' : '${v.round()}:00',
            icon: Icons.schedule_rounded, color: const Color(0xFF58A6FF)),
        DashStat(label: 'Average session', value: s.avgSessionMin, format: _mins, icon: Icons.timer_outlined, color: C.amber,
            sub: 'longest ${_mins(s.longestSessionMin)}'),
      ];
}

// ── the dashboard ──────────────────────────────────────────────────────────

/// BI26121104: a quiet section head between groups of cards.
class _Section extends StatelessWidget {
  const _Section(this.title, {this.first = false});
  final String title;
  final bool first;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(2, first ? 4 : 12, 2, 10),
        child: Text(title, style: T.title.copyWith(fontSize: 15, color: C.text2)),
      );
}

class IsparkDashboard extends StatelessWidget {
  const IsparkDashboard({super.key, required this.data});
  final dynamic data;

  @override
  Widget build(BuildContext context) => LearningStatsBuilder(
        data: data,
        showSources: true,
        builder: (context, s, tracks, a) => IsparkCharts(stats: s, tracks: tracks, activity: a, notes: const NotesAnalyticsPanel()),
      );
}

/// The dashboard's charts for given numbers (no loading), so it can be drawn from a test.
class IsparkCharts extends StatelessWidget {
  const IsparkCharts({super.key, required this.stats, required this.tracks, required this.activity, this.notes});
  final LearningStats stats;

  /// BI26121520: the notes analytics, drawn under their own section head after At a glance.
  final Widget? notes;
  final Map<String, TrackInfo> tracks;
  final LearningActivity activity;

  @override
  Widget build(BuildContext context) {
    final s = stats, a = activity;
    return Column(
          key: const Key('ispark-dashboard'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // BI26112930: the shared layout on top (square hero, two rows, the three-stat strip), then iSpark's own
            // large cards, each followed by two small ones. BI26121104: grouped under three quiet section heads
            // (At a glance, Rhythm, Progress) so the long page reads in parts.
            const _Section('At a glance', first: true),
            // BI26122662: each optional card brings its own gap, so none is missing or doubled when one is away.
            _NowCard(activity: a),
            SpaceDashboard(page: 'ispark-figures', glance: null, hero: _hero(s), side: _side(s), tri: _tri(s)),
            const ComeBackCard(always: true, margin: EdgeInsets.only(top: Sz.cardGap)),
            const SizedBox(height: Sz.cardGap),
            AppTiles(page: 'ispark', tiles: [
              if (notes != null) KitTile(id: 'notes', name: 'Notes', sizes: const [], heading: const _Section('Notes'), child: notes!),
              _tile('last-30', 'Last 30 days', _last30(s), heading: 'Rhythm'),
              _tile('last-30-pair', 'Last 30 days, in two figures', _pair(_DashPairs.after30(s)), own: true),
              _tile('when', 'When you learn', _whenYouLearn(s)),
              _tile('when-pair', 'When you learn, in two figures', _pair(_DashPairs.afterWhen(s)), own: true),
              _tile('where', 'Where the time goes', _whereTimeGoes(s, tracks), heading: 'Progress'),
              _tile('tracks', 'Tracks', _trackRings(s, tracks)),
              _tile('pace', 'Finishing pace', _finishingPace(s)),
              _tile('depth', 'Depth', _depth(s)),
              _tile(
                'year',
                'The year',
                _Card(
                  title: 'The year',
                  caption: 'Minutes read on this phone; lighter days are server events from before the phone kept time.',
                  accent: C.green,
                  child: YearMap(stats: s),
                ),
              ),
            ]),
          ],
        );
  }

  /// BI26122411: each card is a tile he can move, size, hide and save as a picture.
  KitTile _tile(String id, String name, Widget child, {String? heading, bool own = false}) =>
      own ? KitTile(id: id, name: name, sizes: const [], child: child) : KitTile(id: id, name: name, heading: heading == null ? null : _Section(heading), child: child);

  DashHero _hero(LearningStats s) => DashHero(
        main: DashStat(
          label: 'Today',
          value: s.today,
          format: _mins,
          icon: Icons.today_rounded,
          color: C.greenBright,
          sub: s.peakHour == null ? 'read or listened' : 'best at ${s.peakHour}:00',
          detail: (_) => DashBars(values: s.minutesByDay.sublist(s.minutesByDay.length - 14), format: _mins),
        ),
        second: DashStat(
          label: 'day streak',
          value: s.currentStreak.toDouble(),
          format: (v) => '${v.round()} d',
          icon: Icons.local_fire_department_rounded,
          color: C.amber,
          sub: 'best ${s.longestStreak} d',
        ),
      );

  List<DashStat> _side(LearningStats s) {
    final done = s.statusCounts['done'] ?? 0;
    final total = s.statusCounts.values.fold<int>(0, (a, b) => a + b);
    return [
      DashStat(label: 'This week', value: s.week, format: _mins, icon: Icons.date_range_rounded, color: const Color(0xFF58A6FF),
          delta: LearningStats.change(s.week, s.prevWeek), sub: 'vs last week'),
      DashStat(label: 'Modules done', value: done.toDouble(), icon: Icons.task_alt_rounded, color: const Color(0xFFBC8CFF),
          sub: total == 0 ? null : 'of $total · ${(done * 100 / total).round()}%',
          detail: (_) => DashBreakdown(items: {for (final e in s.statusCounts.entries) e.key: e.value})),
    ];
  }

  List<DashStat> _tri(LearningStats s) => [
        DashStat(label: 'sessions', value: s.sessionsCount.toDouble(), color: C.cyan,
            detail: (_) => Text('Average ${_mins(s.avgSessionMin)}, longest ${_mins(s.longestSessionMin)}, ${s.finishedSessions} read to the end.',
                style: T.body2.copyWith(color: C.text2))),
        DashStat(label: 'words read', value: s.wordsRead.toDouble(), format: (v) => _compact(v.round()), color: const Color(0xFFF778BA)),
        DashStat(label: 'active days this year', value: s.activeDays365.toDouble(), color: C.amber),
      ];

  Widget _pair(List<DashStat> two) => Row(children: [
        Expanded(child: SizedBox(height: 92, child: DashStatCard(stat: two[0]))),
        const SizedBox(width: Sz.cardGap),
        Expanded(child: SizedBox(height: 92, child: DashStatCard(stat: two[1]))),
      ]);

  // ignore: unused_element
  Widget _kpis(LearningStats s) {
    final done = s.statusCounts['done'] ?? 0;
    final total = s.statusCounts.values.fold<int>(0, (a, b) => a + b);
    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth > 560 ? 3 : 2;
      final w = (c.maxWidth - (cols - 1) * 10) / cols;
      final tiles = [
        _Kpi(label: 'Today', value: s.today, format: _mins, color: C.greenBright, icon: Icons.today_rounded,
            sub: s.peakHour == null ? null : 'best at ${s.peakHour}:00'),
        _Kpi(label: 'This week', value: s.week, format: _mins, color: const Color(0xFF58A6FF), icon: Icons.date_range_rounded,
            delta: LearningStats.change(s.week, s.prevWeek), sub: 'vs last week'),
        _Kpi(label: 'Streak', value: s.currentStreak.toDouble(), format: (v) => '${v.round()} d', color: C.amber,
            icon: Icons.local_fire_department_rounded, sub: 'best ${s.longestStreak} d · ${s.activeDays365} days this year'),
        _Kpi(label: 'Modules done', value: done.toDouble(), format: (v) => '${v.round()}', color: const Color(0xFFBC8CFF),
            icon: Icons.task_alt_rounded, sub: total == 0 ? null : 'of $total · ${(done * 100 / total).round()}%'),
        _Kpi(label: 'Sessions', value: s.sessionsCount.toDouble(), format: (v) => '${v.round()}', color: C.cyan,
            icon: Icons.timer_outlined, sub: 'avg ${_mins(s.avgSessionMin)} · longest ${_mins(s.longestSessionMin)}'),
        _Kpi(label: 'Words read', value: s.wordsRead.toDouble(), format: (v) => _compact(v.round()),
            color: const Color(0xFFF778BA), icon: Icons.menu_book_rounded,
            sub: '${s.modulesTouched} modules · ${_mins(s.total)} in all'),
      ];
      return Wrap(spacing: 10, runSpacing: 10, children: [for (final t in tiles) SizedBox(width: w, child: t)]);
    });
  }

  Widget _last30(LearningStats s) {
    final vals = s.minutesByDay.sublist(335);
    final maxV = vals.fold<double>(0, math.max);
    final top = maxV <= 0 ? 10.0 : (maxV * 1.2);
    return _Card(
      title: 'Last 30 days',
      caption: '${_mins(s.month)} active, ${LearningStats.change(s.month, s.prevMonth) == null ? 'nothing to compare yet' : '${(LearningStats.change(s.month, s.prevMonth)! * 100).round()}% against the 30 before'}',
      child: SizedBox(
        height: 150,
        child: BarChart(
          BarChartData(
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
                  reservedSize: 30,
                  interval: top / 3,
                  getTitlesWidget: (v, m) => Text('${v.round()}', style: T.tiny.copyWith(color: C.text3, fontSize: 9)),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  interval: 1,
                  getTitlesWidget: (v, m) {
                    final i = v.toInt();
                    if (i % 7 != 1 && i != 29) return const SizedBox.shrink();
                    final d = s.now.subtract(Duration(days: 29 - i));
                    return Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(i == 29 ? 'today' : '${d.day}/${d.month}', style: T.tiny.copyWith(color: C.text3, fontSize: 9)),
                    );
                  },
                ),
              ),
            ),
            barTouchData: BarTouchData(
              touchTooltipData: BarTouchTooltipData(
                getTooltipColor: (_) => C.surface,
                getTooltipItem: (g, _, r, _) {
                  final d = s.now.subtract(Duration(days: 29 - g.x));
                  return BarTooltipItem('${d.day}/${d.month}\n${_mins(r.toY)}', T.tiny.copyWith(color: C.text));
                },
              ),
            ),
            barGroups: [
              for (var i = 0; i < 30; i++)
                BarChartGroupData(x: i, barRods: [
                  BarChartRodData(
                    toY: vals[i],
                    width: 6,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: i == 29
                          ? const [Color(0xFFD29922), Color(0xFFF2CC60)]
                          : [C.green.withValues(alpha: 0.55), C.greenBright],
                    ),
                    backDrawRodData: BackgroundBarChartRodData(show: true, toY: top, color: C.surface.withValues(alpha: 0.35)),
                  ),
                ]),
            ],
          ),
          duration: const Duration(milliseconds: 600),
          curve: Curves.easeOutCubic,
        ),
      ),
    );
  }

  Widget _whenYouLearn(LearningStats s) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    var maxV = 0.0;
    for (final r in s.hourByWeekday) {
      for (final v in r) {
        maxV = math.max(maxV, v);
      }
    }
    return _Card(
      title: 'When you learn',
      caption: s.peakHour == null ? 'Last 90 days, by weekday and hour.' : 'Last 90 days. Your strongest hour is ${s.peakHour}:00.',
      accent: const Color(0xFF58A6FF),
      child: Column(children: [
        for (var d = 0; d < 7; d++)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(children: [
              SizedBox(width: 30, child: Text(days[d], style: T.tiny.copyWith(color: C.text3, fontSize: 9))),
              for (var h = 0; h < 24; h++)
                Expanded(
                  child: Tooltip(
                    message: '${days[d]} $h:00 · ${_mins(s.hourByWeekday[d][h])}',
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: maxV <= 0 ? 0 : s.hourByWeekday[d][h] / maxV),
                      duration: Duration(milliseconds: 400 + (d * 24 + h) * 3),
                      curve: Curves.easeOut,
                      builder: (_, t, _) => AspectRatio(
                        aspectRatio: 1,
                        child: Container(
                          margin: const EdgeInsets.all(1),
                          decoration: BoxDecoration(
                            color: t <= 0
                                ? C.surface.withValues(alpha: 0.6)
                                : Color.lerp(const Color(0xFF1F3A5F), const Color(0xFF79C0FF), t),
                            borderRadius: BorderRadius.circular(2.5),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        Row(children: [
          const SizedBox(width: 30),
          for (final h in const [0, 6, 12, 18, 23])
            Expanded(
              flex: h == 23 ? 1 : 6,
              child: Text('$h', maxLines: 1, softWrap: false, overflow: TextOverflow.visible, style: T.tiny.copyWith(color: C.text3, fontSize: 9)),
            ),
        ]),
      ]),
    );
  }

  Widget _whereTimeGoes(LearningStats s, Map<String, TrackInfo> tracks) {
    final entries = s.minutesByTrack.entries.where((e) => e.value > 0).toList()..sort((a, b) => b.value.compareTo(a.value));
    final total = entries.fold<double>(0, (a, e) => a + e.value);
    // BI26121323: the five courses read most recently, each bar sized against the largest of them.
    final courses = recentCourses(s, kCourseBarsShown);
    final topCourse = courses.isEmpty ? 1.0 : courses.map((e) => e.value).reduce(math.max);
    return _Card(
      title: 'Where the time goes',
      caption: total <= 0 ? 'Shows once a module has been read on this phone.' : 'By track, then the courses with the most time.',
      accent: const Color(0xFFBC8CFF),
      child: total <= 0
          ? const SizedBox(height: 8)
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                SizedBox(
                  width: 130,
                  height: 130,
                  child: Stack(alignment: Alignment.center, children: [
                    PieChart(
                      PieChartData(
                        sectionsSpace: 2,
                        centerSpaceRadius: 40,
                        startDegreeOffset: -90,
                        sections: [
                          for (var i = 0; i < entries.length; i++)
                            PieChartSectionData(
                              value: entries[i].value,
                              color: _trackColor(tracks, entries[i].key, i),
                              radius: 22,
                              showTitle: false,
                            ),
                        ],
                      ),
                      duration: const Duration(milliseconds: 700),
                      curve: Curves.easeOutCubic,
                    ),
                    Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_mins(total), style: T.body2.copyWith(fontWeight: FontWeight.w700, color: C.text)),
                      Text('in all', style: T.tiny.copyWith(color: C.text3)),
                    ]),
                  ]),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (var i = 0; i < math.min(entries.length, 6); i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(children: [
                          Container(width: 9, height: 9, decoration: BoxDecoration(color: _trackColor(tracks, entries[i].key, i), shape: BoxShape.circle)),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(tracks[entries[i].key]?.label ?? (entries[i].key.isEmpty ? 'No track' : entries[i].key),
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text2)),
                          ),
                          Text('${(entries[i].value * 100 / total).round()}%', style: T.tiny.copyWith(color: C.text3)),
                        ]),
                      ),
                  ]),
                ),
              ]),
              const SizedBox(height: 14),
              // BI26121323 (Sconl, 13 Dec 2026): the top five courses, each bar in its track's colour (the same
              // colour as the track's slice above), not one colour for all.
              for (final e in courses.take(kCourseBarsShown))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(
                        child: Text(s.courseTitles[e.key] ?? e.key,
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text2)),
                      ),
                      Text(_mins(e.value), style: T.tiny.copyWith(color: C.text3)),
                    ]),
                    const SizedBox(height: 4),
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: e.value / topCourse),
                      duration: const Duration(milliseconds: 800),
                      curve: Curves.easeOutCubic,
                      builder: (_, t, _) => ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: t,
                          minHeight: 6,
                          backgroundColor: C.surface,
                          color: courseBarColor(tracks, entries.map((x) => x.key).toList(), s.courseTrack[e.key] ?? ''),
                        ),
                      ),
                    ),
                  ]),
                ),
            ]),
    );
  }

  Widget _trackRings(LearningStats s, Map<String, TrackInfo> tracks) {
    final ids = s.trackProgress.keys.where((k) => (s.trackProgress[k]!.$2) > 0).toList()
      ..sort((a, b) {
        final pa = s.trackProgress[a]!, pb = s.trackProgress[b]!;
        return (pb.$1 / pb.$2).compareTo(pa.$1 / pa.$2);
      });
    if (ids.isEmpty) return const SizedBox.shrink();
    // BI26120611 (Sconl, 6 Dec): only the top six tracks get a ring.
    final shown = ids.length > kTrackRingsShown ? ids.sublist(0, kTrackRingsShown) : ids;
    ids
      ..clear()
      ..addAll(shown);
    return _Card(
      title: 'Track progress',
      caption: 'Modules done of all modules, your top $kTrackRingsShown tracks.',
      accent: C.amber,
      child: Wrap(spacing: 14, runSpacing: 14, children: [
        for (var i = 0; i < ids.length; i++)
          SizedBox(
            width: 84,
            child: Column(children: [
              SizedBox(
                width: 64,
                height: 64,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: s.trackProgress[ids[i]]!.$1 / s.trackProgress[ids[i]]!.$2),
                  duration: Duration(milliseconds: 900 + i * 80),
                  curve: Curves.easeOutCubic,
                  builder: (_, t, _) => Stack(alignment: Alignment.center, children: [
                    SizedBox.expand(
                      child: CircularProgressIndicator(
                        value: t,
                        strokeWidth: 6,
                        strokeCap: StrokeCap.round,
                        backgroundColor: C.surface,
                        color: _trackColor(tracks, ids[i], i),
                      ),
                    ),
                    Text('${(t * 100).round()}%', style: T.tiny.copyWith(color: C.text, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
              const SizedBox(height: 6),
              Text(tracks[ids[i]]?.label ?? (ids[i].isEmpty ? 'No track' : ids[i]),
                  maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text2)),
              Text('${s.trackProgress[ids[i]]!.$1}/${s.trackProgress[ids[i]]!.$2}', style: T.tiny.copyWith(color: C.text3, fontSize: 9)),
            ]),
          ),
      ]),
    );
  }

  Widget _finishingPace(LearningStats s) {
    final maxV = s.finishedByWeek.fold<int>(0, math.max);
    return _Card(
      title: 'Finishing pace',
      caption: 'Modules finished each week, last 12 weeks.',
      accent: C.cyan,
      child: SizedBox(
        height: 120,
        child: LineChart(
          LineChartData(
            minY: 0,
            maxY: (maxV + 1).toDouble(),
            gridData: const FlGridData(show: false),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              leftTitles: const AxisTitles(),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  interval: 1,
                  getTitlesWidget: (v, m) => v.toInt() % 3 == 2 || v.toInt() == 11
                      ? Text(v.toInt() == 11 ? 'this wk' : '${11 - v.toInt()} wk', style: T.tiny.copyWith(color: C.text3, fontSize: 9))
                      : const SizedBox.shrink(),
                ),
              ),
            ),
            lineTouchData: LineTouchData(
              touchTooltipData: LineTouchTooltipData(
                getTooltipColor: (_) => C.surface,
                getTooltipItems: (spots) => [
                  for (final p in spots) LineTooltipItem('${p.y.toInt()} done', T.tiny.copyWith(color: C.text)),
                ],
              ),
            ),
            lineBarsData: [
              LineChartBarData(
                spots: [for (var i = 0; i < 12; i++) FlSpot(i.toDouble(), s.finishedByWeek[i].toDouble())],
                isCurved: true,
                preventCurveOverShooting: true,
                color: C.cyan,
                barWidth: 2.5,
                dotData: FlDotData(
                  getDotPainter: (spot, _, _, _) => FlDotCirclePainter(radius: 2.5, color: C.cyan, strokeWidth: 0),
                ),
                belowBarData: BarAreaData(
                  show: true,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [C.cyan.withValues(alpha: 0.35), C.cyan.withValues(alpha: 0)],
                  ),
                ),
              ),
            ],
          ),
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeOutCubic,
        ),
      ),
    );
  }

  Widget _depth(LearningStats s) {
    const labels = ['<25%', '25-50%', '50-75%', '75%+'];
    const colors = [Color(0xFFFF7B72), Color(0xFFD29922), Color(0xFF58A6FF), Color(0xFF3FB950)];
    final maxV = s.depthBuckets.fold<int>(0, math.max);
    final both = s.readMinutes + s.listenMinutes;
    return _Card(
      title: 'How deep',
      caption: 'How far down each session got (average ${(s.avgDepth * 100).round()}%), and reading against listening.',
      accent: const Color(0xFFF778BA),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 3; i >= 0; i--)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              SizedBox(width: 52, child: Text(labels[i], style: T.tiny.copyWith(color: C.text3))),
              Expanded(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: maxV == 0 ? 0 : s.depthBuckets[i] / maxV),
                  duration: const Duration(milliseconds: 800),
                  curve: Curves.easeOutCubic,
                  builder: (_, t, _) => Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: math.max(t, 0.01),
                      child: Container(
                        height: 12,
                        decoration: BoxDecoration(color: colors[i].withValues(alpha: 0.8), borderRadius: BorderRadius.circular(4)),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(width: 28, child: Text('${s.depthBuckets[i]}', textAlign: TextAlign.right, style: T.tiny.copyWith(color: C.text2))),
            ]),
          ),
        const SizedBox(height: 8),
        if (both > 0) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Row(children: [
              Expanded(flex: math.max(1, (s.readMinutes * 100 / both).round()), child: Container(height: 10, color: C.greenBright)),
              if (s.listenMinutes > 0)
                Expanded(flex: math.max(1, (s.listenMinutes * 100 / both).round()), child: Container(height: 10, color: C.cyan)),
            ]),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 16, runSpacing: 4, alignment: WrapAlignment.spaceBetween, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.chrome_reader_mode_rounded, size: 12, color: C.greenBright),
              const SizedBox(width: 4),
              Text('Reading ${_mins(s.readMinutes)}', style: T.tiny.copyWith(color: C.text2)),
            ]),
            Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.headphones_rounded, size: 12, color: C.cyan),
              const SizedBox(width: 4),
              Text('Listening ${_mins(s.listenMinutes)}', style: T.tiny.copyWith(color: C.text2)),
            ]),
          ]),
        ],
      ]),
    );
  }
}

/// The session running right now, ticking.
class _NowCard extends StatefulWidget {
  const _NowCard({required this.activity});
  final LearningActivity activity;
  @override
  State<_NowCard> createState() => _NowCardState();
}

class _NowCardState extends State<_NowCard> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat(reverse: true);
    _t = Timer.periodic(const Duration(seconds: 5), (_) {
      widget.activity.tick();
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.activity.current;
    if (s == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: Sz.cardGap),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: C.greenBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: C.green.withValues(alpha: 0.4)),
      ),
      child: Row(children: [
        FadeTransition(
          opacity: Tween<double>(begin: 0.35, end: 1).animate(_pulse),
          child: Container(width: 9, height: 9, decoration: const BoxDecoration(color: C.greenBright, shape: BoxShape.circle)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text('Reading now: ${s.title}', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text)),
        ),
        Text('${_mins(s.minutes)} · ${(s.maxFraction * 100).round()}%', style: T.tiny.copyWith(color: C.greenBright)),
      ]),
    );
  }
}

/// The 365-day map: minutes from this phone, server events where the phone has nothing.
class YearMap extends StatelessWidget {
  const YearMap({super.key, required this.stats});
  final LearningStats stats;

  @override
  Widget build(BuildContext context) {
    final s = stats;
    final maxMin = s.minutesByDay.fold<double>(0, math.max);
    final maxEv = s.serverByDay.fold<int>(0, math.max);
    final today = DateTime(s.now.year, s.now.month, s.now.day);
    final first = today.subtract(const Duration(days: 364));
    final lead = first.weekday - 1;
    final cols = ((365 + lead) / 7).ceil();
    return LayoutBuilder(builder: (context, c) {
      final cell = math.max(9.0, (c.maxWidth - 2) / cols);
      final grid = SizedBox(
        width: cell * cols,
        height: cell * 7,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOut,
          builder: (_, t, _) => CustomPaint(
            painter: _YearPainter(s, lead, cell, maxMin, maxEv, t),
          ),
        ),
      );
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SingleChildScrollView(scrollDirection: Axis.horizontal, reverse: true, child: grid),
        const SizedBox(height: 8),
        Row(children: [
          Text('Less', style: T.tiny.copyWith(color: C.text3, fontSize: 9)),
          const SizedBox(width: 4),
          for (final v in const [0.0, 0.25, 0.5, 0.75, 1.0])
            Container(
              width: 9,
              height: 9,
              margin: const EdgeInsets.symmetric(horizontal: 1.5),
              decoration: BoxDecoration(color: _YearPainter.shade(v), borderRadius: BorderRadius.circular(2)),
            ),
          const SizedBox(width: 4),
          Text('More', style: T.tiny.copyWith(color: C.text3, fontSize: 9)),
          const Spacer(),
          Text('${s.activeDays365} active days', style: T.tiny.copyWith(color: C.text3)),
        ]),
      ]);
    });
  }
}

class _YearPainter extends CustomPainter {
  _YearPainter(this.s, this.lead, this.cell, this.maxMin, this.maxEv, this.t);
  final LearningStats s;
  final int lead;
  final double cell, maxMin, t;
  final int maxEv;

  static Color shade(double v) => v <= 0 ? C.surface : Color.lerp(const Color(0xFF0E4429), const Color(0xFF39D353), v)!;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint();
    final shown = (365 * t).round();
    for (var i = 0; i < 365; i++) {
      final pos = i + lead;
      final x = (pos ~/ 7) * cell, y = (pos % 7) * cell;
      double v = 0;
      if (s.minutesByDay[i] > 0 && maxMin > 0) {
        v = 0.25 + 0.75 * math.sqrt(s.minutesByDay[i] / maxMin);
      } else if (s.serverByDay[i] > 0 && maxEv > 0) {
        v = 0.15 + 0.35 * (s.serverByDay[i] / maxEv);
      }
      p.color = i < shown ? shade(v) : C.surface;
      final r = RRect.fromRectAndRadius(Rect.fromLTWH(x + 1, y + 1, cell - 2, cell - 2), const Radius.circular(2));
      canvas.drawRRect(r, p);
      if (i == 364) {
        canvas.drawRRect(r, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = C.amber);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _YearPainter o) => o.s != s || o.t != t;
}

/// The Activity destination: the year, then every session, newest first.
class StudyActivityView extends StatelessWidget {
  const StudyActivityView({super.key, required this.data});
  final dynamic data;

  @override
  Widget build(BuildContext context) => LearningStatsBuilder(
        data: data,
        builder: (context, s, tracks, a) {
          final recent = s.sessions.reversed.take(200).toList();
          // BI26121240: the layout every Activity destination now shares (ActivityPage); iSpark keeps its own year map
          // of minutes read.
          return ActivityPage(
            key: const Key('study-activity'),
            scrollable: false,
            padding: EdgeInsets.zero,
            title: 'Study activity',
            caption: '${s.activeDays365} active days this year · streak ${s.currentStreak} d (best ${s.longestStreak})',
            map: YearMap(stats: s),
            top: [_NowCard(activity: a)],
            kindLabels: const {'lesson': 'Read', 'listen': 'Listened', 'finished': 'Finished'},
            emptyText: 'Sessions show here as you read. Each one records the module, when, how long and how far.',
            entries: [
              for (final x in recent)
                ActivityEntry(
                  day: x.started,
                  at: x.started,
                  kind: x.finished ? 'finished' : (x.kind == 'listen' ? 'listen' : 'lesson'),
                  icon: x.kind == 'listen' ? Icons.headphones_rounded : (x.finished ? Icons.task_alt_rounded : Icons.chrome_reader_mode_rounded),
                  color: x.finished ? C.green : (x.kind == 'listen' ? C.cyan : C.greenBright),
                  title: x.title,
                  detail: [
                    s.courseTitles[x.course] ?? x.course,
                    if (x.wordsRead > 0) '${_compact(x.wordsRead)} words',
                    '${(x.maxFraction * 100).round()}% through',
                    _mins(x.minutes),
                  ].join(' · '),
                ),
            ],
          );
        },
      );
}

/// How many track rings the iSpark dashboard draws (BI26120611).
const int kTrackRingsShown = 6;

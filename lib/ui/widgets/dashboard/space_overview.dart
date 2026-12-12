/// BI26112930: the Overview a space wears until it has its own tailored dashboard, built from the on-phone analytics.
///
/// It uses the shared [SpaceDashboard] layout: the hero is time spent in the space today with the day streak beneath,
/// the two rows are opens and actions today, the strip is the week, and the large cards are the last 30 days, the
/// hours the space is used and where in it the time goes. Every card opens its detail. It reads only the analytics
/// log, so it works offline and fills in as the space is used.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../data/analytics.dart';
import '../../../theme.dart';
import 'space_dashboard.dart';

/// Loads the analytics window and keeps it fresh while the dashboard is on screen.
class AnalyticsBuilder extends StatefulWidget {
  const AnalyticsBuilder({super.key, this.days = 60, this.eager = false, required this.builder});
  final int days;

  /// Build at once with an empty window and again when the days are read, instead of a spinner (Rhythm, whose
  /// habits do not wait on 120 days of analytics).
  final bool eager;
  final Widget Function(BuildContext context, AnalyticsWindow w) builder;

  @override
  State<AnalyticsBuilder> createState() => _AnalyticsBuilderState();
}

class _AnalyticsBuilderState extends State<AnalyticsBuilder> {
  AnalyticsWindow? _w;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _load();
    // Timers keep running while it is open, so the numbers move; once every 30 seconds is plenty.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => _load());
  }

  Future<void> _load() async {
    final w = await Analytics.instance.window(widget.days);
    if (mounted) setState(() => _w = w);
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = _w;
    if (w == null) {
      if (widget.eager) return widget.builder(context, AnalyticsWindow(const []));
      return const SizedBox(height: 240, child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
    }
    return widget.builder(context, w);
  }
}

/// The numbers a space's generic Overview shows, worked out from the log. Pure, so it is tested.
class SpaceUsage {
  SpaceUsage(this.space, AnalyticsWindow w)
      : todaySecs = w.today.secs('space.time:$space'),
        todayOpens = w.today.count('space.open:$space'),
        todayActs = w.today.count('act:$space'),
        weekSecs = w.last(7).secs('space.time:$space'),
        prevWeekSecs = AnalyticsWindow(w.days.length >= 14 ? w.days.sublist(w.days.length - 14, w.days.length - 7) : const []).secs('space.time:$space'),
        weekOpens = w.last(7).count('space.open:$space'),
        weekActs = w.last(7).count('act:$space'),
        monthSecs = [for (final d in w.last(30).days) d.secs('space.time:$space').toDouble()],
        streak = w.streak((d) => d.count('space.open:$space') > 0),
        activeDays30 = w.last(30).activeDays((d) => d.count('space.open:$space') > 0),
        tabs = _strip(w.last(30).secondsUnder('tab.time:'), '$space/'),
        tabOpens = _strip(w.last(30).countsUnder('tab.open:'), '$space/'),
        queued = w.last(30).count('act.queued:$space'),
        hours = _hoursOf(space, w.last(30));

  final String space;
  final int todaySecs, todayOpens, todayActs, weekSecs, prevWeekSecs, weekOpens, weekActs, streak, activeDays30, queued;
  final List<double> monthSecs;
  final Map<String, int> tabs, tabOpens;
  final List<int> hours;

  static Map<String, int> _strip(Map<String, int> m, String prefix) => {
        for (final e in m.entries)
          if (e.key.startsWith(prefix)) e.key.substring(prefix.length): e.value,
      };

  /// The hour profile of the days the space was opened (the log keeps one profile per day, for every event).
  static List<int> _hoursOf(String space, AnalyticsWindow w) {
    final h = List<int>.filled(24, 0);
    for (final d in w.days) {
      if (d.count('space.open:$space') == 0) continue;
      for (var i = 0; i < 24; i++) {
        h[i] += d.hours[i];
      }
    }
    return h;
  }

  String? get topTab {
    if (tabs.isEmpty) return null;
    return (tabs.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
  }
}

Widget _withTop(Widget? top, Widget body) => top == null
    ? body
    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [top, const SizedBox(height: 14), body]);

class SpaceOverview extends StatelessWidget {
  const SpaceOverview({super.key, required this.space, required this.title, this.onOpenTab, this.top});
  final String space;
  final String title;
  final void Function(String tab)? onOpenTab;

  /// BI26121107: a space's own lead card above its usage dashboard (Settings puts sync, version and update there).
  final Widget? top;

  @override
  Widget build(BuildContext context) => AnalyticsBuilder(
        builder: (context, w) {
          final u = SpaceUsage(space, w);
          final peak = dashPeakHour(u.hours);
          return SingleChildScrollView(
            key: ValueKey('space-overview-$space'),
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 96),
            child: _withTop(top, SpaceDashboard(
              hero: DashHero(
                main: DashStat(
                  label: 'Today in $title',
                  value: u.todaySecs.toDouble(),
                  format: dashSecs,
                  icon: Icons.today_rounded,
                  sub: u.todayOpens == 0 ? 'first visit today' : 'over ${u.todayOpens} visit${u.todayOpens == 1 ? '' : 's'}',
                  detail: (_) => DashBars(values: u.monthSecs, format: dashSecs),
                ),
                second: DashStat(
                  label: 'day streak',
                  value: u.streak.toDouble(),
                  format: (v) => '${v.round()} d',
                  icon: Icons.local_fire_department_rounded,
                  color: C.amber,
                  sub: '${u.activeDays30} of the last 30 days',
                ),
              ),
              side: [
                DashStat(
                  label: 'Visits today',
                  value: u.todayOpens.toDouble(),
                  icon: Icons.login_rounded,
                  color: const Color(0xFF58A6FF),
                  sub: '${u.weekOpens} this week',
                  detail: (_) => DashBreakdown(items: u.tabOpens),
                ),
                DashStat(
                  label: 'Actions today',
                  value: u.todayActs.toDouble(),
                  icon: Icons.bolt_rounded,
                  color: const Color(0xFFBC8CFF),
                  sub: u.queued == 0 ? '${u.weekActs} this week' : '${u.queued} waited for a network',
                ),
              ],
              tri: [
                DashStat(label: 'this week', value: u.weekSecs.toDouble(), format: dashSecs, color: C.text),
                DashStat(label: 'visits this week', value: u.weekOpens.toDouble(), color: C.greenBright),
                DashStat(label: 'actions this week', value: u.weekActs.toDouble(), color: const Color(0xFFBC8CFF)),
              ],
              blocks: [
                DashBlock(
                  title: 'Last 30 days',
                  caption: 'Time on screen in $title each day; today in amber.',
                  child: DashBars(values: u.monthSecs, format: dashSecs),
                  pair: [
                    DashStat(
                      label: 'Against last week',
                      value: u.weekSecs.toDouble(),
                      format: dashSecs,
                      delta: dashChange(u.weekSecs, u.prevWeekSecs),
                      sub: u.prevWeekSecs == 0 ? 'nothing to compare yet' : 'vs ${dashSecs(u.prevWeekSecs.toDouble())}',
                      icon: Icons.trending_up_rounded,
                    ),
                    DashStat(
                      label: 'Days used',
                      value: u.activeDays30.toDouble(),
                      format: (v) => '${v.round()} / 30',
                      icon: Icons.calendar_month_rounded,
                      color: C.cyan,
                    ),
                  ],
                ),
                DashBlock(
                  title: 'When you use it',
                  caption: peak == null ? 'Activity by hour, last 30 days.' : 'Last 30 days. Busiest around $peak:00.',
                  accent: const Color(0xFF58A6FF),
                  child: DashHours(hours: u.hours),
                  pair: [
                    DashStat(
                      label: 'Busiest hour',
                      value: (peak ?? 0).toDouble(),
                      format: (v) => peak == null ? '-' : '${v.round()}:00',
                      icon: Icons.schedule_rounded,
                      color: const Color(0xFF58A6FF),
                    ),
                    DashStat(
                      label: 'Most-used part',
                      value: (u.tabs[u.topTab] ?? 0).toDouble(),
                      format: dashSecs,
                      sub: u.topTab,
                      icon: Icons.star_rounded,
                      color: C.amber,
                      onTap: u.topTab == null || onOpenTab == null ? null : () => onOpenTab!(u.topTab!),
                    ),
                  ],
                ),
                DashBlock(
                  title: 'Where the time goes',
                  caption: 'Each part of $title, last 30 days.',
                  accent: C.amber,
                  child: DashBreakdown(items: u.tabs, format: dashSecs),
                ),
              ],
            )),
          );
        },
      );
}

/// The Activity destination: day by day, what happened in the space.
class SpaceActivity extends StatelessWidget {
  const SpaceActivity({super.key, required this.space, required this.title});
  final String space;
  final String title;

  @override
  Widget build(BuildContext context) => AnalyticsBuilder(
        days: 30,
        builder: (context, w) {
          final days = [for (final d in w.days.reversed) if (d.count('space.open:$space') > 0 || d.count('act:$space') > 0) d];
          if (days.isEmpty) {
            return Padding(
              padding: const EdgeInsets.all(20),
              child: Text('Nothing recorded in $title yet. Each visit, the time spent and every change made here will show, day by day.',
                  style: T.body2.copyWith(color: C.text2)),
            );
          }
          return ListView(
            key: ValueKey('space-activity-$space'),
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 96),
            children: [
              for (final d in days)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.border)),
                  child: Row(children: [
                    SizedBox(
                      width: 54,
                      child: Text('${d.date.day}/${d.date.month}', style: T.mono.copyWith(color: C.text2)),
                    ),
                    Expanded(
                      child: Text(
                        [
                          dashSecs(d.secs('space.time:$space').toDouble()),
                          '${d.count('space.open:$space')} visit${d.count('space.open:$space') == 1 ? '' : 's'}',
                          if (d.count('act:$space') > 0) '${d.count('act:$space')} change${d.count('act:$space') == 1 ? '' : 's'}',
                        ].join(' · '),
                        style: T.small.copyWith(color: C.text2),
                      ),
                    ),
                  ]),
                ),
            ],
          );
        },
      );
}

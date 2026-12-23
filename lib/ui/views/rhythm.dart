import 'package:flutter/material.dart';
import 'mind_view.dart';

import '../../app_scope.dart';
import '../../services/focus_session.dart';
import '../../services/habit_center.dart';
import '../../services/habit_plan.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../widgets/activity_timeline.dart';
import '../widgets/lights_out_card.dart';
import '../widgets/rhythm_charts.dart';
import '../widgets/common.dart';
import '../widgets/dashboard/space_dashboard.dart';
import '../widgets/dashboard/space_overview.dart' show AnalyticsBuilder;
import '../widgets/space_header.dart';
import 'personal_dash_model.dart';
import 'rhythm_focus.dart';

/// Rhythm: build, keep and see the habits (BI26121102, Sconl, 11 Dec 2026: "help me build, monitor and stay consistent
/// with good habits", the analytics "deliberate", "the whole experience well architected").
///
/// Five destinations: Today (the dashboard, My day and what is due), Habits (configure: what, when, how it is judged,
/// when it asks), Focus (the focus session), Insights (consistency, streaks, the weekday each habit slips) and
/// Activity (the year, moved here from its own slot, and the day-by-day log).
///
/// A habit is kept when it is ticked, or when its evidence meets it (the watch's wake time, sleep and steps; reading
/// time in iSpark; focus minutes). Four habits pulse derives from commits, lessons, journal and tasks are shown as
/// evidence, not checkboxes, because a tick the next sync overwrites is a lie about who is in control.
class RhythmView extends StatefulWidget {
  const RhythmView({super.key, this.onOpenSub});

  /// Switches the Personal tab to another sub-tab (Study 1, Holdings 2, Journal 3).
  final void Function(int sub)? onOpenSub;

  static const tabLabels = ['Overview', 'Insights', 'Habits', 'Focus', 'Activity'];

  /// BI26101816: the search finds a habit by title, focus word, minimum version or anchor and opens the Habits tab.
  static List<SpaceHit> hitsFor(BuildContext context) => [
        for (final h in fmt.lm(fmt.m(AppScope.of(context).store.rhythm.value)['habits']))
          if (fmt.s(h['title']).isNotEmpty)
            SpaceHit(
              title: fmt.s(h['title']),
              subtitle: [fmt.s(h['focusWord']), fmt.s(h['minimumVersion']), fmt.s(h['anchor'])].where((x) => x.isNotEmpty).join(' · '),
              tab: 1,
            ),
      ];

  /// Consecutive days up to and including [today] (or ending yesterday when today is not yet ticked) that [habitId] is done.
  static int habitStreak(Map<String, dynamic> logs, String habitId, DateTime today) {
    var day = DateTime(today.year, today.month, today.day);
    if (!fmt.b(fmt.m(logs[fmt.isoDate(day)])[habitId])) day = day.subtract(const Duration(days: 1));
    var n = 0;
    while (fmt.b(fmt.m(logs[fmt.isoDate(day)])[habitId])) {
      n++;
      day = day.subtract(const Duration(days: 1));
    }
    return n;
  }

  @override
  State<RhythmView> createState() => _RhythmViewState();
}

/// Everything the Rhythm screens read, worked out once per build.
class _Model {
  _Model(this.habits, this.logs, this.days, this.evidence, this.now) {
    today = dayOf(now);
    active = [for (final h in habits) if (!habitArchived(h)) h];
    archived = [for (final h in habits) if (habitArchived(h)) h];
    due = [for (final h in active) if (dueOn(h, today)) h];
    stats = {for (final h in active) fmt.s(h['id']): habitStats(h, today, (d) => kept(h, d), missed: (d) => missedOn(logs, fmt.s(h['id']), d))};
  }
  final List<Map<String, dynamic>> habits;
  final Map<String, dynamic> logs;
  final List<Map<String, dynamic>> days;
  final Map<String, DayEvidence> evidence;
  final DateTime now;
  late final DateTime today;
  late final List<Map<String, dynamic>> active;
  late final List<Map<String, dynamic>> archived;
  late final List<Map<String, dynamic>> due;
  late final Map<String, HabitStats> stats;

  DayEvidence ev(DateTime d) => evidence[fmt.isoDate(d)] ?? const DayEvidence();

  bool kept(Map<String, dynamic> h, DateTime d) => loggedOn(logs, fmt.s(h['id']), d) || judged(h, ev(d)) == true;

  int get doneToday => due.where((h) => kept(h, today)).length;
  int get consistency => consistencyScore(stats.values.toList());

  HabitStats? get bestRunning {
    HabitStats? best;
    for (final s in stats.values) {
      if (best == null || s.streak > best.streak) best = s;
    }
    return best;
  }
}

class _RhythmViewState extends State<RhythmView> {
  final _tabs = SpaceTabController();

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SpaceView(
      space: 'rhythm',
      searchHint: 'Search habits',
      hits: RhythmView.hitsFor,
      controller: _tabs,
      tabs: [
        // BI26121514 (Sconl, 15 Dec 2026): Insights right after Overview on the rail.
        SpaceTab('Overview', _body((m) => _today(context, m))),
        SpaceTab('Insights', _body((m) => _insights(context, m)), icon: Icons.insights_rounded),
        SpaceTab('Habits', _body((m) => _habitsTab(context, m))),
        SpaceTab('Focus', _body((m) => FocusPanel(habits: m.habits))),
        SpaceTab('Activity', _body((m) => _activity(context, m)), icon: Icons.history_rounded),
      ],
    );
  }

  Widget _body(Widget Function(_Model m) build) {
    final services = AppScope.of(context);
    return SnapshotView(
      snapshot: services.store.rhythm,
      builder: (context, data) => AnalyticsBuilder(
        days: 120,
        eager: true,
        builder: (context, w) {
          final map = fmt.m(data);
          final evidence = {...HabitCenter.instance.evidence, ...evidenceByDay(w)};
          return build(_Model(fmt.lm(map['habits']), fmt.m(map['logs']), fmt.lm(map['days']), evidence, DateTime.now()));
        },
      ),
    );
  }

  // ---------- Today ----------

  Widget _today(BuildContext context, _Model m) {
    final services = AppScope.of(context);
    final ev = m.ev(m.today);
    final last = m.ev(m.today);
    final best = m.bestRunning;
    final next = nextNudge(m.habits, m.logs, m.now, evidence: m.evidence);
    final left = [for (final h in m.due) if (!m.kept(h, m.today)) h];
    final focus = FocusStore.instance.run;
    final blocks = blocksProgress(fmt.lm(fmt.m(services.store.dayBlock.value)['blocks']), m.now);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // BI26112930: Rhythm's dashboard. The square is today's due habits kept, with the consistency score beneath.
      SpaceDashboard(
        key: const Key('rhythm-dashboard'),
        hero: DashHero(
          main: DashStat(
            label: 'Kept today',
            value: m.doneToday.toDouble(),
            format: (v) => '${v.round()} / ${m.due.length}',
            icon: Icons.check_circle_rounded,
            color: m.due.isNotEmpty && m.doneToday == m.due.length ? C.greenBright : C.amber,
            sub: m.due.isEmpty ? 'nothing due today' : (left.isEmpty ? 'all kept' : '${left.length} to go'),
          ),
          second: DashStat(label: 'consistency, 30 days', value: m.consistency.toDouble(), format: (v) => '${v.round()}%',
              icon: Icons.insights_rounded, color: C.cyan, onTap: () => _tabs.select(1)),
        ),
        side: [
          DashStat(
            label: best == null || best.streak == 0 ? 'Longest streak now' : best.title,
            value: (best?.streak ?? 0).toDouble(),
            format: (v) => '${v.round()} d',
            icon: Icons.local_fire_department_rounded,
            color: C.amber,
            onTap: () => _tabs.select(1),
          ),
          DashStat(
            label: 'Slept last night',
            value: (last.sleepMin ?? 0).toDouble(),
            format: (v) => last.sleepMin == null ? '-' : '${v ~/ 60}h ${(v % 60).round().toString().padLeft(2, '0')}',
            icon: Icons.bedtime_rounded,
            color: (last.sleepMin ?? 0) >= 420 ? C.greenBright : C.violet,
          ),
        ],
        // BI26122187 (Sconl, 21 Dec 2026): the square and its two stats, then wellbeing, then the three-stat strip.
        // BI26121605: one combined graph, the Average its focus and no key; a tap on it opens Insights.
        beforeTri: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const DashSection(wellbeingName),
          DashLargeCard(
            block: DashBlock(
              title: wellbeingName,
              caption: 'Every line from your notes on one graph; zero is your neutral. Tap the graph for Insights.',
              accent: C.violet,
              child: _MoodBlock(onOpen: () => _tabs.select(1)),
            ),
          ),
        ]),
        tri: [
          DashStat(label: 'read today, min', value: (ev.studySecs ~/ 60).toDouble(), color: C.greenBright),
          DashStat(label: 'focused, min', value: (ev.focusSecs ~/ 60).toDouble(), color: C.cyan, onTap: () => _tabs.select(3)),
          DashStat(label: 'steps', value: (ev.steps ?? 0).toDouble(), format: dashCompact, color: C.violet),
        ],
        blocks: [
          // BI26121515: lights out as a habit: a night is kept when the app stays quiet from lights out to wake.
          const DashBlock(
            title: 'Lights out',
            caption: 'Kept when the app stays quiet from lights out to wake; bars are the quiet hours.',
            accent: C.violet,
            child: LightsOutNights(),
          ),
          DashBlock(
            section: 'Today',
            title: 'My day',
            caption: 'Where the day stands and the one thing to do next.',
            child: _MyDay(
              blockName: blocks.currentName,
              blocksDone: blocks.done,
              blocksTotal: blocks.total,
              next: next,
              left: left,
              ev: ev,
              focusRunning: focus != null,
              onFocus: () => _tabs.select(3),
              onHabits: () => _tabs.select(2),
            ),
          ),
        ],
      ),
      SectionLabel(m.due.isEmpty ? 'Today' : 'Due today · ${m.doneToday} of ${m.due.length}'),
      if (m.active.isEmpty)
        _SuggestPanel(habits: m.habits)
      else if (m.due.isEmpty)
        const EmptyState('Nothing due today', 'Habits set to other weekdays rest today.', icon: Icons.self_improvement_rounded),
      ...m.due.map((h) => _tile(context, m, h)),
    ]);
  }

  Widget _tile(BuildContext context, _Model m, Map<String, dynamic> h, {bool detail = false}) {
    final services = AppScope.of(context);
    final id = fmt.s(h['id']);
    final serverAuto = serverDerivedHabits.contains(id);
    final logged = loggedOn(m.logs, id, m.today);
    final done = m.kept(h, m.today);
    final st = m.stats[id];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _HabitTile(
        habit: h,
        done: done,
        auto: serverAuto,
        progress: progressLine(h, m.ev(m.today)),
        streak: detail ? st?.streak : null,
        rate30: detail ? st?.rate30 : null,
        streakKey: Key('streak-$id'),
        onEdit: () => _editHabit(context, m.habits, h),
        onToggle: serverAuto
            ? null
            : () async {
                final res = await services.mutations.toggleHabit(date: fmt.isoDate(m.today), habitId: id, done: !logged);
                if (!context.mounted) return;
                if (!res.ok) {
                  toast(context, res.error!, error: true);
                } else if (res.queued) {
                  toast(context, 'Queued - will sync');
                }
              },
      ),
    );
  }

  // ---------- Habits ----------

  Widget _habitsTab(BuildContext context, _Model m) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel('Habits · ${m.active.length}',
          trailing: TextButton.icon(
            key: const Key('habit-add'),
            onPressed: () => _editHabit(context, m.habits, null),
            icon: const Icon(Icons.add_rounded, size: 16),
            label: const Text('Habit'),
          )),
      if (m.active.isEmpty) const EmptyState('No habits yet', 'Add one, or take the suggestions below.', icon: Icons.repeat_rounded),
      ...m.active.map((h) => _tile(context, m, h, detail: true)),
      if (missingSuggestions(m.habits).isNotEmpty) ...[const SizedBox(height: 8), _SuggestPanel(habits: m.habits)],
      if (m.archived.isNotEmpty)
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(horizontal: 2),
            title: Text('Archived · ${m.archived.length}', style: T.label.copyWith(color: C.text2)),
            children: [
              for (final h in m.archived)
                ListTile(
                  dense: true,
                  title: Text(fmt.s(h['title']), style: T.body2.copyWith(color: C.text2)),
                  trailing: TextButton(onPressed: () => _save(context, m.habits, {...h, 'archived': false}), child: const Text('Restore')),
                ),
            ],
          ),
        ),
      const SizedBox(height: 8),
      Text('Tap a habit to tick it, hold it to change it: what it is, the days it is due, how it is judged and when it asks.',
          style: T.tiny),
    ]);
  }

  Future<void> _save(BuildContext context, List<Map<String, dynamic>> habits, Map<String, dynamic> updated) async {
    final services = AppScope.of(context);
    final id = fmt.s(updated['id']);
    final exists = habits.any((h) => fmt.s(h['id']) == id);
    final next = exists ? [for (final h in habits) fmt.s(h['id']) == id ? updated : h] : [...habits, updated];
    final res = await services.mutations.saveHabits(next);
    if (!context.mounted) return;
    if (!res.ok) {
      toast(context, res.error!, error: true);
    } else if (res.queued) {
      toast(context, 'Queued - will sync');
    }
  }

  /// BI26092515, BI26121102: add or edit a habit. The whole list is sent back (pulse replaces it and keeps every field).
  Future<void> _editHabit(BuildContext context, List<Map<String, dynamic>> habits, Map<String, dynamic>? existing) {
    final title = TextEditingController(text: fmt.s(existing?['title']));
    final why = TextEditingController(text: fmt.s(existing?['why']));
    final word = TextEditingController(text: fmt.s(existing?['focusWord']));
    final minimum = TextEditingController(text: fmt.s(existing?['minimumVersion']));
    final anchor = TextEditingController(text: fmt.s(existing?['anchor']));
    final target = TextEditingController(text: existing == null || habitTarget(existing) == 0 ? '' : '${habitTarget(existing)}');
    final remind = TextEditingController(text: existing == null ? '' : habitReminders(existing).join(', '));
    var source = existing == null ? HabitSource.manual : habitSource(existing);
    final days = <int>{...?(existing == null ? null : habitDays(existing))};
    final serverAuto = existing != null && serverDerivedHabits.contains(fmt.s(existing['id']));
    const dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    String unit(HabitSource s) => switch (s) {
          HabitSource.wake => 'latest time to be up, as minutes after midnight (300 is 05:00)',
          HabitSource.sleep => 'minutes asleep (420 is 7 hours)',
          HabitSource.study => 'minutes read',
          HabitSource.steps => 'steps',
          HabitSource.focus => 'minutes focused',
          HabitSource.manual => '',
        };
    return showFormSheet(
      context,
      title: existing == null ? 'New habit' : 'Edit habit',
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Field(label: 'Habit', controller: title, autofocus: existing == null),
          Field(label: 'Why', controller: why, hint: 'one line, said in the reminder'),
          if (!serverAuto) ...[
            Segmented(
              label: 'How it is judged',
              options: [for (final s in HabitSource.values) s.label],
              value: source.label,
              onChanged: (v) => setSheet(() => source = HabitSource.values.firstWhere((s) => s.label == v)),
            ),
            if (source != HabitSource.manual) Field(label: 'Target', controller: target, hint: unit(source), keyboardType: TextInputType.number),
          ],
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('DUE ON (NONE PICKED: EVERY DAY)', style: T.label.copyWith(letterSpacing: 0.6)),
          ),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (var d = 1; d <= 7; d++)
              Pill(dayNames[d - 1], selected: days.contains(d), onTap: () => setSheet(() => days.contains(d) ? days.remove(d) : days.add(d))),
          ]),
          const SizedBox(height: 12),
          Field(label: 'Ask me at', controller: remind, hint: 'times, e.g. 05:10, 21:30; empty for no reminder'),
          Field(label: 'Smallest version', controller: minimum, hint: 'optional, e.g. one section'),
          Field(label: 'Anchor', controller: anchor, hint: 'optional: what it is stacked on'),
          Field(label: 'Focus word', controller: word, hint: 'optional, e.g. Recovery: links it to a cycle focus'),
          const SizedBox(height: 4),
          FilledButton(
            key: const Key('habit-save'),
            onPressed: () async {
              if (title.text.trim().isEmpty) return;
              final times = remind.text.split(RegExp(r'[,\s]+')).map((t) => t.trim()).where((t) => parseHm(t) != null).map((t) => hm(parseHm(t)!)).toList();
              Navigator.pop(ctx);
              final focus = word.text.trim();
              final updated = <String, dynamic>{
                ...?existing,
                if (existing == null) 'id': 'h-${DateTime.now().millisecondsSinceEpoch}',
                'title': title.text.trim(),
                'why': why.text.trim(),
                'focusWord': focus,
                'minimumVersion': minimum.text.trim(),
                'anchor': anchor.text.trim(),
                if (!serverAuto) 'source': source.name,
                if (!serverAuto) 'target': int.tryParse(target.text.trim()) ?? 0,
                'days': (days.toList()..sort()),
                'remind': times,
                // A habit starts when it is first linked to a word; editing keeps its original start.
                if (focus.isNotEmpty && fmt.s(existing?['startedAt']).isEmpty) 'startedAt': fmt.isoDate(DateTime.now()),
              };
              await _save(context, habits, updated);
            },
            child: Text(existing == null ? 'Add' : 'Save'),
          ),
          if (existing != null && !serverAuto)
            TextButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await _save(context, habits, {...existing, 'archived': true});
              },
              child: const Text('Archive (keeps its history)'),
            ),
        ]),
      ),
    );
  }

  // ---------- Insights ----------

  /// BI26121605: Insights holds everything inline: the stats, the Wellbeing graph, its patterns and days, then the
  /// habit record. Only a chosen day pops up.
  Widget _insights(BuildContext context, _Model m) {
    final snap = AppScope.of(context).store.moodMetrics;
    snap.ensureFresh();
    return ListenableBuilder(listenable: snap, builder: (context, _) => _insightsBody(context, m, fmt.lm(fmt.m(snap.value)['days'])));
  }

  Widget _insightsBody(BuildContext context, _Model m, List<Map<String, dynamic>> moodRows) {
    final stats = [for (final h in m.active) m.stats[fmt.s(h['id'])]!];
    if (stats.isEmpty) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        MindInsights(today: m.now),
        const SizedBox(height: 12),
        const EmptyState('No habits to read yet', 'Add habits on the Habits tab; the record builds from the first day.', icon: Icons.insights_rounded),
      ]);
    }
    final (well, wellDelta) = latestWithChange(moodRows, 'avg', m.now);
    final (best, worst) = bestAndWorst(moodRows, m.now, 30);
    final weekAll = <double>[
      for (var w = 0; w < 12; w++) stats.fold<double>(0, (a, s) => a + s.weeks[w]) / stats.length * 100,
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SpaceDashboard(
        key: const Key('rhythm-insights'),
        // BI26121605 (Sconl, 16 Dec 2026): the square is your state (the average of every line), with the best and worst
        // days of the month beside it; a tap on either explains why. Labels kept short enough never to be cut.
        hero: DashHero(
          main: DashStat(
            label: wellbeingName,
            value: well ?? 0,
            format: (v) => well == null ? '-' : signed(v),
            icon: Icons.favorite_rounded,
            color: well == null ? C.text3 : (well >= 0 ? C.greenBright : C.amber),
            sub: well == null ? 'no reading yet' : (wellDelta == null ? 'latest day' : '${signed(wellDelta)} on the day before'),
          ),
          second: DashStat(label: 'habits kept', value: m.consistency.toDouble(), format: (v) => '${v.round()}%', icon: Icons.insights_rounded, color: C.cyan),
        ),
        side: [
          DashStat(
            label: best == null ? 'Best day' : 'Best · ${_short(best)}',
            value: best == null ? 0 : (dayValue(best, 'avg') ?? 0),
            format: (v) => best == null ? '-' : signed(v),
            icon: Icons.wb_sunny_rounded,
            color: C.greenBright,
            onTap: best == null ? null : () => openMindDay(context, best, heading: 'Best day, last 30 days'),
          ),
          DashStat(
            label: worst == null ? 'Worst day' : 'Worst · ${_short(worst)}',
            value: worst == null ? 0 : (dayValue(worst, 'avg') ?? 0),
            format: (v) => worst == null ? '-' : signed(v),
            icon: Icons.nights_stay_rounded,
            color: C.amber,
            onTap: worst == null ? null : () => openMindDay(context, worst, heading: 'Hardest day, last 30 days'),
          ),
        ],
        tri: [
          DashStat(label: 'this week', value: weekAll.last, format: (v) => '${v.round()}%'),
          DashStat(label: 'last week', value: weekAll[10], format: (v) => '${v.round()}%', color: C.cyan),
          DashStat(label: 'best streak', value: stats.fold<int>(0, (a, s) => s.best > a ? s.best : a).toDouble(), format: (v) => '${v.round()} d', color: C.amber),
        ],
      ),
      // BI26121640 / BI26121641 (Sconl's note nhp4kxnvsar, 16 Dec 2026): the Wellbeing card sits above In depth, right
      // under the glance, rather than after the habit charts.
      const SizedBox(height: 14),
      DashSection(wellbeingName),
      MindInsights(today: m.now),
      const SizedBox(height: 6),
      const DashSection('In depth'),
      for (final b in <DashBlock>[
          DashBlock(
            title: 'Kept each day, 30 days',
            caption: 'Share of the day\'s due habits kept.',
            accent: C.greenBright,
            child: TrendLine(values: _keptPerDay(m, 30)),
          ),
          DashBlock(
            title: 'By weekday',
            caption: 'Share of due days kept on each weekday, last 12 weeks. The strongest day is green.',
            accent: C.cyan,
            child: WeekdayBars(shares: _keptByWeekday(m)),
          ),
          DashBlock(title: 'Last 12 weeks', caption: 'Share of due days kept each week, all habits.', child: DashBars(values: weekAll, format: (v) => '${v.round()}%')),
      ]) DashLargeCard(block: b),
      const SectionLabel('Each habit'),
      for (final s in stats) _HabitInsight(stats: s),
    ]);
  }

  // ---------- Activity ----------

  Widget _activity(BuildContext context, _Model m) {
    // BI26121240: the shared Activity layout (iSpark's): the year in a card, then each day on the timeline.
    return ActivityPage(
      scrollable: false,
      padding: EdgeInsets.zero,
      title: 'The year',
      caption: 'Every square is a day: commits, lessons, journal, tasks and ticked habits together.',
      map: _Heatmap(days: m.days),
      today: m.today,
      kindLabels: const {'habit': 'Habits', 'sleep': 'Sleep', 'study': 'Reading', 'focus': 'Focus', 'steps': 'Steps'},
      emptyText: 'Nothing recorded in the last three weeks.',
      entries: [
        for (var i = 0; i < 21; i++) ..._rhythmDayEntries(m, m.today.subtract(Duration(days: i))),
      ],
    );
  }
}

/// BI26121102: "My day", rethought (Sconl: the old tile was not "functional, or relevant, or even practically
/// helpful"). Four lines a glance can use: where the day is, the next thing it will ask, the body (wake, sleep, steps)
/// and the mind (reading, focus), and what is left, with a button to the thing to do.
class _MyDay extends StatelessWidget {
  const _MyDay({
    required this.blockName,
    required this.blocksDone,
    required this.blocksTotal,
    required this.next,
    required this.left,
    required this.ev,
    required this.focusRunning,
    required this.onFocus,
    required this.onHabits,
  });
  final String blockName;
  final int blocksDone;
  final int blocksTotal;
  final HabitNudge? next;
  final List<Map<String, dynamic>> left;
  final DayEvidence ev;
  final bool focusRunning;
  final VoidCallback onFocus;
  final VoidCallback onHabits;

  @override
  Widget build(BuildContext context) {
    Widget line(IconData icon, Color color, String head, String body, {VoidCallback? onTap, Key? key}) => InkWell(
          key: key,
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(head, style: T.w500(T.body2.copyWith(color: C.text))),
                  if (body.isNotEmpty) Text(body, style: T.small.copyWith(color: C.text2)),
                ]),
              ),
              if (onTap != null) const Icon(Icons.chevron_right_rounded, size: 18, color: C.text3),
            ]),
          ),
        );
    final body = [
      ev.wakeMin == null ? 'wake time not in yet' : 'up at ${hm(ev.wakeMin!)}',
      if (ev.sleepMin != null) 'slept ${ev.sleepMin! ~/ 60}h ${(ev.sleepMin! % 60).toString().padLeft(2, '0')}',
      if (ev.steps != null) '${ev.steps} steps',
    ].join(' · ');
    return Column(key: const Key('rhythm-my-day'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      line(Icons.schedule_rounded, C.cyan, blockName.isEmpty ? 'Between blocks' : 'Now: $blockName', '$blocksDone of $blocksTotal blocks behind you'),
      line(
        Icons.notifications_active_rounded,
        C.amber,
        next == null ? 'No more reminders today' : 'Next: ${next!.title.replaceFirst('Did you: ', '').replaceFirst('?', '')} at ${hm(next!.at.hour * 60 + next!.at.minute)}',
        next == null ? 'The rest of the day is yours.' : next!.body,
      ),
      line(Icons.favorite_rounded, C.violet, 'Body', body),
      line(Icons.menu_book_rounded, C.greenBright, 'Mind', 'read ${ev.studySecs ~/ 60} min · focused ${ev.focusSecs ~/ 60} min',
          onTap: onFocus, key: const Key('my-day-focus')),
      line(
        left.isEmpty ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
        left.isEmpty ? C.greenBright : C.text2,
        left.isEmpty ? 'Every habit due today is kept' : '${left.length} left: ${left.take(3).map((h) => fmt.s(h['title'])).join(', ')}',
        '',
        onTap: onHabits,
      ),
      const SizedBox(height: 6),
      FilledButton.tonalIcon(
        onPressed: onFocus,
        icon: Icon(focusRunning ? Icons.timer_rounded : Icons.play_arrow_rounded),
        label: Text(focusRunning ? 'Back to the focus session' : 'Start a focus session'),
      ),
    ]);
  }
}

/// One habit's record on Insights: kept rates, streaks, the 12-week trend and the weekday it slips.
class _HabitInsight extends StatelessWidget {
  const _HabitInsight({required this.stats});
  final HabitStats stats;

  @override
  Widget build(BuildContext context) {
    String pct(double? v) => v == null ? '-' : '${(v * 100).round()}%';
    const dayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    final weak = stats.weakDay;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(
        key: Key('insight-${stats.id}'),
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(stats.title, style: T.w600(T.body2.copyWith(color: C.text)))),
            Text('${stats.streak} d now · best ${stats.best} d', style: T.monoSmall.copyWith(color: C.amber)),
            // BI26121320: the Missed answers, counted apart from days simply left open.
            if (stats.missed30 > 0)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text('missed ${stats.missed30} in 30 d', key: const Key('habit-missed30'), style: T.monoSmall.copyWith(color: C.red)),
              ),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: _Rate(label: '7 days', value: stats.rate7, text: pct(stats.rate7))),
            const SizedBox(width: 12),
            Expanded(child: _Rate(label: '30 days', value: stats.rate30, text: pct(stats.rate30))),
          ]),
          const SizedBox(height: 10),
          SizedBox(
            height: 28,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final w in stats.weeks)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1.5),
                    child: Container(
                      height: 3 + 25 * w,
                      decoration: BoxDecoration(color: C.greenBright.withValues(alpha: 0.35 + 0.65 * w), borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 8),
          Row(children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Column(children: [
                  Text(dayLetters[i], style: T.tiny),
                  Text(stats.byWeekday[i] == null ? '·' : '${(stats.byWeekday[i]! * 100).round()}', style: T.monoSmall.copyWith(
                      color: stats.byWeekday[i] == null ? C.text3 : (stats.byWeekday[i]! >= 0.8 ? C.greenBright : (stats.byWeekday[i]! >= 0.5 ? C.amber : C.red)))),
                ]),
              ),
          ]),
          if (weak != null) ...[
            const SizedBox(height: 8),
            Text('It slips most on $weak. Set a reminder for that day, or shrink it to its smallest version then.', style: T.small.copyWith(color: C.text2)),
          ],
        ]),
      ),
    );
  }
}

class _Rate extends StatelessWidget {
  const _Rate({required this.label, required this.value, required this.text});
  final String label;
  final double? value;
  final String text;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Text(label, style: T.tiny), const Spacer(), Text(text, style: T.monoSmall.copyWith(color: C.text))]),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(value: value ?? 0, minHeight: 6, color: C.greenBright, backgroundColor: C.surface),
        ),
      ]);
}

/// The suggested habits not yet added, with one tap to add each or all.
class _SuggestPanel extends StatelessWidget {
  const _SuggestPanel({required this.habits});
  final List<Map<String, dynamic>> habits;

  Future<void> _add(BuildContext context, List<Map<String, dynamic>> picks) async {
    final res = await AppScope.of(context).mutations.saveHabits([...habits, ...picks]);
    if (!context.mounted) return;
    if (!res.ok) {
      toast(context, res.error!, error: true);
    } else {
      toast(context, res.queued ? 'Queued - will sync' : 'Added ${fmt.plural(picks.length, 'habit')}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final missing = missingSuggestions(habits);
    if (missing.isEmpty) return const SizedBox();
    return Panel(
      key: const Key('habit-suggestions'),
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Suggested for you', style: T.w600(T.body2.copyWith(color: C.text)))),
          TextButton(key: const Key('habit-suggest-all'), onPressed: () => _add(context, missing), child: const Text('Add all')),
        ]),
        Text('Each comes with its reminder times and is judged from the watch, iSpark or focus sessions where it can be.',
            style: T.tiny),
        const SizedBox(height: 6),
        for (final s in missing)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(fmt.s(s['title']), style: T.body2.copyWith(color: C.text)),
            subtitle: Text(
              [
                habitSource(s).label,
                if (habitDays(s).isNotEmpty) habitDays(s).map((d) => const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d - 1]).join(' '),
                if (habitReminders(s).isNotEmpty) 'asks ${habitReminders(s).join(', ')}',
              ].join(' · '),
              style: T.tiny,
            ),
            trailing: IconButton(icon: const Icon(Icons.add_circle_outline_rounded, color: C.greenBright), onPressed: () => _add(context, [s])),
          ),
      ]),
    );
  }
}

class _HabitTile extends StatelessWidget {
  const _HabitTile({
    required this.habit,
    required this.done,
    required this.auto,
    required this.onToggle,
    required this.onEdit,
    this.progress,
    this.streak,
    this.rate30,
    this.streakKey,
  });

  final Map<String, dynamic> habit;
  final bool done;
  final bool auto;
  final VoidCallback? onToggle;
  final VoidCallback onEdit;

  /// BI26121102: how far the evidence has it today ("18 of 30 min read"), for a habit judged by evidence.
  final String? progress;
  final int? streak;
  final double? rate30;
  final Key? streakKey;

  /// BI26092515: colour of a stage tag. The stage itself is derived by the
  /// server from the cycle mix; this only paints it.
  static Color _stageColor(String stage) {
    switch (stage) {
      case 'primary':
        return C.greenBright;
      case 'secondary':
        return C.cyan;
      case 'tertiary':
        return C.violet;
      case 'maintenance':
        return C.text2;
      default:
        return C.text3;
    }
  }

  @override
  Widget build(BuildContext context) {
    final word = fmt.s(habit['focusWord']);
    final stage = fmt.s(habit['stage']);
    final minimum = fmt.s(habit['minimumVersion']);
    final anchor = fmt.s(habit['anchor']);
    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      onTap: onToggle,
      onLongPress: onEdit,
      borderColor: done ? C.greenDim.withValues(alpha: 0.5) : C.border,
      color: done ? C.greenBg2 : C.panel,
      child: Row(
        children: [
          // BN26091026/BG26091017: never render a raw, user-authored
          // icon/emoji field straight from data -- one fixed monochrome
          // glyph for every habit, matching web's svgIcon('pin', ...) fix.
          Icon(Icons.push_pin_outlined, size: 17, color: C.text2),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(fmt.s(habit['title']),
                    style: T.w500(T.body2.copyWith(
                        color: done ? C.text : C.text2))),
                if (auto)
                  Text('tracked automatically', style: T.tiny),
                if (progress != null) Text(progress!, style: T.tiny.copyWith(color: done ? C.greenBright : C.text2)),
                if (habitReminders(habit).isNotEmpty || habitDays(habit).isNotEmpty)
                  Text(
                      [
                        if (habitDays(habit).isNotEmpty) habitDays(habit).map((d) => const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d - 1]).join(' '),
                        if (habitReminders(habit).isNotEmpty) 'asks ${habitReminders(habit).join(', ')}',
                      ].join(' · '),
                      style: T.tiny.copyWith(color: C.text3)),
                if (streak != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      ['streak ${streak}d', if (rate30 != null) '${(rate30! * 100).round()}% of 30 days'].join(' · '),
                      key: streakKey,
                      style: T.monoSmall.copyWith(color: C.cyan),
                    ),
                  ),
                if (word.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            border: Border.all(
                                color: _stageColor(stage).withValues(alpha: 0.6)),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                              stage.isEmpty ? word : '$word · $stage',
                              style: T.tiny
                                  .copyWith(color: _stageColor(stage))),
                        ),
                      ],
                    ),
                  ),
                if (minimum.isNotEmpty || anchor.isNotEmpty)
                  Text(
                      [
                        if (minimum.isNotEmpty) minimum,
                        if (anchor.isNotEmpty) 'after: $anchor',
                      ].join(' · '),
                      style: T.tiny),
              ],
            ),
          ),
          if (auto)
            Icon(
              done
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 20,
              color: done ? C.green : C.text3,
            )
          else
            Checkbox(
              value: done,
              onChanged: onToggle == null ? null : (_) => onToggle!(),
            ),
        ],
      ),
    );
  }
}

/// A year of activity as a 7-row grid, most recent column on the right.
class _Heatmap extends StatelessWidget {
  const _Heatmap({required this.days});
  final List<Map<String, dynamic>> days;

  static const _cell = 9.0;
  static const _gap = 2.0;

  Color _shade(int count) {
    if (count <= 0) return C.surface;
    if (count == 1) return C.greenDim.withValues(alpha: 0.45);
    if (count == 2) return C.greenDim.withValues(alpha: 0.7);
    if (count <= 4) return C.green;
    return C.greenBright;
  }

  @override
  Widget build(BuildContext context) {
    if (days.isEmpty) {
      return const EmptyState('No rhythm yet',
          'Tick a habit and this fills in.', icon: Icons.grid_on_rounded);
    }
    // Pad the front so the first column starts on a Sunday, which is what makes
    // the rows read as weekdays rather than an arbitrary 7-way split.
    final first = fmt.parseDate(days.first['date']) ?? DateTime.now();
    final lead = first.weekday % 7;
    final cells = <Map<String, dynamic>?>[
      ...List.filled(lead, null),
      ...days,
    ];
    final weeks = (cells.length / 7).ceil();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          reverse: true, // open on the present, not on last August
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var w = 0; w < weeks; w++)
                Padding(
                  padding: const EdgeInsets.only(right: _gap),
                  child: Column(
                    children: [
                      for (var dow = 0; dow < 7; dow++)
                        Builder(builder: (_) {
                          final idx = w * 7 + dow;
                          final cell =
                              idx < cells.length ? cells[idx] : null;
                          if (cell == null) {
                            return const SizedBox(
                                width: _cell, height: _cell + _gap);
                          }
                          final count = fmt.i(cell['count']);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: _gap),
                            child: Tooltip(
                              message:
                                  '${fmt.shortDate(cell['date'])} · ${fmt.plural(count, 'thing')}',
                              child: Container(
                                width: _cell,
                                height: _cell,
                                decoration: BoxDecoration(
                                  color: _shade(count),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          );
                        }),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text('less', style: T.monoSmall),
            const SizedBox(width: 5),
            for (final n in [0, 1, 2, 3, 5])
              Padding(
                padding: const EdgeInsets.only(right: 2),
                child: Container(
                  width: _cell,
                  height: _cell,
                  decoration: BoxDecoration(
                    color: _shade(n),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            const SizedBox(width: 3),
            Text('more', style: T.monoSmall),
          ],
        ),
      ],
    );
  }
}


/// BI26121219: share of due habits kept on each of the last [days] days, oldest first (a day with nothing due is 0).
List<double> _keptPerDay(_Model m, int days) => [
      for (var i = days - 1; i >= 0; i--)
        () {
          final d = m.today.subtract(Duration(days: i));
          final due = [for (final h in m.active) if (dueOn(h, d)) h];
          if (due.isEmpty) return 0.0;
          return due.where((h) => m.kept(h, d)).length / due.length * 100;
        }(),
    ];

/// BI26121219: share of due days kept per weekday (Monday first) over the last [days] days.
List<double> _keptByWeekday(_Model m, {int days = 84}) {
  final due = List<int>.filled(7, 0), kept = List<int>.filled(7, 0);
  for (var i = 0; i < days; i++) {
    final d = m.today.subtract(Duration(days: i));
    for (final h in m.active) {
      if (!dueOn(h, d)) continue;
      due[d.weekday - 1]++;
      if (m.kept(h, d)) kept[d.weekday - 1]++;
    }
  }
  return [for (var w = 0; w < 7; w++) due[w] == 0 ? 0.0 : kept[w] / due[w] * 100];
}

/// BI26121605: the overview's one Wellbeing graph: every line, the Average in front, no key. A tap on the graph opens
/// Insights; Yesterday and Today open that day's card.
class _MoodBlock extends StatelessWidget {
  const _MoodBlock({required this.onOpen});
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final snap = AppScope.of(context).store.moodMetrics;
    snap.ensureFresh();
    return ListenableBuilder(
      listenable: snap,
      builder: (context, _) => MindChart(
        key: const Key('rhythm-mind'),
        keyPrefix: 'mood',
        rows: withSleep(fmt.lm(fmt.m(snap.value)['days']), {for (final e in HabitCenter.instance.evidence.entries) e.key: e.value.sleepMin}),
        compact: true,
        showCards: false,
        unavailable: !snap.hasData,
        onOpen: onOpen,
        onDay: (d, r) => openMindDayOn(context, d, r),
      ),
    );
  }
}

/// A day as "Mon 14", short enough for a stat label.
String _short(Map<String, dynamic> r) {
  final d = DateTime.tryParse(fmt.s(r['date']));
  return d == null ? fmt.s(r['date']) : '${const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d.weekday - 1]} ${d.day}';
}


/// BI26121216: one Rhythm day as timeline entries.
List<ActivityEntry> _rhythmDayEntries(_Model m, DateTime d) {
  final due = [for (final h in m.active) if (dueOn(h, d)) h];
  final kept = [for (final h in due) if (m.kept(h, d)) h];
  final e = m.ev(d);
  return [
    if (due.isNotEmpty)
      ActivityEntry(
        day: d,
        kind: 'habit',
        title: '${kept.length} of ${due.length} habits kept',
        detail: kept.isEmpty ? null : kept.map((h) => fmt.s(h['title'])).join(' · '),
        color: kept.length == due.length ? C.greenBright : (kept.isEmpty ? C.red : C.amber),
        icon: kept.length == due.length ? Icons.check_circle_rounded : Icons.radio_button_checked_rounded,
      ),
    if (e.sleepMin != null)
      ActivityEntry(day: d, kind: 'sleep', title: 'Slept', detail: e.wakeMin == null ? null : 'up ${hm(e.wakeMin!)}', duration: Duration(minutes: e.sleepMin!)),
    if (e.studySecs >= 60) ActivityEntry(day: d, kind: 'study', title: 'Read', duration: Duration(seconds: e.studySecs)),
    if (e.focusSecs >= 60) ActivityEntry(day: d, kind: 'focus', title: 'Focused', duration: Duration(seconds: e.focusSecs)),
    if (e.steps != null) ActivityEntry(day: d, kind: 'steps', title: '${e.steps} steps'),
  ];
}

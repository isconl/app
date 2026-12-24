/// BI26122355 (Sconl, 23 Dec 2026: "I need a better more fleshed out interface, controls, system, analytics for all
/// engagements, architect and build all views up in detail"). One engagement, in six views: Overview (what needs him,
/// the figures), Outreach, Work, People, Files and Record. Everything is drawn from copies kept on the phone (circle,
/// slate, the career registry, tide, the timer), so it opens with no connection; hold's files need one the first time.
/// Controls: log a touch with anyone on it (kept and sent later when offline), run the timer for it, open and answer
/// its rows, share a file for a day, and copy a short brief with numbers only.
/// Nothing here names a person or a deal: the facts come from his own data, never from this public repo.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../../app_scope.dart';
import '../../data/hold_data.dart';
import '../../data/store.dart' show Snapshot;
import '../../services/activity_timer.dart';
import '../../services/circle_depth.dart';
import '../../services/engagement_stats.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../shell.dart' show SecondaryScreen;
import '../widgets/activity_timer_card.dart';
import '../widgets/centered_card.dart';
import '../widgets/common.dart';
import '../widgets/dashboard/space_dashboard.dart';
import '../widgets/privacy_veil.dart';
import '../widgets/sub_tabs.dart';
import 'circle.dart' show CircleView;
import 'docket_across.dart' show DocketPerson, docketPeople, lastContactWords;
import 'docket_engagement.dart';
import 'engagement_analytics.dart';
import 'hold_space.dart' show openHoldEntry;
import 'tide/tide_home.dart' show ChartSeries, TideLineChart, openTidePerson;

const engagementTabLabels = ['Overview', 'Outreach', 'Work', 'People', 'Files', 'Record'];

/// tide's overview for thirty days: the same copy the QTide space and Home keep.
Snapshot tideOverviewOf(BuildContext context) => AppScope.of(context).store.of('tideOverview30', '/api/tide/t/overview?days=30');

/// Hours logged for an engagement in the last seven days, from the phone's timer.
Duration engagementHours(ActivityTimer t, DocketEngagement e) => t.week()[e.key] ?? Duration.zero;

class EngagementView extends StatefulWidget {
  const EngagementView({super.key, required this.engagement, this.holdApi, this.initial = EngagementTab.overview});
  final DocketEngagement engagement;
  final HoldApi? holdApi;
  final EngagementTab initial;

  @override
  State<EngagementView> createState() => _EngagementViewState();
}

class _EngagementViewState extends State<EngagementView> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: engagementTabLabels.length, vsync: this, initialIndex: widget.initial.index);
  HoldApi? _hold;
  List<HoldEntry>? _files;
  String? _filesError;
  Snapshot? _work, _registry, _tide;
  ActivityTimer? _timer;

  DocketEngagement get _e => widget.engagement;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hold != null) return;
    final app = AppScope.of(context);
    _hold = widget.holdApi ?? HttpHoldApi(app.api);
    _work = _e.work(app.store);
    _registry = _e.registry(app.store);
    _tide = _e.inTide ? tideOverviewOf(context) : null;
    _timer = ActivityTimerCard.of(context)..load();
    for (final s in [_work, _registry, _tide, app.store.circle]) {
      s?.hydrate().then((_) => s.ensureFresh(maxAge: const Duration(minutes: 5)));
    }
    _loadFiles();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _loadFiles() async {
    try {
      final hits = await _hold!.search(_e.key, limit: 60);
      final files = hits.where((e) => !e.isFolder && !e.trashed).toList()
        ..sort((a, b) => (b.modified ?? DateTime(0)).compareTo(a.modified ?? DateTime(0)));
      if (mounted) {
        setState(() {
          _files = files;
          _filesError = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _filesError = e is HoldException ? e.message : 'hold could not be reached');
    }
  }

  Future<void> _refresh() async {
    final store = AppScope.of(context).store;
    await Future.wait([store.circle.refresh(), for (final s in [_work, _registry, _tide]) if (s != null) s.refresh()]);
    await _loadFiles();
  }

  void _go(EngagementTab t) => _tabs.animateTo(t.index);

  Future<void> _toggleTimer() async {
    final t = _timer!;
    if (t.running?.engagement == _e.key) {
      await t.stop();
    } else {
      await t.start(label: _e.name, work: true, engagement: _e.key);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    return ListenableBuilder(
      listenable: Listenable.merge([store.circle, store.state, _timer, ?_work, ?_registry, ?_tide]),
      builder: (context, _) {
        final now = DateTime.now();
        final rows = openRows(_work?.value);
        final reg = fmt.m(_registry?.value);
        final people = docketPeople(_e, store.circle.value, now);
        final digest = EngagementDigest.from(_e.key, circle: store.circle.value, state: store.state.value, now: now);
        final money = EngagementMoney.from(fmt.lm(reg['receivables']));
        final work = WorkCount.from(rows.map(rowState));
        final cover = ContactCover.from(people.map((p) => p.lastTouch), now);
        final outreach = _tide == null ? null : OutreachStats.from(_tide!.value);
        final hours = engagementHours(_timer!, _e);
        final running = _timer!.running?.engagement == _e.key;
        Widget page(List<Widget> children, {Key? key}) => RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(key: key, padding: const EdgeInsets.fromLTRB(14, 4, 14, 96), children: children),
            );
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
            child: Row(children: [
              Expanded(child: Text(_e.role.isEmpty ? _e.name : _e.role, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text3))),
              TextButton.icon(
                key: const Key('engagement-timer'),
                onPressed: _toggleTimer,
                icon: Icon(running ? Icons.stop_circle_outlined : Icons.play_circle_outline_rounded, size: 18, color: running ? C.amber : C.greenBright),
                label: Text(running ? 'Stop timer' : 'Start timer'),
              ),
              IconButton(
                key: const Key('engagement-brief'),
                tooltip: 'Copy a short brief, numbers only',
                icon: const Icon(Icons.content_copy_rounded, size: 18, color: C.text2),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(
                      text: engagementBrief(_e.name, work: work, cover: cover, outreach: outreach, hours: hours == Duration.zero ? '' : hoursWords(hours), now: now)));
                  if (context.mounted) toast(context, 'Brief copied');
                },
              ),
            ]),
          ),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: subTabBar(keyPrefix: 'engagement', labels: engagementTabLabels, controller: _tabs, scrollable: true)),
          const SizedBox(height: Sz.gap),
          Expanded(
            child: TabBarView(controller: _tabs, children: [
              page(key: const Key('engagement-overview'), [
                _Overview(
                  engagement: _e,
                  money: money,
                  work: work,
                  cover: cover,
                  outreach: outreach,
                  digest: digest,
                  hours: hours,
                  files: _files?.length,
                  onGo: _go,
                ),
              ]),
              if (outreach != null) page([OutreachPanel(outreach)]) else _e.inTide ? page([_OutreachWait(_tide!)]) : EngagementAnalyticsView(engagement: _e.key, title: _e.name),
              page([_WorkPanel(engagement: _e, rows: _work?.value == null ? null : rows, error: _work?.error, digest: digest, now: now)]),
              page([_PeoplePanel(engagement: _e, people: people, registry: fmt.lm(reg['people']), raw: fmt.lm(fmt.m(store.circle.value)['people']), now: now)]),
              page([_FilesPanel(engagement: _e, files: _files, error: _filesError, api: _hold!)]),
              page([_RecordPanel(engagement: _e, registry: reg, money: money, known: _registry != null)]),
            ]),
          ),
        ]);
      },
    );
  }
}

// ---------------------------------------------------------------- Overview

class _Overview extends StatelessWidget {
  const _Overview({
    required this.engagement, required this.money, required this.work, required this.cover, required this.outreach,
    required this.digest, required this.hours, required this.files, required this.onGo,
  });
  final DocketEngagement engagement;
  final EngagementMoney money;
  final WorkCount work;
  final ContactCover cover;
  final OutreachStats? outreach;
  final EngagementDigest digest;
  final Duration hours;
  final int? files;
  final void Function(EngagementTab) onGo;

  @override
  Widget build(BuildContext context) {
    final o = outreach;
    final needs = attentionFor(money: money, work: work, overduePeople: digest.overdue.length, cover: cover, outreach: o);
    return SpaceDashboard(
      key: const Key('engagement-dashboard'),
      hero: DashHero(
        main: DashStat(label: 'Open work', value: work.total.toDouble(), icon: Icons.view_kanban_rounded, sub: '${work.moving} in progress', onTap: () => onGo(EngagementTab.work)),
        second: DashStat(label: 'wait on you', value: work.mine.toDouble(), icon: Icons.front_hand_rounded, color: work.mine > 0 ? C.amber : C.text2),
      ),
      side: [
        DashStat(
          label: 'People', value: cover.total.toDouble(), icon: Icons.groups_rounded, color: C.cyan,
          sub: cover.warm == null ? 'none tagged yet' : '${cover.warm}% in touch, 30 days', onTap: () => onGo(EngagementTab.people),
        ),
        DashStat(label: 'Hours, 7 days', value: hours.inMinutes.toDouble(), format: dashMins, icon: Icons.timer_outlined, color: C.violet, sub: hours == Duration.zero ? 'start the timer above' : null),
      ],
      tri: [
        DashStat(label: 'to follow up', value: digest.overdue.length.toDouble(), color: digest.overdue.isEmpty ? C.text2 : C.amber, onTap: () => onGo(EngagementTab.people)),
        if (o != null)
          DashStat(label: 'replies, 30 d', value: o.replies.toDouble(), color: C.greenBright, onTap: () => onGo(EngagementTab.outreach))
        else
          DashStat(label: 'due this week', value: digest.thisWeek.length.toDouble(), color: C.text, onTap: () => onGo(EngagementTab.people)),
        DashStat(label: 'files', value: (files ?? 0).toDouble(), color: C.text, onTap: () => onGo(EngagementTab.files)),
      ],
      blocks: [
        if (needs.isNotEmpty)
          DashBlock(
            section: 'Needs you',
            lead: true,
            title: needs.length == 1 ? 'One thing' : '${needs.length} things, most urgent first',
            accent: C.amber,
            child: Column(children: [
              for (final (i, a) in needs.indexed)
                AttentionLine(
                  key: Key('attention-$i-${a.tab.name}'),
                  title: a.text,
                  sub: a.why,
                  color: a.urgent ? C.amber : C.text3,
                  onTap: () => onGo(a.tab),
                ),
            ]),
          ),
        DashBlock(
          section: 'Work',
          title: 'Where it stands',
          accent: C.greenBright,
          onTap: () => onGo(EngagementTab.work),
          child: DashBreakdown(
            items: {'Waits on you': work.mine, 'In progress': work.moving, 'Ready': work.ready, 'Blocked': work.blocked},
          ),
        ),
        if (o != null)
          DashBlock(
            section: 'Outreach',
            title: 'Sent and replies, 30 days',
            caption: o.replyRate == null ? null : '${o.replyRate}% wrote back',
            accent: C.cyan,
            onTap: () => onGo(EngagementTab.outreach),
            child: _OutreachChart(o, height: 130),
          ),
        DashBlock(
          section: 'People',
          title: 'When you were last in touch',
          accent: C.cyan,
          onTap: () => onGo(EngagementTab.people),
          child: DashBreakdown(items: {'This week': cover.week, 'This month': cover.month, 'Longer ago': cover.older, 'Not logged': cover.never}),
        ),
        if (money.known)
          DashBlock(section: 'Money', title: 'Fees', accent: C.amber, onTap: () => onGo(EngagementTab.record), child: _MoneyBar(money)),
      ],
    );
  }
}

/// One tappable line with a colour mark.
class AttentionLine extends StatelessWidget {
  const AttentionLine({super.key, required this.title, required this.sub, required this.color, this.onTap});
  final String title, sub;
  final Color color;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            Container(width: 3, height: 30, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: T.w600(T.body2).copyWith(color: C.text)),
                if (sub.isNotEmpty) Text(sub, style: T.small.copyWith(color: C.text3)),
              ]),
            ),
            if (onTap != null) const Icon(Icons.chevron_right_rounded, size: 18, color: C.text3),
          ]),
        ),
      );
}

class _MoneyBar extends StatelessWidget {
  const _MoneyBar(this.m);
  final EngagementMoney m;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(value: m.share, minHeight: 10, color: C.greenBright, backgroundColor: C.amber.withValues(alpha: 0.35)),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: VeilText('Paid ${fmt.money(m.paid, currency: m.currency)}', style: T.small.copyWith(color: C.greenBright))),
          VeilText(m.owed > 0 ? 'Owed ${fmt.money(m.owed, currency: m.currency)}' : 'Settled', style: T.small.copyWith(color: m.owed > 0 ? C.amber : C.text2)),
        ]),
      ]);
}

// ---------------------------------------------------------------- Outreach

class _OutreachChart extends StatelessWidget {
  const _OutreachChart(this.o, {this.height = 170});
  final OutreachStats o;
  final double height;
  @override
  Widget build(BuildContext context) => o.keys.isEmpty
      ? Text('No messages in range.', style: T.small.copyWith(color: C.text3))
      : SizedBox(
          height: height,
          child: TideLineChart(keys: o.keys, series: [ChartSeries('Sent', o.sentDaily, C.cyan), ChartSeries('Replies', o.repliesDaily, C.greenBright)]),
        );
}

class _OutreachWait extends StatelessWidget {
  const _OutreachWait(this.snap);
  final Snapshot snap;
  @override
  Widget build(BuildContext context) => snap.loading
      ? const Padding(padding: EdgeInsets.all(32), child: Center(child: MiniSpinner()))
      : EmptyState('tide has not answered yet', snap.error == null ? 'Pull down to ask again.' : 'The outreach numbers stay here once it has. Pull down to ask again.', icon: Icons.cloud_off_rounded);
}

String _stepWord(String s) => switch (s) {
      'sourced' => 'On the list',
      'contacted' => 'Contacted',
      'replied' => 'Replied',
      'talked' => 'Talked',
      'interviewed' => 'Interviewed',
      'terms' => 'On terms',
      'joined' => 'Joined',
      _ => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1),
    };

/// tide's outreach in full: the month against the one before, the chart, the funnel with its narrowest step named, and
/// who is waiting.
class OutreachPanel extends StatelessWidget {
  const OutreachPanel(this.o, {super.key});
  final OutreachStats o;

  @override
  Widget build(BuildContext context) {
    final top = o.steps.fold<int>(1, (a, s) => s.$2 > a ? s.$2 : a);
    final narrow = o.narrowest;
    return SpaceDashboard(
      key: const Key('engagement-outreach'),
      layout: DashLayout.banner,
      glance: 'The last 30 days',
      hero: DashHero(
        main: DashStat(label: 'Messages sent', value: o.sent.toDouble(), icon: Icons.send_rounded, color: C.cyan, delta: dashChange(o.sent, o.sentBefore)),
        second: DashStat(label: o.replyRate == null ? 'replies' : 'replies, ${o.replyRate}%', value: o.replies.toDouble(), icon: Icons.reply_rounded),
      ),
      side: [
        DashStat(label: 'Calls and meetings', value: o.talks.toDouble(), icon: Icons.call_rounded, color: C.violet),
        DashStat(label: 'New people this week', value: o.weekSent.toDouble(), icon: Icons.person_add_alt_1_rounded, color: C.cyan, sub: o.weekCap > 0 ? 'of ${o.weekCap}' : null),
      ],
      tri: [
        DashStat(label: 'open deals', value: o.deals.toDouble()),
        DashStat(label: 'follow-ups', value: o.followups.toDouble(), color: C.text),
        DashStat(label: 'late steps', value: o.overdue.toDouble(), color: o.overdue > 0 ? C.amber : C.text2),
      ],
      blocks: [
        if (o.needsMe.isNotEmpty)
          DashBlock(
            section: 'Needs you',
            lead: true,
            title: '${o.needsMe.length} waiting on you',
            accent: C.amber,
            child: Column(children: [
              for (final x in o.needsMe.take(6))
                AttentionLine(
                  title: [fmt.s(x['first']), fmt.s(x['last'])].where((s) => s.isNotEmpty).join(' '),
                  sub: fmt.s(x['what']),
                  color: fmt.s(x['kind']) == 'reply' ? C.amber : C.text3,
                  onTap: fmt.s(x['contact']).isEmpty ? null : () => openTidePerson(context, fmt.s(x['contact'])),
                ),
              if (o.needsMe.length > 6) Padding(padding: const EdgeInsets.only(top: 4), child: Text('and ${o.needsMe.length - 6} more in QTide', style: T.small.copyWith(color: C.text3))),
            ]),
          ),
        DashBlock(section: 'Momentum', title: 'Sent and replies', caption: 'Touch the chart to read a day.', accent: C.cyan, child: _OutreachChart(o)),
        if (o.steps.isNotEmpty)
          DashBlock(
            title: 'The funnel',
            caption: narrow == null ? 'Everyone, with the share that moved on.' : 'Most people stop before "${_stepWord(o.steps[narrow].$1).toLowerCase()}": ${o.conversion(narrow)}% get there.',
            accent: C.greenBright,
            child: Column(children: [
              for (final (i, s) in o.steps.indexed)
                Padding(
                  key: Key('outreach-step-${s.$1}'),
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    SizedBox(width: 92, child: Text(_stepWord(s.$1), maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: i == narrow ? C.amber : C.text2))),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(value: s.$2 / top, minHeight: 10, color: i == narrow ? C.amber : C.greenBright, backgroundColor: C.surface),
                      ),
                    ),
                    SizedBox(width: 48, child: Text('${s.$2}', textAlign: TextAlign.right, style: T.small.copyWith(fontWeight: FontWeight.w600))),
                    SizedBox(width: 42, child: Text(o.conversion(i) == null ? '' : '${o.conversion(i)}%', textAlign: TextAlign.right, style: T.tiny.copyWith(color: C.text3))),
                  ]),
                ),
            ]),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Work

class _WorkPanel extends StatefulWidget {
  const _WorkPanel({required this.engagement, required this.rows, required this.error, required this.digest, required this.now});
  final DocketEngagement engagement;
  final List<Map<String, dynamic>>? rows;
  final String? error;
  final EngagementDigest digest;
  final DateTime now;
  @override
  State<_WorkPanel> createState() => _WorkPanelState();
}

class _WorkPanelState extends State<_WorkPanel> {
  String _state = '';
  int _show = 20;
  static const _order = ['waits on you', 'in progress', 'ready', 'blocked'];

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows;
    if (rows == null) {
      return widget.error == null
          ? const Padding(padding: EdgeInsets.all(32), child: Center(child: MiniSpinner()))
          : const EmptyState('slate has not answered yet', 'The rows stay here once it has. Pull down to ask again.', icon: Icons.cloud_off_rounded);
    }
    int rank(Map<String, dynamic> r) {
      final i = _order.indexOf(rowState(r));
      return i < 0 ? 2 : i;
    }

    final states = {for (final s in _order) s: rows.where((r) => _order[rank(r)] == s).length};
    final list = [for (final r in rows) if (_state.isEmpty || _order[rank(r)] == _state) r];
    final sorted = [for (var k = 0; k < _order.length; k++) ...list.where((r) => rank(r) == k)];
    final tasks = widget.digest.tasks;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 6, runSpacing: 6, children: [
        Pill('All ${rows.length}', key: const Key('work-all'), selected: _state.isEmpty, onTap: () => setState(() => _state = '')),
        for (final s in _order)
          if (states[s]! > 0)
            Pill('${s[0].toUpperCase()}${s.substring(1)} ${states[s]}', key: Key('work-$s'), selected: _state == s, onTap: () => setState(() => _state = _state == s ? '' : s)),
      ]),
      const SizedBox(height: 10),
      Panel(
        child: sorted.isEmpty
            ? Text('No open slate row for ${widget.engagement.name}.', style: T.small.copyWith(color: C.text3))
            : Material(
                type: MaterialType.transparency,
                child: Column(children: [
                  for (final r in sorted.take(_show)) SlateRowTile(r),
                  if (sorted.length > _show) TextButton(onPressed: () => setState(() => _show += 40), child: Text('Show ${sorted.length - _show} more')),
                ]),
              ),
      ),
      if (tasks.isNotEmpty) ...[
        const SectionLabel('Tasks and reminders'),
        Panel(
          child: Column(children: [
            for (final t in tasks)
              AttentionLine(title: fmt.s(t['TITLE']), sub: dueWords(taskDueIn(t, widget.now)), color: (taskDueIn(t, widget.now) ?? 1) < 0 ? C.amber : C.text3),
          ]),
        ),
      ],
    ]);
  }
}

// ---------------------------------------------------------------- People

class _PeoplePanel extends StatefulWidget {
  const _PeoplePanel({required this.engagement, required this.people, required this.registry, required this.raw, required this.now});
  final DocketEngagement engagement;
  final List<DocketPerson> people;
  final List<Map<String, dynamic>> registry, raw;
  final DateTime now;
  @override
  State<_PeoplePanel> createState() => _PeoplePanelState();
}

class _PeoplePanelState extends State<_PeoplePanel> {
  String _q = '';
  String _only = '';

  void _open(DocketPerson p) => Navigator.push(
      context,
      MaterialPageRoute<void>(
          builder: (_) => SecondaryScreen(title: 'Circle', child: SingleChildScrollView(padding: const EdgeInsets.all(14), child: CircleView(ring: p.ring)))));

  Future<void> _log(DocketPerson p) async {
    final id = widget.raw.where((r) => (fmt.s(r['NAME']).isNotEmpty ? fmt.s(r['NAME']) : fmt.s(r['ID'])) == p.name).map((r) => fmt.s(r['ID'])).firstOrNull ?? '';
    if (id.isEmpty) return toast(context, 'This person has no record to write to.');
    await logTouchSheet(context, personId: id, name: p.name);
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.people;
    if (all.isEmpty && widget.registry.isEmpty) {
      return EmptyState('Nobody is tagged ${widget.engagement.name} yet', 'Tag people in Circle and they gather here.', icon: Icons.groups_outlined);
    }
    bool quiet(DocketPerson p) => p.lastTouch == null || widget.now.difference(p.lastTouch!).inDays > 30;
    bool due(DocketPerson p) => (p.dueIn ?? 1) <= 0;
    final q = _q.toLowerCase();
    final list = [
      for (final p in all)
        if ((_only != 'due' || due(p)) && (_only != 'quiet' || quiet(p)) && (q.isEmpty || '${p.name} ${p.role} ${p.org ?? ''}'.toLowerCase().contains(q))) p,
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (all.length > 8)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
            key: const Key('people-search'),
            onChanged: (v) => setState(() => _q = v.trim()),
            decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search_rounded, size: 18), hintText: 'Name, role or company'),
          ),
        ),
      Wrap(spacing: 6, runSpacing: 6, children: [
        Pill('All ${all.length}', selected: _only.isEmpty, onTap: () => setState(() => _only = '')),
        Pill('To follow up ${all.where(due).length}', key: const Key('people-due'), selected: _only == 'due', onTap: () => setState(() => _only = _only == 'due' ? '' : 'due')),
        Pill('Quiet 30 days ${all.where(quiet).length}', key: const Key('people-quiet'), selected: _only == 'quiet', onTap: () => setState(() => _only = _only == 'quiet' ? '' : 'quiet')),
      ]),
      const SizedBox(height: 10),
      Panel(
        child: list.isEmpty
            ? Text('Nobody here.', style: T.small.copyWith(color: C.text3))
            : Material(
                type: MaterialType.transparency,
                child: Column(children: [
                  for (final p in list)
                    ListTile(
                      key: Key('engagement-person-${p.name}'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(p.name, style: T.body2.copyWith(color: C.text)),
                      subtitle: Text(
                        [if (p.role.isNotEmpty) p.role, if (p.org != null && !p.role.contains(p.org!)) p.org!, lastContactWords(p.lastTouch, widget.now), if (due(p)) dueWords(p.dueIn)].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: T.small.copyWith(color: due(p) ? C.amber : C.text3),
                      ),
                      trailing: IconButton(
                        tooltip: 'Log a touch',
                        icon: const Icon(Icons.edit_note_rounded, size: 20, color: C.text2),
                        onPressed: () => _log(p),
                      ),
                      onTap: () => _open(p),
                    ),
                ]),
              ),
      ),
      if (widget.registry.isNotEmpty) ...[
        SectionLabel('Key people (${widget.registry.length})'),
        Panel(child: Column(children: [for (final p in widget.registry) KvRow(fmt.s(p['role']).isEmpty ? 'On record' : fmt.s(p['role']), fmt.s(p['name']))])),
      ],
    ]);
  }
}

const touchChannels = ['whatsapp', 'call', 'meeting', 'email', 'linkedin'];

/// Log a touch: how, and one line. Saved to circle at once, or kept and sent when the phone is back online.
Future<void> logTouchSheet(BuildContext context, {required String personId, required String name}) async {
  final line = TextEditingController();
  var channel = touchChannels.first;
  final ok = await showCenteredCard<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.bgRaised,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('A touch with $name', style: T.title),
            const SizedBox(height: 12),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final c in touchChannels) ChoiceChip(key: Key('touch-$c'), label: Text(c == 'whatsapp' ? 'WhatsApp' : c == 'linkedin' ? 'LinkedIn' : '${c[0].toUpperCase()}${c.substring(1)}'), selected: channel == c, onSelected: (_) => set(() => channel = c)),
            ]),
            const SizedBox(height: 10),
            TextField(key: const Key('touch-line'), controller: line, maxLength: 200, maxLines: 2, minLines: 1, decoration: const InputDecoration(labelText: 'What moved, in one line')),
            const SizedBox(height: 6),
            FilledButton(key: const Key('touch-save'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ]),
        ),
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  final app = AppScope.of(context);
  try {
    await HubCircleDepthApi(app.api).logSent(personId, channel: channel, summary: line.text.trim().isEmpty ? channel : line.text.trim());
    // The phone shows it now; the next sync brings circle's own record.
    await app.store.circle.patchLocal((v) {
      final m = Map<String, dynamic>.from(fmt.m(v));
      m['people'] = [
        for (final p in fmt.lm(m['people'])) fmt.s(p['ID']) == personId ? ({...p, 'lastTouch': DateTime.now().toIso8601String()}..remove('dueIn')) : p,
      ];
      return m;
    });
    if (context.mounted) toast(context, app.sync.online ? 'Saved to circle' : 'Kept on the phone; it reaches circle when back online');
  } catch (e) {
    if (context.mounted) toast(context, 'Could not save: $e');
  }
}

// ---------------------------------------------------------------- Files

class _FilesPanel extends StatefulWidget {
  const _FilesPanel({required this.engagement, required this.files, required this.error, required this.api});
  final DocketEngagement engagement;
  final List<HoldEntry>? files;
  final String? error;
  final HoldApi api;
  @override
  State<_FilesPanel> createState() => _FilesPanelState();
}

class _FilesPanelState extends State<_FilesPanel> {
  String _kind = '';
  static const _words = {'pdf': 'PDF', 'image': 'Images', 'audio': 'Audio', 'video': 'Video', 'text': 'Text', 'office': 'Office', 'other': 'Other'};
  static const _icons = {
    'pdf': Icons.picture_as_pdf_rounded, 'image': Icons.image_outlined, 'audio': Icons.graphic_eq_rounded,
    'video': Icons.movie_outlined, 'office': Icons.table_chart_outlined, 'text': Icons.notes_rounded,
  };

  Future<void> _share(HoldEntry e) async {
    try {
      final s = await widget.api.share(e.path);
      await Clipboard.setData(ClipboardData(text: s.url));
      if (mounted) toast(context, 'Link copied, expires ${fmt.fullDate(s.expires)}');
    } on HoldException catch (x) {
      if (mounted) toast(context, x.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final files = widget.files;
    if (files == null) {
      return widget.error == null
          ? const Padding(padding: EdgeInsets.all(32), child: Center(child: MiniSpinner()))
          : EmptyState('hold has not answered yet', '${widget.error}. Pull down to ask again.', icon: Icons.cloud_off_rounded);
    }
    if (files.isEmpty) return EmptyState('No files yet', 'Files in hold with ${widget.engagement.name} in the name gather here.', icon: Icons.folder_open_rounded);
    final kinds = {for (final f in files) f.kind};
    final list = [for (final f in files) if (_kind.isEmpty || f.kind == _kind) f];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (kinds.length > 1)
        Wrap(spacing: 6, runSpacing: 6, children: [
          Pill('All ${files.length}', selected: _kind.isEmpty, onTap: () => setState(() => _kind = '')),
          for (final k in _words.keys)
            if (kinds.contains(k)) Pill('${_words[k]} ${files.where((f) => f.kind == k).length}', key: Key('files-$k'), selected: _kind == k, onTap: () => setState(() => _kind = _kind == k ? '' : k)),
        ]),
      const SizedBox(height: 10),
      Panel(
        child: Material(
          type: MaterialType.transparency,
          child: Column(children: [
            for (final f in list)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(_icons[f.kind] ?? Icons.insert_drive_file_rounded, color: f.kind == 'pdf' ? C.amber : C.text3, size: 20),
                title: Text(f.name, style: T.body2.copyWith(color: C.text), maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text([if (f.modified != null) fmt.fullDate(f.modified!), fmt.bytesLabel(f.size)].join(' · '), style: T.small.copyWith(color: C.text3)),
                trailing: IconButton(tooltip: 'Share link (24 h)', icon: const Icon(Icons.ios_share_rounded, size: 18, color: C.text2), onPressed: () => _share(f)),
                onTap: () => openHoldEntry(context, widget.api, f),
              ),
          ]),
        ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- Record

class _RecordPanel extends StatelessWidget {
  const _RecordPanel({required this.engagement, required this.registry, required this.money, required this.known});
  final DocketEngagement engagement;
  final Map<String, dynamic> registry;
  final EngagementMoney money;
  final bool known;

  @override
  Widget build(BuildContext context) {
    final rec = fmt.lm(registry['receivables']), decisions = fmt.lm(registry['decisions']), risks = fmt.lm(registry['risks']);
    final doctrine = fmt.m(registry['doctrine']);
    final always = fmt.l(doctrine['always']), never = fmt.l(doctrine['never']);
    if (rec.isEmpty && decisions.isEmpty && risks.isEmpty && always.isEmpty && never.isEmpty) {
      return EmptyState('Nothing on record yet', known ? 'Fees, decisions and risks show here as the career record gains them.' : '${engagement.name} is not in the career record yet, so there are no fees, decisions or risks to show.', icon: Icons.receipt_long_outlined);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (rec.isNotEmpty) ...[
        SectionLabel('Fees · ${receivablesOutstanding(rec)}'),
        Veiled(child: Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_MoneyBar(money), const SizedBox(height: 10), ReceivablesTable(rows: rec)]))),
      ],
      if (decisions.isNotEmpty) ...[
        SectionLabel('Decisions (${decisions.length})'),
        Panel(child: Column(children: [for (final x in decisions) AttentionLine(title: fmt.s(x['title']), sub: [fmt.s(x['status']), fmt.s(x['date'])].where((s) => s.isNotEmpty).join(' · '), color: C.cyan)])),
      ],
      if (risks.isNotEmpty) ...[
        SectionLabel('Risks (${risks.length})'),
        Panel(child: Column(children: [for (final x in risks) AttentionLine(title: fmt.s(x['title']), sub: [fmt.s(x['severity']), fmt.s(x['status'])].where((s) => s.isNotEmpty).join(' · '), color: C.amber)])),
      ],
      if (always.isNotEmpty || never.isNotEmpty) ...[
        const SectionLabel('How you work here'),
        Panel(
          child: Column(children: [
            for (final a in always) AttentionLine(title: '$a', sub: 'always', color: C.greenBright),
            for (final n in never) AttentionLine(title: '$n', sub: 'never', color: C.red),
          ]),
        ),
      ],
    ]);
  }
}

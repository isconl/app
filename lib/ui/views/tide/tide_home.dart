/// BI26122184 (Sconl, 21 Dec 2026): tide in the app, the first step to mobile-ready products.
///
/// BI26122186 (Sconl, 21 Dec 2026): "instead of the top tabs... let us have it using the rail, with overview and
/// activity as the first and last... the other three should corelate with three of tide's main functions". The rail is
/// Overview, People, Pipeline, This week, Activity; Leaflet opens from its card on Overview. Every figure is tide's own, read through
/// hub's relay to tide's MCP (`/api/tide/t/<tool>`, hub 0.5.164); the app computes nothing but the "Do next" lines,
/// which restate tide's own counts. Writes (a logged conversation, a stage) go through the same relay and are on
/// tide.qprow.com the moment they land. Colours are sail's brand registry entry for tide (ui/brands/brands.json).
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app_scope.dart';
import '../../../data/store.dart';
import '../../../theme.dart';
import '../../../util/fmt.dart' as fmt;
import '../../brand.dart';
import '../../widgets/centered_card.dart';
import '../../widgets/common.dart';
import '../../widgets/dashboard/space_dashboard.dart';
import '../../widgets/space_header.dart';
import 'package:kit_apps/kit_apps.dart' show tideAccent, tideHi, tideLo, tideOn;

part 'tide_live.dart';
part 'tide_approvals.dart';

/// tide's brand, from sail's registry (dark theme): accent, accent 2, deep, and the gradient between them.
class TideC {
  static const accent = tideAccent;
  static const accent2 = tideHi;
  static const deep = tideLo;
  static const on = tideOn;
  static const grad = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [accent2, accent, deep], stops: [0, 0.52, 1]);
  static Color tint([double a = 0.14]) => accent.withValues(alpha: a);
}

const tideStages = ['identified', 'contacted', 'replied', 'call', 'interview', 'proposal', 'won', 'lost'];
const tideKinds = ['linkedin', 'whatsapp', 'email', 'call', 'meeting', 'interview', 'note'];

String _label(String k) => k.isEmpty ? '' : k[0].toUpperCase() + k.substring(1);
String _name(Map<String, dynamic> p) => [fmt.s(p['first']), fmt.s(p['last'])].where((x) => x.isNotEmpty).join(' ');
String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
}

void _openWeb([String hash = '/overview']) =>
    launchUrl(Uri.parse('https://tide.qprow.com/app#$hash'), mode: LaunchMode.inAppBrowserView);

/// The Tide destination, on the rail.
class TideHome extends StatefulWidget {
  const TideHome({super.key});
  @override
  State<TideHome> createState() => _TideHomeState();
}

class _TideHomeState extends State<TideHome> {
  final _tabs = SpaceTabController();

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SpaceView(
        key: const Key('tide-home'),
        space: 'tide',
        searchHint: 'Search people',
        onSearch: (ctx) => _push(ctx, 'People', const TidePeople(autofocus: true)),
        controller: _tabs,
        tabs: [
          SpaceTab(
            'Overview',
            TideOverview(onOpen: _tabs.select),
            actions: [SpaceSquircle(icon: Icons.open_in_new_rounded, tip: 'Open tide on the web', onTap: () => _openWeb())],
          ),
          const SpaceTab('People', TidePeople()),
          const SpaceTab('Pipeline', TidePipeline()),
          const SpaceTab('This week', TideThisWeek()),
          const SpaceTab('Activity', TideActivity()),
        ],
      );
}

/// A tide screen of its own, in tide's colours.
void _push(BuildContext context, String title, Widget body) => Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (ctx) => Theme(
        data: brandTheme(ctx, Brand.tide),
        child: Scaffold(
          backgroundColor: C.bg,
          appBar: AppBar(backgroundColor: C.bg, foregroundColor: C.text, title: Text(title, style: T.w600(T.title))),
          body: body,
        ),
      ),
    ));

Snapshot _overview(BuildContext context, int days) =>
    AppScope.of(context).store.of('tideOverview$days', '/api/tide/t/overview?days=$days');

/// A snapshot-backed body: spinner on first load, an honest line when tide cannot be reached, pull to refresh.
class _SnapBody extends StatelessWidget {
  const _SnapBody({super.key, required this.snap, required this.builder});
  final Snapshot snap;
  final Widget Function(Map<String, dynamic> d) builder;
  static const empty = 'tide could not be reached. Pull to try again.';

  @override
  Widget build(BuildContext context) {
    snap.ensureFresh(maxAge: const Duration(minutes: 5), retryAfter: const Duration(seconds: 30));
    return ListenableBuilder(
      listenable: snap,
      builder: (context, _) {
        final d = fmt.m(snap.value);
        return RefreshIndicator(
          color: TideC.accent,
          onRefresh: () => snap.refresh(),
          child: d.isEmpty
              ? ListView(padding: const EdgeInsets.all(24), children: [
                  if (snap.loading)
                    const Center(child: Padding(padding: EdgeInsets.all(24), child: MiniSpinner()))
                  else
                    Panel(child: Text(snap.error != null ? empty : 'Nothing from tide yet.', style: T.small.copyWith(color: C.text3))),
                ])
              : builder(d),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- Overview

class TideOverview extends StatefulWidget {
  const TideOverview({super.key, this.onOpen});

  /// Opens one of the rail's destinations (1 People, 2 Pipeline, 3 This week, 4 Activity).
  final void Function(int tab)? onOpen;
  @override
  State<TideOverview> createState() => _TideOverviewState();
}

class _TideOverviewState extends State<TideOverview> {
  int _days = 30;

  @override
  Widget build(BuildContext context) {
    return _SnapBody(
      snap: _overview(context, _days),
      builder: (d) {
        final k = fmt.m(d['kpi']);
        final daily = fmt.m(d['daily']);
        final keys = [for (final x in fmt.l(d['keys'])) '$x'];
        List<double> ser(String n) => [for (final v in fmt.l(daily[n])) fmt.d(v)];
        final steps = doNext(k, fmt.lm(d['due']).length);
        DashStat stat(String label, String key, {String? before, IconData? icon, Color color = TideC.accent, int? tab, String? sub}) => DashStat(
              label: label,
              value: fmt.d(k[key]),
              icon: icon,
              color: color,
              delta: before == null ? null : tideDelta(fmt.i(k[key]), fmt.i(k[before])),
              sub: sub,
              onTap: tab == null ? null : () => widget.onOpen?.call(tab),
            );
        return ListView(
          key: const Key('tide-overview'),
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 96),
          children: [
            SpaceDashboard(
              layout: DashLayout.banner,
              key: const Key('tide-dashboard'),
              top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text('The last $_days days', style: T.small.copyWith(color: C.text3))),
                  for (final n in const [7, 30, 90])
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: ChoiceChip(
                        key: Key('tide-range-$n'),
                        label: Text('${n}d'),
                        selected: _days == n,
                        selectedColor: TideC.tint(0.22),
                        labelStyle: T.tiny.copyWith(color: _days == n ? TideC.accent : C.text2),
                        side: BorderSide(color: _days == n ? TideC.tint(0.5) : C.border),
                        onSelected: (_) => setState(() => _days = n),
                      ),
                    ),
                ]),
                const _ApprovalsCard(),
                if (steps.isNotEmpty) ...[const SizedBox(height: 10), _DoNext(steps)],
              ]),
              hero: DashHero(
                main: stat('Messages sent', 'sent', before: 'sent_before', icon: Icons.send_rounded, tab: 4),
                second: stat('replies', 'replies', icon: Icons.reply_rounded, color: TideC.accent2),
              ),
              side: [
                stat('Calls and meetings', 'talks', icon: Icons.call_rounded, color: TideC.accent2, tab: 4),
                stat('People added', 'added', before: 'added_before', icon: Icons.person_add_alt_1_rounded, tab: 1),
              ],
              tri: [
                stat('open deals', 'open_deals', tab: 2),
                stat('follow-ups', 'followups', color: TideC.accent2, tab: 3),
                stat('overdue', 'overdue', color: fmt.i(k['overdue']) > 0 ? C.amber : C.text2, tab: 3),
              ],
              blocks: [
                if (fmt.lm(d['needs_me']).isNotEmpty)
                  DashBlock(
                    section: 'Needs you',
                    lead: true,
                    title: '${fmt.lm(d['needs_me']).length} waiting on you',
                    caption: 'Most urgent first. Tap one to open the conversation.',
                    accent: C.amber,
                    child: _NeedsYou(fmt.lm(d['needs_me'])),
                  ),
                DashBlock(
                  section: 'Momentum',
                  title: 'Sent and replies',
                  caption: 'Touch the chart to read a day.',
                  accent: TideC.accent,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(
                      height: 170,
                      child: TideLineChart(keys: keys, series: [
                        ChartSeries('Sent', ser('sent'), TideC.accent),
                        ChartSeries('Replies', ser('replies'), TideC.accent2),
                      ]),
                    ),
                    const SizedBox(height: 8),
                    const Row(children: [_Key('Sent', TideC.accent), SizedBox(width: 14), _Key('Replies', TideC.accent2)]),
                  ]),
                ),
                if (fmt.l(d['steps']).isNotEmpty)
                  DashBlock(
                    title: 'The funnel',
                    caption: 'Everyone, from sourced to joined, with the share that moved on from the step before.',
                    accent: TideC.accent2,
                    child: _Funnel([for (final x in fmt.l(d['steps'])) '$x'], fmt.m(d['total'])),
                  ),
                DashBlock(
                  section: 'Campaigns',
                  title: 'Your campaigns',
                  caption: 'Who each one reached, and who replied. Tap to open.',
                  accent: TideC.accent,
                  onTap: () => _push(context, 'Campaigns', const TideCampaigns()),
                  child: Row(children: [
                    for (final c in fmt.lm(d['channels']).take(3)) _Figure('${fmt.i(c['n'])}', 'by ${fmt.s(c['k'])}'),
                    if (fmt.lm(d['channels']).isEmpty) const _Figure('0', 'messages in range'),
                  ]),
                ),
                const DashBlock(
                  section: 'Team',
                  title: 'Weekly winner',
                  caption: 'The last four weeks.',
                  accent: TideC.accent2,
                  child: _WeeklyWinner(),
                ),
                DashBlock(
                  section: 'Leaflet',
                  title: 'Your newsletter',
                  caption: 'Readers and issues. Tap to open.',
                  accent: TideC.accent2,
                  onTap: () => _push(context, 'Leaflet', const TideLeaflet()),
                  child: Row(key: const Key('tide-leaflet-card'), children: [
                    _Figure(fmt.thousands(fmt.i(k['readers'])), 'readers'),
                    _Figure('+${fmt.i(k['readers_new'])}', 'joined, 30 days'),
                    _Figure('${fmt.lm(d['latest_issues']).length}', 'latest issues'),
                  ]),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// The change against the period before, as a fraction; null when there is nothing to compare with.
double? tideDelta(int now, int before) => before <= 0 ? null : (now - before) / before;

class _Figure extends StatelessWidget {
  const _Figure(this.value, this.label);
  final String value, label;
  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: T.w600(T.title).copyWith(color: C.text)),
          Text(label, style: T.tiny.copyWith(color: C.text3)),
        ]),
      );
}

// ---------------------------------------------------------------- This week

/// Who to reach, who to follow up and which next steps fall due: tide's own `this_week` list.
class TideThisWeek extends StatelessWidget {
  const TideThisWeek({super.key});

  @override
  Widget build(BuildContext context) {
    return _SnapBody(
      snap: AppScope.of(context).store.of('tideThisWeek', '/api/tide/t/this_week'),
      builder: (d) {
        final reach = fmt.lm(d['reach']), follow = fmt.lm(d['follow_up']), next = fmt.lm(d['next_steps']);
        final late = next.where((r) => (fmt.daysUntil(r['next_date']) ?? 0) < 0).length;
        return ListView(
          key: const Key('tide-this-week'),
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 96),
          children: [
            _Week(mine: fmt.i(d['sent_this_week']), cap: fmt.i(d['weekly_cap']), overdue: late, followups: follow.length, reach: reach.length),
            const _CalendarWeek(),
            if (next.isNotEmpty) ...[
              const DashSection('Next steps'),
              for (final r in next) _DueTile(r),
            ],
            if (follow.isNotEmpty) ...[
              const DashSection('Follow up'),
              for (final r in follow) _ReachTile(r, line: [fmt.s(r['company']), fmt.s(r['offer_name'])].where((x) => x.isNotEmpty).join(' · ')),
            ],
            if (reach.isNotEmpty) ...[
              const DashSection('Reach out'),
              for (final r in reach)
                _ReachTile(r, line: [fmt.s(r['position']), fmt.s(r['company'])].where((x) => x.isNotEmpty).join(' · '), trailing: fmt.s(r['offer_name'])),
            ],
            if (reach.isEmpty && follow.isEmpty && next.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 24),
                child: EmptyState('The week is clear', 'New people, follow-ups and next steps appear here as they fall due.', icon: Icons.event_available_rounded),
              ),
          ],
        );
      },
    );
  }
}

class _ReachTile extends StatelessWidget {
  const _ReachTile(this.r, {required this.line, this.trailing = ''});
  final Map<String, dynamic> r;
  final String line, trailing;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Panel(
          onTap: () => openTidePerson(context, fmt.s(r['id'])),
          child: Row(children: [
            _Avatar(_name(r)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_name(r), style: T.w600(T.body2)),
                if (line.isNotEmpty) Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text3)),
                if (trailing.isNotEmpty) Text(trailing, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: TideC.accent)),
              ]),
            ),
          ]),
        ),
      );
}

/// The next moves, restated from tide's own counts (the web guide's "Your next moves").
List<(String, String)> doNext(Map<String, dynamic> k, int due) {
  final out = <(String, String)>[];
  final overdue = fmt.i(k['overdue']);
  final left = fmt.i(k['cap']) - fmt.i(k['mine_week']);
  final follow = fmt.i(k['followups']);
  if (overdue > 0) out.add(('Clear $overdue overdue next ${overdue == 1 ? 'step' : 'steps'}', 'Late promises cost replies; each takes a minute.'));
  if (follow > 0) out.add(('Follow up $follow ${follow == 1 ? 'person' : 'people'}', 'A second message doubles the chance of an answer.'));
  if (left > 0) out.add(('Reach $left new ${left == 1 ? 'person' : 'people'} this week', 'The weekly cap keeps the pipeline full without burning the list.'));
  if (out.isEmpty && due > 0) out.add(('Prepare the next $due ${due == 1 ? 'step' : 'steps'}', 'Everything is on time; get ahead of the dates.'));
  return out.take(3).toList();
}

class _DoNext extends StatelessWidget {
  const _DoNext(this.steps);
  final List<(String, String)> steps;
  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('tide-do-next'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Sz.rCard),
        gradient: LinearGradient(colors: [TideC.tint(0.16), TideC.accent2.withValues(alpha: 0.06)]),
        border: Border.all(color: TideC.tint(0.35)),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Do next', style: T.w600(T.body2).copyWith(color: TideC.accent)),
        const SizedBox(height: 8),
        for (final (i, s) in steps.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: const BoxDecoration(shape: BoxShape.circle, gradient: TideC.grad),
                child: Text('${i + 1}', style: T.tiny.copyWith(color: TideC.on, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.$1, style: T.w600(T.small).copyWith(color: C.text)),
                  Text(s.$2, style: T.tiny.copyWith(color: C.text3)),
                ]),
              ),
            ]),
          ),
      ]),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key(this.label, this.color);
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 3, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 6),
        Text(label, style: T.tiny.copyWith(color: C.text2)),
      ]);
}

class _Week extends StatelessWidget {
  const _Week({required this.mine, required this.cap, required this.overdue, required this.followups, required this.reach});
  final int mine, cap, overdue, followups, reach;
  @override
  Widget build(BuildContext context) {
    final frac = cap <= 0 ? 0.0 : (mine / cap).clamp(0.0, 1.0);
    Widget stat(String n, String l, Color c) => Expanded(
          child: Column(children: [
            Text(n, style: T.w600(T.title).copyWith(color: c)),
            Text(l, style: T.tiny.copyWith(color: C.text3), textAlign: TextAlign.center),
          ]),
        );
    return Panel(
      key: const Key('tide-week'),
      child: Row(children: [
        SizedBox(
          width: 78,
          height: 78,
          child: CustomPaint(
            painter: _RingPainter(frac),
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('$mine', style: T.w600(T.title).copyWith(color: C.text)),
                Text(cap > 0 ? 'of $cap' : 'this week', style: T.tiny.copyWith(color: C.text3)),
              ]),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Your week', style: T.w600(T.body2)),
            const SizedBox(height: 8),
            Row(children: [
              stat('$overdue', 'overdue', overdue > 0 ? C.amber : C.text2),
              stat('$followups', 'follow-ups', C.text2),
              stat('$reach', 'to reach', C.text2),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _DueTile extends StatelessWidget {
  const _DueTile(this.r);
  final Map<String, dynamic> r;
  @override
  Widget build(BuildContext context) {
    final days = fmt.daysUntil(r['next_date']);
    final late = days != null && days < 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: Sz.cardGap),
      child: Panel(
        onTap: () => openTidePerson(context, fmt.s(r['contact'])),
        child: Row(children: [
          _Avatar(_name(r)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_name(r), style: T.w600(T.body2)),
              Text(fmt.s(r['next_step']).isEmpty ? _label(fmt.s(r['stage'])) : fmt.s(r['next_step']),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text3)),
            ]),
          ),
          Text(late ? 'late · ${fmt.shortDate(r['next_date'])}' : fmt.shortDate(r['next_date']),
              style: T.tiny.copyWith(color: late ? C.amber : C.text3, fontWeight: late ? FontWeight.w600 : null)),
        ]),
      ),
    );
  }
}

IconData _kindIcon(String k) => switch (k) {
      'linkedin' => Icons.work_outline_rounded,
      'whatsapp' => Icons.chat_outlined,
      'email' => Icons.mail_outline_rounded,
      'call' => Icons.call_outlined,
      'meeting' || 'interview' => Icons.groups_outlined,
      'document' => Icons.description_outlined,
      _ => Icons.sticky_note_2_outlined,
    };

class _ConversationTile extends StatelessWidget {
  const _ConversationTile(this.r, {this.showName = true});
  final Map<String, dynamic> r;
  final bool showName;
  @override
  Widget build(BuildContext context) {
    final inbound = fmt.s(r['direction']) == 'in';
    final who = showName ? _name(r) : (inbound ? 'They wrote' : (fmt.s(r['by_name']).isEmpty ? 'We wrote' : fmt.s(r['by_name'])));
    return Padding(
      padding: const EdgeInsets.only(bottom: Sz.cardGap),
      child: Panel(
        onTap: showName && fmt.s(r['contact']).isNotEmpty ? () => openTidePerson(context, fmt.s(r['contact'])) : null,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(color: inbound ? TideC.accent2.withValues(alpha: 0.14) : TideC.tint(), borderRadius: BorderRadius.circular(8)),
            child: Icon(_kindIcon(fmt.s(r['kind'])), size: 16, color: inbound ? TideC.accent2 : TideC.accent),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(who, style: T.w600(T.small), maxLines: 1, overflow: TextOverflow.ellipsis)),
                Text(fmt.shortDate(r['at']), style: T.tiny.copyWith(color: C.text3)),
              ]),
              if (fmt.s(r['summary']).isNotEmpty)
                Text(fmt.s(r['summary']), maxLines: showName ? 2 : 6, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text2)),
              if (fmt.s(r['outcome']).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('→ ${fmt.s(r['outcome'])}', style: T.tiny.copyWith(color: TideC.accent2)),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.name, {this.radius = 16});
  final String name;
  final double radius;
  @override
  Widget build(BuildContext context) => CircleAvatar(
        radius: radius,
        backgroundColor: TideC.tint(),
        child: Text(_initials(name), style: T.tiny.copyWith(color: TideC.accent, fontWeight: FontWeight.w700, fontSize: radius * 0.7)),
      );
}

// ---------------------------------------------------------------- People

class TidePeople extends StatefulWidget {
  const TidePeople({super.key, this.stage = '', this.autofocus = false});
  final bool autofocus;
  final String stage;
  @override
  State<TidePeople> createState() => _TidePeopleState();
}

class _TidePeopleState extends State<TidePeople> with AutomaticKeepAliveClientMixin {
  final _q = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _rows = const [];
  int _matched = 0;
  bool _loading = false;
  String? _error;
  int _seq = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(TidePeople old) {
    super.didUpdateWidget(old);
    if (old.stage != widget.stage) _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final n = ++_seq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final qs = Uri(queryParameters: {'q': _q.text.trim(), 'limit': '40', if (widget.stage.isNotEmpty) 'stage': widget.stage}).query;
      final d = fmt.m(await AppScope.of(context).api.getJson('/api/tide/t/find_people?$qs'));
      if (!mounted || n != _seq) return;
      setState(() {
        _rows = fmt.lm(d['contacts']);
        _matched = fmt.i(d['matched'], _rows.length);
        _loading = false;
      });
    } catch (e) {
      if (!mounted || n != _seq) return;
      setState(() {
        _loading = false;
        _error = 'tide could not be reached.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(children: [
      // BI26122502 (Sconl, 25 Dec 2026): the People tab has the header's search button, so the field lives only where
      // that button leads, and inside a pipeline stage, which has no header of its own.
      if (widget.autofocus || widget.stage.isNotEmpty) Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: TextField(
          key: const Key('tide-search'),
          controller: _q,
          autofocus: widget.autofocus,
          style: T.body2.copyWith(color: C.text),
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: const Icon(Icons.search_rounded, size: 18, color: C.text3),
            hintText: widget.stage.isEmpty ? 'Search name, company, country, tag' : 'Search within ${_label(widget.stage)}',
            hintStyle: T.small.copyWith(color: C.text3),
            filled: true,
            fillColor: C.panel,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(Sz.rCard), borderSide: const BorderSide(color: C.border)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Sz.rCard), borderSide: const BorderSide(color: C.border)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Sz.rCard), borderSide: const BorderSide(color: TideC.accent)),
          ),
          onChanged: (_) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 300), _load);
          },
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          Text(_loading ? 'Searching…' : '${fmt.thousands(_matched)} ${_matched == 1 ? 'person' : 'people'}', style: T.tiny.copyWith(color: C.text3)),
          const Spacer(),
          TextButton.icon(
            key: const Key('tide-add-person'),
            onPressed: () => addTidePerson(context, onAdded: _load),
            icon: const Icon(Icons.person_add_alt_1_rounded, size: 16, color: TideC.accent),
            label: Text('Add', style: T.small.copyWith(color: TideC.accent)),
          ),
        ]),
      ),
      Expanded(
        child: RefreshIndicator(
          color: TideC.accent,
          onRefresh: _load,
          child: ListView(
            key: Key('tide-people-${widget.stage}'),
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 96),
            children: [
              if (widget.stage.isEmpty && _q.text.trim().isEmpty) ...[const TideWarmest(), const DashSection('Everyone')],
              if (_error != null) Panel(child: Text(_error!, style: T.small.copyWith(color: C.text3))),
              if (_error == null && !_loading && _rows.isEmpty) Panel(child: Text('Nobody matches that.', style: T.small.copyWith(color: C.text3))),
              for (final p in _rows) _PersonTile(p),
            ],
          ),
        ),
      ),
    ]);
  }
}

class _PersonTile extends StatelessWidget {
  const _PersonTile(this.p);
  final Map<String, dynamic> p;
  @override
  Widget build(BuildContext context) {
    final stage = fmt.s(p['stage']);
    return Padding(
      padding: const EdgeInsets.only(bottom: Sz.cardGap),
      child: Panel(
        key: Key('tide-person-${fmt.s(p['id'])}'),
        onTap: () => openTidePerson(context, fmt.s(p['id'])),
        child: Row(children: [
          _Avatar(_name(p)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_name(p), style: T.w600(T.body2)),
              Text([fmt.s(p['position']), fmt.s(p['company']), fmt.s(p['country'])].where((x) => x.isNotEmpty).join(' · '),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text3)),
            ]),
          ),
          _CampaignPills(_tags(p)),
          if (stage.isNotEmpty) Padding(padding: const EdgeInsets.only(left: 6), child: _StagePill(stage)),
        ]),
      ),
    );
  }
}

/// tide sends tags as a list or as one comma-separated line.
List<String> _tags(Map<String, dynamic> p) => p['tags'] is List
    ? [for (final t in p['tags'] as List) '$t']
    : [for (final t in fmt.s(p['tags']).split(',')) t.trim()];

class _StagePill extends StatelessWidget {
  const _StagePill(this.stage);
  final String stage;
  @override
  Widget build(BuildContext context) {
    final c = switch (stage) { 'won' => TideC.accent2, 'lost' => C.text3, 'identified' => C.text2, _ => TideC.accent };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(99)),
      child: Text(_label(stage), style: T.tiny.copyWith(color: c, fontWeight: FontWeight.w600)),
    );
  }
}

// ---------------------------------------------------------------- A person

void openTidePerson(BuildContext context, String id) {
  if (id.isEmpty) return;
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => TidePersonScreen(id: id)));
}

class TidePersonScreen extends StatefulWidget {
  const TidePersonScreen({super.key, required this.id});
  final String id;
  @override
  State<TidePersonScreen> createState() => _TidePersonScreenState();
}

class _TidePersonScreenState extends State<TidePersonScreen> {
  Map<String, dynamic>? _d;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final d = fmt.m(await AppScope.of(context).api.getJson('/api/tide/t/get_person?id=${Uri.encodeQueryComponent(widget.id)}'));
      if (mounted) setState(() => _d = d);
    } catch (_) {
      if (mounted) setState(() => _error = 'tide could not be reached.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final p = fmt.m(d?['contact']);
    final deals = fmt.lm(d?['deals']);
    final open = deals.where((x) => !['won', 'lost'].contains(fmt.s(x['stage']))).toList();
    final deal = open.isNotEmpty ? open.first : (deals.isNotEmpty ? deals.first : null);
    final talks = fmt.lm(d?['interactions']);
    return Scaffold(
      backgroundColor: C.bg,
      appBar: AppBar(
        backgroundColor: C.bg,
        foregroundColor: C.text,
        title: Text(d == null ? 'Person' : _name(p), style: T.w600(T.title)),
        actions: [
          IconButton(tooltip: 'Open on the web', icon: const Icon(Icons.open_in_new_rounded, size: 18), onPressed: () => _openWeb('/people/${widget.id}')),
        ],
      ),
      // BI26122543 (Sconl, 25 Dec 2026: "we have a log fab, fold it into one of the secondary fabs in that view"): Log is
      // a labelled button in the logo's fan, beside the note and the chat. Nothing of its own floats here.
      body: Stack(children: [
        Positioned.fill(
          child: d == null
          ? Center(child: _error != null ? Text(_error!, style: T.small.copyWith(color: C.text3)) : const MiniSpinner())
          : RefreshIndicator(
              color: TideC.accent,
              onRefresh: _load,
              child: ListView(
                key: const Key('tide-person'),
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 110),
                children: [
                  Panel(
                    child: Row(children: [
                      _Avatar(_name(p), radius: 24),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(_name(p), style: T.w600(T.title)),
                          Text([fmt.s(p['position']), fmt.s(p['company'])].where((x) => x.isNotEmpty).join(' · '), style: T.small.copyWith(color: C.text2)),
                          Text([fmt.s(p['city']), fmt.s(p['country']), fmt.s(p['kind'])].where((x) => x.isNotEmpty).join(' · '), style: T.tiny.copyWith(color: C.text3)),
                        ]),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 10),
                  Row(children: [
                    if (fmt.s(p['linkedin']).isNotEmpty)
                      _Action(Icons.work_outline_rounded, 'LinkedIn', () => launchUrl(Uri.parse(fmt.s(p['linkedin'])), mode: LaunchMode.externalApplication)),
                    if (fmt.s(p['phone']).isNotEmpty)
                      _Action(Icons.chat_outlined, 'WhatsApp',
                          () => launchUrl(Uri.parse('https://wa.me/${fmt.s(p['phone']).replaceAll(RegExp(r'[^0-9]'), '')}'), mode: LaunchMode.externalApplication)),
                    if (fmt.s(p['email']).isNotEmpty) _Action(Icons.mail_outline_rounded, 'Email', () => launchUrl(Uri.parse('mailto:${fmt.s(p['email'])}'))),
                    _Action(Icons.forum_outlined, 'Chat', () => openTideConversation(context, widget.id)),
                    _Action(Icons.flag_outlined, 'Stage', () => setTideStage(context, widget.id, deal, onSaved: _load)),
                  ]),
                  const SizedBox(height: 12),
                  Panel(
                    key: const Key('tide-deal'),
                    onTap: () => setTideStage(context, widget.id, deal, onSaved: _load),
                    child: deal == null
                        ? Row(children: [
                            Expanded(child: Text('No deal yet. Set a stage to put them in the pipeline.', style: T.small.copyWith(color: C.text3))),
                            const Icon(Icons.chevron_right_rounded, color: C.text3),
                          ])
                        : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              _StagePill(fmt.s(deal['stage'])),
                              const SizedBox(width: 8),
                              if (fmt.s(deal['value']).isNotEmpty) Text(fmt.s(deal['value']), style: T.small.copyWith(color: C.text2)),
                              const Spacer(),
                              const Icon(Icons.edit_outlined, size: 16, color: C.text3),
                            ]),
                            const SizedBox(height: 8),
                            _StageTrack(fmt.s(deal['stage'])),
                            if (fmt.s(deal['next_step']).isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text('Next: ${fmt.s(deal['next_step'])}${fmt.s(deal['next_date']).isEmpty ? '' : ' · ${fmt.dueLabel(deal['next_date'])}'}',
                                  style: T.small.copyWith(color: C.text)),
                            ],
                          ]),
                  ),
                  const SizedBox(height: 12),
                  SectionLabel(talks.isEmpty ? 'No conversations logged yet' : 'Conversations · ${talks.length}'),
                  for (final t in talks) _ConversationTile(t, showName: false),
                  if (fmt.s(p['notes']).isNotEmpty) ...[
                    const SectionLabel('Notes'),
                    Panel(child: Text(fmt.s(p['notes']), style: T.small.copyWith(color: C.text2))),
                  ],
                ],
              ),
            ),
        ),
        if (d != null)
          ViewFab(
            fabKey: const Key('tide-log'),
            icon: Icons.edit_note_rounded,
            tooltip: 'Log a conversation',
            label: 'Log a conversation',
            onPressed: () => logTideConversation(context, widget.id, onSaved: _load),
          ),
      ]),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action(this.icon, this.label, this.onTap);
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Panel(
            padding: const EdgeInsets.symmetric(vertical: 10),
            onTap: onTap,
            child: Column(children: [
              Icon(icon, size: 18, color: TideC.accent),
              const SizedBox(height: 4),
              Text(label, style: T.tiny.copyWith(color: C.text2)),
            ]),
          ),
        ),
      );
}

/// Where the deal sits on the way from identified to won.
class _StageTrack extends StatelessWidget {
  const _StageTrack(this.stage);
  final String stage;
  @override
  Widget build(BuildContext context) {
    final path = tideStages.where((s) => s != 'lost').toList();
    final at = path.indexOf(stage);
    return Row(children: [
      for (var i = 0; i < path.length; i++)
        Expanded(
          child: Container(
            height: 4,
            margin: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2),
              gradient: i <= at ? TideC.grad : null,
              color: i <= at ? null : C.border,
            ),
          ),
        ),
    ]);
  }
}

Future<bool> _post(BuildContext context, String tool, Map<String, dynamic> body) async {
  try {
    final r = fmt.m(await AppScope.of(context).api.postJson('/api/tide/t/$tool', body, queueIfOffline: true));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r['queued'] == true ? 'Saved on the phone; it reaches tide when back online.' : 'Saved to tide.')));
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      final msg = e.toString().replaceFirst(RegExp(r'^ApiException\(\d+\): '), '');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('tide did not take it: $msg')));
    }
    return false;
  }
}

Widget _sheet(BuildContext ctx, String title, List<Widget> children) => SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: T.w600(T.title)),
            const SizedBox(height: 12),
            ...children,
          ]),
        ),
      ),
    );

InputDecoration _input(String hint) => InputDecoration(
      isDense: true,
      hintText: hint,
      hintStyle: T.small.copyWith(color: C.text3),
      filled: true,
      fillColor: C.bgRaised,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(Sz.rCard), borderSide: const BorderSide(color: C.border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Sz.rCard), borderSide: const BorderSide(color: C.border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Sz.rCard), borderSide: const BorderSide(color: TideC.accent)),
    );

Widget _chips(List<String> opts, String value, void Function(String) on, {String Function(String)? label}) => Wrap(spacing: 6, runSpacing: 6, children: [
      for (final o in opts)
        ChoiceChip(
          key: Key('tide-chip-$o'),
          label: Text((label ?? _label)(o)),
          selected: value == o,
          selectedColor: TideC.tint(0.22),
          labelStyle: T.small.copyWith(color: value == o ? TideC.accent : C.text2),
          side: BorderSide(color: value == o ? TideC.tint(0.5) : C.border),
          onSelected: (_) => on(o),
        ),
    ]);

Widget _save(String label, bool busy, VoidCallback? onTap) => FilledButton(
      key: const Key('tide-save'),
      style: FilledButton.styleFrom(backgroundColor: TideC.accent, foregroundColor: TideC.on, padding: const EdgeInsets.symmetric(vertical: 14)),
      onPressed: busy ? null : onTap,
      child: Text(busy ? 'Saving…' : label),
    );

/// Log in two taps: what kind, which way, one line. It reaches tide (and the web app) the moment it is saved.
Future<void> logTideConversation(BuildContext context, String person, {VoidCallback? onSaved}) async {
  var kind = 'linkedin';
  var dir = 'out';
  var busy = false;
  final summary = TextEditingController();
  final outcome = TextEditingController();
  await showCenteredCard<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: C.panel,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => _sheet(ctx, 'Log a conversation', [
        _chips(tideKinds, kind, (v) => set(() => kind = v), label: (k) => k == 'linkedin' ? 'LinkedIn' : k == 'whatsapp' ? 'WhatsApp' : _label(k)),
        const SizedBox(height: 10),
        _chips(const ['out', 'in', 'internal'], dir, (v) => set(() => dir = v),
            label: (d) => switch (d) { 'out' => 'We wrote', 'in' => 'They wrote', _ => 'Internal' }),
        const SizedBox(height: 10),
        TextField(key: const Key('tide-summary'), controller: summary, minLines: 2, maxLines: 6, style: T.body2.copyWith(color: C.text), decoration: _input('What was said')),
        const SizedBox(height: 8),
        TextField(key: const Key('tide-outcome'), controller: outcome, style: T.body2.copyWith(color: C.text), decoration: _input('Outcome, in a few words (optional)')),
        const SizedBox(height: 14),
        _save('Save to tide', busy, () async {
          set(() => busy = true);
          final ok = await _post(ctx, 'log_conversation', {
            'person': person,
            'kind': kind,
            'direction': dir,
            'summary': summary.text.trim(),
            if (outcome.text.trim().isNotEmpty) 'outcome': outcome.text.trim(),
          });
          if (!ctx.mounted) return;
          set(() => busy = false);
          if (ok) {
            Navigator.of(ctx).pop();
            onSaved?.call();
          }
        }),
      ]),
    ),
  );
}

/// Put the person at a stage, with the next step and its date, so it comes back on that day.
Future<void> setTideStage(BuildContext context, String person, Map<String, dynamic>? deal, {VoidCallback? onSaved}) async {
  var stage = fmt.s(deal?['stage']).isEmpty ? 'contacted' : fmt.s(deal?['stage']);
  var date = fmt.s(deal?['next_date']);
  var busy = false;
  final next = TextEditingController(text: fmt.s(deal?['next_step']));
  await showCenteredCard<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: C.panel,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => _sheet(ctx, 'Stage and next step', [
        _chips(tideStages, stage, (v) => set(() => stage = v)),
        const SizedBox(height: 10),
        TextField(key: const Key('tide-next'), controller: next, style: T.body2.copyWith(color: C.text), decoration: _input('Next step, e.g. send the terms sheet')),
        const SizedBox(height: 8),
        Wrap(spacing: 6, children: [
          for (final (l, n) in const [('Tomorrow', 1), ('In 3 days', 3), ('Next week', 7)])
            ActionChip(
              label: Text(l),
              labelStyle: T.small.copyWith(color: C.text2),
              side: const BorderSide(color: C.border),
              onPressed: () => set(() => date = fmt.isoDate(DateTime.now().add(Duration(days: n)))),
            ),
          ActionChip(
            avatar: const Icon(Icons.event_rounded, size: 16, color: TideC.accent),
            label: Text(date.isEmpty ? 'Pick a date' : fmt.shortDate(date)),
            labelStyle: T.small.copyWith(color: date.isEmpty ? C.text2 : TideC.accent),
            side: BorderSide(color: date.isEmpty ? C.border : TideC.tint(0.5)),
            onPressed: () async {
              final now = DateTime.now();
              final d = await showDatePicker(context: ctx, firstDate: now.subtract(const Duration(days: 30)), lastDate: now.add(const Duration(days: 365)), initialDate: fmt.parseDate(date) ?? now);
              if (d != null) set(() => date = fmt.isoDate(d));
            },
          ),
        ]),
        const SizedBox(height: 14),
        _save('Save to tide', busy, () async {
          set(() => busy = true);
          final ok = await _post(ctx, 'set_stage', {
            'person': person,
            'stage': stage,
            if (next.text.trim().isNotEmpty) 'next_step': next.text.trim(),
            if (date.isNotEmpty) 'next_date': date,
          });
          if (!ctx.mounted) return;
          set(() => busy = false);
          if (ok) {
            Navigator.of(ctx).pop();
            onSaved?.call();
          }
        }),
      ]),
    ),
  );
}

/// Add someone, after a lookup by LinkedIn URL so nobody is entered twice.
Future<void> addTidePerson(BuildContext context, {VoidCallback? onAdded}) async {
  final first = TextEditingController();
  final last = TextEditingController();
  final company = TextEditingController();
  final position = TextEditingController();
  final linkedin = TextEditingController();
  var busy = false;
  String? note;
  await showCenteredCard<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: C.panel,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => _sheet(ctx, 'Add a person', [
        TextField(controller: linkedin, style: T.body2.copyWith(color: C.text), decoration: _input('LinkedIn URL (checked first)')),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: TextField(key: const Key('tide-first'), controller: first, style: T.body2.copyWith(color: C.text), decoration: _input('First name'))),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: last, style: T.body2.copyWith(color: C.text), decoration: _input('Last name'))),
        ]),
        const SizedBox(height: 8),
        TextField(controller: position, style: T.body2.copyWith(color: C.text), decoration: _input('Position')),
        const SizedBox(height: 8),
        TextField(controller: company, style: T.body2.copyWith(color: C.text), decoration: _input('Company')),
        if (note != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(note!, style: T.small.copyWith(color: C.amber))),
        const SizedBox(height: 14),
        _save('Add to tide', busy, () async {
          if (first.text.trim().isEmpty) return set(() => note = 'A first name, please.');
          set(() => busy = true);
          final api = AppScope.of(ctx).api;
          if (linkedin.text.trim().isNotEmpty) {
            try {
              final f = fmt.m(await api.getJson('/api/tide/t/find_people?linkedin=${Uri.encodeQueryComponent(linkedin.text.trim())}', stored: false));
              final hit = fmt.lm(f['people']);
              if (hit.isNotEmpty) {
                if (!ctx.mounted) return;
                Navigator.of(ctx).pop();
                openTidePerson(context, fmt.s(hit.first['id']));
                return;
              }
            } catch (_) {}
          }
          if (!ctx.mounted) return;
          final ok = await _post(ctx, 'add_person', {
            'first': first.text.trim(),
            if (last.text.trim().isNotEmpty) 'last': last.text.trim(),
            if (position.text.trim().isNotEmpty) 'position': position.text.trim(),
            if (company.text.trim().isNotEmpty) 'company': company.text.trim(),
            if (linkedin.text.trim().isNotEmpty) 'linkedin': linkedin.text.trim(),
          });
          if (!ctx.mounted) return;
          set(() => busy = false);
          if (ok) {
            Navigator.of(ctx).pop();
            onAdded?.call();
          }
        }),
      ]),
    ),
  );
}

// ---------------------------------------------------------------- Pipeline

class TidePipeline extends StatefulWidget {
  const TidePipeline({super.key});
  @override
  State<TidePipeline> createState() => _TidePipelineState();
}

class _TidePipelineState extends State<TidePipeline> with AutomaticKeepAliveClientMixin {
  String _stage = 'contacted';
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final snap = _overview(context, 30);
    snap.ensureFresh(maxAge: const Duration(minutes: 5), retryAfter: const Duration(seconds: 30));
    return ListenableBuilder(
      listenable: snap,
      builder: (context, _) {
        final counts = {for (final s in fmt.lm(fmt.m(snap.value)['stages'])) fmt.s(s['k']): fmt.i(s['n'])};
        final max = counts.values.fold<int>(1, math.max);
        return Column(children: [
          SizedBox(
            height: 74,
            child: ListView(
              key: const Key('tide-stages'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              children: [
                // A workspace's own stages (tide 0.1.32) follow the fixed ones.
                for (final s in [...tideStages, for (final k in counts.keys) if (!tideStages.contains(k)) k])
                  GestureDetector(
                    key: Key('tide-stage-$s'),
                    onTap: () => setState(() => _stage = s),
                    child: Container(
                      width: 92,
                      margin: const EdgeInsets.only(right: 6),
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
                      decoration: BoxDecoration(
                        color: _stage == s ? TideC.tint(0.16) : C.panel,
                        borderRadius: BorderRadius.circular(Sz.rCard),
                        border: Border.all(color: _stage == s ? TideC.tint(0.55) : C.border),
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${counts[s] ?? 0}', style: T.w600(T.body2).copyWith(color: _stage == s ? TideC.accent : C.text)),
                        Text(_label(s), style: T.tiny.copyWith(color: C.text3)),
                        const Spacer(),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: (counts[s] ?? 0) / max,
                            minHeight: 3,
                            backgroundColor: C.border,
                            valueColor: AlwaysStoppedAnimation(s == 'lost' ? C.text3 : TideC.accent),
                          ),
                        ),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(child: TidePeople(key: const Key('tide-pipeline-list'), stage: _stage)),
        ]);
      },
    );
  }
}

// ---------------------------------------------------------------- Leaflet

class TideLeaflet extends StatelessWidget {
  const TideLeaflet({super.key});
  @override
  Widget build(BuildContext context) {
    return _SnapBody(
      snap: _overview(context, 30),
      builder: (d) {
        final k = fmt.m(d['kpi']);
        final issues = fmt.lm(d['latest_issues']);
        Widget stat(String n, String l) => Expanded(
              child: Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(n, style: T.w600(T.headline).copyWith(color: C.text)),
                  Text(l, style: T.tiny.copyWith(color: C.text3)),
                ]),
              ),
            );
        return ListView(
          key: const Key('tide-leaflet'),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 96),
          children: [
            Text('tide Leaflet: the newsletter your readers get.', style: T.small.copyWith(color: C.text3)),
            const SizedBox(height: 10),
            Row(children: [
              stat(fmt.thousands(fmt.i(k['readers'])), 'readers'),
              const SizedBox(width: 8),
              stat('+${fmt.i(k['readers_new'])}', 'joined, 30 days'),
              const SizedBox(width: 8),
              stat('${fmt.i(k['readers_left'])}', 'left, 30 days'),
            ]),
            const SizedBox(height: 12),
            SectionLabel(issues.isEmpty ? 'No issues yet' : 'Latest issues'),
            for (final i in issues)
              Padding(
                padding: const EdgeInsets.only(bottom: Sz.cardGap),
                child: Panel(
                  onTap: () => _openWeb('/issues/${fmt.s(i['id'])}'),
                  child: Row(children: [
                    const Icon(Icons.article_outlined, size: 18, color: TideC.accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(fmt.s(i['title']).isEmpty ? 'Untitled issue' : fmt.s(i['title']), style: T.w600(T.body2)),
                        Text([fmt.s(i['publication']), fmt.shortDate(i['published_at'] ?? i['release_at'])].where((x) => x.isNotEmpty).join(' · '),
                            style: T.tiny.copyWith(color: C.text3)),
                      ]),
                    ),
                    _StagePill(fmt.s(i['status'])),
                  ]),
                ),
              ),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: TideC.accent, side: BorderSide(color: TideC.tint(0.5))),
              onPressed: () => _openWeb('/issues'),
              icon: const Icon(Icons.edit_outlined, size: 16),
              label: const Text('Write an issue on the web'),
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------- Charts

/// Monotone cubic (Fritsch-Carlson) points, the same smooth curve sail's chart kit draws, so it never overshoots.
Path smoothPath(List<Offset> p) {
  final path = Path();
  if (p.isEmpty) return path;
  path.moveTo(p.first.dx, p.first.dy);
  if (p.length < 3) {
    for (final q in p.skip(1)) {
      path.lineTo(q.dx, q.dy);
    }
    return path;
  }
  final n = p.length;
  final d = List<double>.generate(n - 1, (i) => (p[i + 1].dy - p[i].dy) / ((p[i + 1].dx - p[i].dx).abs() < 1e-9 ? 1e-9 : p[i + 1].dx - p[i].dx));
  final m = List<double>.filled(n, 0);
  m[0] = d[0];
  m[n - 1] = d[n - 2];
  for (var i = 1; i < n - 1; i++) {
    m[i] = d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2;
  }
  for (var i = 0; i < n - 1; i++) {
    if (d[i] == 0) {
      m[i] = 0;
      m[i + 1] = 0;
      continue;
    }
    final a = m[i] / d[i], b = m[i + 1] / d[i];
    final s = a * a + b * b;
    if (s > 9) {
      final t = 3 / math.sqrt(s);
      m[i] = t * a * d[i];
      m[i + 1] = t * b * d[i];
    }
  }
  for (var i = 0; i < n - 1; i++) {
    final h = p[i + 1].dx - p[i].dx;
    path.cubicTo(p[i].dx + h / 3, p[i].dy + m[i] * h / 3, p[i + 1].dx - h / 3, p[i + 1].dy - m[i + 1] * h / 3, p[i + 1].dx, p[i + 1].dy);
  }
  return path;
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.frac);
  final double frac;
  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(5, 5, size.width - 10, size.height - 10);
    canvas.drawArc(r, 0, math.pi * 2, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..color = C.border);
    if (frac <= 0) return;
    canvas.drawArc(r, -math.pi / 2, math.pi * 2 * frac, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(startAngle: -math.pi / 2, endAngle: math.pi * 1.5, colors: const [TideC.accent, TideC.accent2]).createShader(r));
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.frac != frac;
}

class ChartSeries {
  const ChartSeries(this.name, this.values, this.color);
  final String name;
  final List<double> values;
  final Color color;
}

/// The activity chart: smooth lines, a soft area under the first, and a frosted card for the day under the finger.
class TideLineChart extends StatefulWidget {
  const TideLineChart({super.key, required this.keys, required this.series});
  final List<String> keys;
  final List<ChartSeries> series;
  @override
  State<TideLineChart> createState() => _TideLineChartState();
}

class _TideLineChartState extends State<TideLineChart> {
  int? _at;

  void _pick(Offset local, double width) {
    final n = widget.keys.length;
    if (n == 0) return;
    final i = ((local.dx - 28) / (width - 32) * (n - 1)).round().clamp(0, n - 1);
    if (i != _at) setState(() => _at = i);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      final at = _at;
      final n = widget.keys.length;
      return GestureDetector(
        key: const Key('tide-chart'),
        behavior: HitTestBehavior.opaque,
        onTapDown: (e) => _pick(e.localPosition, w),
        onHorizontalDragStart: (e) => _pick(e.localPosition, w),
        onHorizontalDragUpdate: (e) => _pick(e.localPosition, w),
        onHorizontalDragEnd: (_) => setState(() => _at = null),
        onTapUp: (_) => Future.delayed(const Duration(seconds: 3), () {
          if (mounted) setState(() => _at = null);
        }),
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(child: CustomPaint(painter: _LinePainter(widget.series, n, at))),
          if (at != null && n > 0)
            Positioned(
              top: 0,
              left: (28 + (w - 32) * (n == 1 ? 0 : at / (n - 1)) - 70).clamp(0.0, math.max(0.0, w - 140)),
              child: Container(
                key: const Key('tide-chart-card'),
                width: 140,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: C.bgRaised.withValues(alpha: 0.94),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: TideC.tint(0.4)),
                  boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 16, offset: Offset(0, 6))],
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(fmt.shortDate(widget.keys[at]), style: T.w600(T.tiny).copyWith(color: C.text)),
                  const SizedBox(height: 4),
                  for (final s in widget.series)
                    Row(children: [
                      Container(width: 8, height: 8, decoration: BoxDecoration(color: s.color, shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      Expanded(child: Text(s.name, style: T.tiny.copyWith(color: C.text2))),
                      Text(at < s.values.length ? s.values[at].round().toString() : '0', style: T.w600(T.tiny).copyWith(color: C.text)),
                    ]),
                ]),
              ),
            ),
        ]),
      );
    });
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.series, this.n, this.at);
  final List<ChartSeries> series;
  final int n;
  final int? at;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 28.0, right = 4.0, top = 8.0, bottom = 16.0;
    final w = size.width - left - right, h = size.height - top - bottom;
    var hi = 0.0;
    for (final s in series) {
      for (final v in s.values) {
        hi = math.max(hi, v);
      }
    }
    final step = hi <= 4 ? 1.0 : (hi / 4).ceilToDouble();
    final topV = math.max(step * 4, 1.0);
    final grid = Paint()
      ..color = C.border
      ..strokeWidth = 1;
    final tp = TextPainter(textDirection: TextDirection.ltr);
    for (var g = 0; g <= 4; g++) {
      final y = top + h - h * g / 4;
      canvas.drawLine(Offset(left, y), Offset(left + w, y), grid);
      tp.text = TextSpan(text: (topV * g / 4).round().toString(), style: T.tiny.copyWith(color: C.text3, fontSize: 9));
      tp.layout();
      tp.paint(canvas, Offset(left - tp.width - 6, y - tp.height / 2));
    }
    if (n < 2) return;
    Offset pt(int i, double v) => Offset(left + w * i / (n - 1), top + h - h * v / topV);
    for (final (si, s) in series.indexed) {
      final pts = [for (var i = 0; i < n; i++) pt(i, i < s.values.length ? s.values[i] : 0)];
      final line = smoothPath(pts);
      if (si == 0) {
        final area = Path.from(line)
          ..lineTo(pts.last.dx, top + h)
          ..lineTo(pts.first.dx, top + h)
          ..close();
        canvas.drawPath(area, Paint()
          ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [s.color.withValues(alpha: 0.28), s.color.withValues(alpha: 0)])
              .createShader(Rect.fromLTWH(left, top, w, h)));
      }
      canvas.drawPath(line, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.25
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = s.color);
    }
    final a = at;
    if (a != null) {
      final x = left + w * a / (n - 1);
      canvas.drawLine(Offset(x, top), Offset(x, top + h), Paint()
        ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [TideC.tint(0.0), TideC.tint(0.7)]).createShader(Rect.fromLTWH(x - 1, top, 2, h))
        ..strokeWidth = 1.5);
      for (final s in series) {
        final p = pt(a, a < s.values.length ? s.values[a] : 0);
        canvas.drawCircle(p, 6, Paint()..color = C.panel);
        canvas.drawCircle(p, 4, Paint()..color = s.color);
      }
    }
  }

  @override
  bool shouldRepaint(_LinePainter o) => o.at != at || o.series != series || o.n != n;
}

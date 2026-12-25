import 'package:flutter/material.dart';

import '../widgets/dashboard/space_dashboard.dart';
import 'projects_dash_model.dart' show ProjectsDash;
import '../../app_scope.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../../data/store.dart' show Snapshot;
import '../../services/activity_timer.dart';
import '../../services/engagement_stats.dart';
import '../shell.dart' show SecondaryScreen, ShellAppBar, ShellJump;
import '../widgets/activity_timer_card.dart';
import '../widgets/common.dart';
import '../widgets/privacy_veil.dart';
import '../widgets/space_header.dart';
import 'docket_across.dart';
import 'docket_engagement.dart';
import 'docket_workspace.dart';

/// Corporate Engagements, from /api/corporate.
///
/// v1: one screen, every known engagement (career/_active.yaml's `orgs:`
/// registry) as a card, the active one expanded with live stats pulled
/// from scope's corporate.js aggregator (open/overdue tasks, decisions,
/// risks, people). Read-only -- status toggling and per-engagement
/// connections (Gmail/M365) are a later phase (see
/// hub/docs/corporate-engagements-plan.md §6.5).
///
/// Deliberately a generic template, not a Viva-specific screen: nothing
/// here names an org. Viva Valentia is simply the first (today, only)
/// entry in the registry this reads.
/// BI26112931 (Sconl, 29 Nov 2026): this space is Docket, the Work tab's landing view: a hub-style dashboard of the
/// corporate engagements, with QProw, XKeel and iArchitect one tap away.
class CorporateView extends StatelessWidget {
  const CorporateView({super.key, this.onOpenSub});
  final void Function(int sub)? onOpenSub;

  static const tabLabels = ['Entities', 'Work', 'People'];

  /// BI26101815: the search finds an engagement by name or role, and any task, decision, risk or person of an engagement
  /// whose detail the app already holds, and opens the tab that holds it.
  static List<SpaceHit> hitsFor(BuildContext context) {
    final store = AppScope.of(context).store;
    final out = <SpaceHit>[];
    for (final eng in fmt.lm(fmt.m(store.corporate.value)['engagements'])) {
      final id = fmt.s(eng['id']);
      final name = fmt.s(eng['name']);
      if (name.isNotEmpty) out.add(SpaceHit(title: name, subtitle: fmt.s(eng['role']), tab: 1));
      final d = fmt.m(store.detail('corporate', id, '/api/corporate/detail?id=$id').value);
      for (final t in [...fmt.lm(d['tasks']), ...fmt.lm(d['decisions']), ...fmt.lm(d['risks'])]) {
        if (fmt.s(t['title']).isNotEmpty) out.add(SpaceHit(title: fmt.s(t['title']), subtitle: name, tab: 2));
      }
      for (final p in fmt.lm(d['people'])) {
        if (fmt.s(p['name']).isNotEmpty) out.add(SpaceHit(title: fmt.s(p['name']), subtitle: [fmt.s(p['role']), name].where((x) => x.isNotEmpty).join(' · '), tab: 3));
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return SpaceView(
      space: 'corporate',
      searchHint: 'Search engagements, tasks and people',
      hits: hitsFor,
      tabs: [
        SpaceTab('Overview', DocketDashboard(onOpenSub: onOpenSub)),
        // BI26121304: the three read the live sources every engagement's workspace reads (circle, slate, deck, hold).
        const SpaceTab('Entities', DocketEntitiesTab()),
        const SpaceTab('Work', DocketWorkTab()),
        const SpaceTab('People', DocketPeopleTab()),
      ],
    );
  }
}

/// BI26121223 (Sconl, 12 Dec 2026: "Why is the entities view not populated?"). It read only the career vault's
/// engagements, and on engines that registry is empty (circle has no memory/career there), so the tab showed nothing
/// while the projects registry held the corporate work. Entities now lists both: each engagement on record, then each
/// corporate project not already named by one, so the tab is empty only when both are.
List<Map<String, dynamic>> docketEntities(List<Map<String, dynamic>> engagements, List<Map<String, dynamic>> projects) {
  final named = {for (final e in engagements) fmt.s(e['name']).toLowerCase().trim()};
  final out = [...engagements];
  for (final p in projects) {
    if (ProjectsDash.categoryOf(p) != 'Corporate') continue;
    final name = fmt.s(p['NAME'] ?? p['name'] ?? p['TITLE']).trim();
    if (name.isEmpty || named.contains(name.toLowerCase())) continue;
    named.add(name.toLowerCase());
    out.add({
      'id': fmt.s(p['ID'] ?? p['id']),
      'name': name,
      'role': fmt.s(p['ROLE'] ?? p['DESCRIPTION'] ?? p['SUMMARY']),
      'status': fmt.s(p['STATUS'] ?? p['status']).toLowerCase(),
      'fromProjects': true,
    });
  }
  return out;
}

class _EngagementCard extends StatelessWidget {
  const _EngagementCard({required this.engagement});
  final Map<String, dynamic> engagement;

  static Color statusColor(String status) => switch (status.toLowerCase()) {
        'active' => C.green,
        'prospective' => C.amber,
        'past' => C.text3,
        _ => C.text3,
      };

  @override
  Widget build(BuildContext context) {
    final status = fmt.s(engagement['status']);
    final active = fmt.b(engagement['active']);
    final stats = fmt.m(engagement['stats']);
    final color = statusColor(status);

    final fromProjects = fmt.b(engagement['fromProjects']);
    return Panel(
      key: Key('docket-entity-${fmt.s(engagement['id'])}'),
      borderColor: active ? C.cyan.withValues(alpha: 0.4) : C.border,
      onTap: fromProjects ? null : () => Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) =>
                CorporateDetailView(orgId: fmt.s(engagement['id']))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(fmt.s(engagement['name']),
                    style: T.w600(T.body2)),
              ),
              if (status.isNotEmpty)
                Badge2(status,
                    color: color.withValues(alpha: 0.12), textColor: color),
            ],
          ),
          if (fmt.s(engagement['role']).isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(fmt.s(engagement['role']),
                style: T.small.copyWith(color: C.text3)),
          ],
          if (fromProjects) ...[
            const SizedBox(height: 4),
            Text('From the projects registry; full detail arrives when its engagement is on record.',
                style: T.tiny.copyWith(color: C.text3)),
          ],
          if (active && stats.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _StatChip('open tasks', fmt.i(stats['open'])),
                if (fmt.i(stats['overdue']) > 0)
                  _StatChip('overdue', fmt.i(stats['overdue']), warn: true),
                _StatChip('decisions', fmt.i(stats['decisions'])),
                if (fmt.i(stats['decisionsPending']) > 0)
                  _StatChip('pending', fmt.i(stats['decisionsPending']),
                      warn: true),
                _StatChip('risks', fmt.i(stats['risks'])),
                _StatChip('people', fmt.i(stats['people'])),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip(this.label, this.value, {this.warn = false});
  final String label;
  final int value;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final color = warn ? C.amber : C.text3;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: warn ? C.amberBg : C.surface,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text('$value $label',
          style: T.monoSmall.copyWith(color: warn ? C.amber : color)),
    );
  }
}

/// One engagement, in full -- BC26082007. Parameterized by org id, nothing
/// here names a specific org. Fetched via /api/corporate/detail?id=.
///
/// **Scope note:** the connections panel and status control below are
/// deliberately read-only/informational in this pass. The plan doc
/// (§6.4 vs §6.5) splits this UI (Phase 4) from the write paths that would
/// back a real connect/disconnect or status-toggle action (Phase 5,
/// `corporate/status` + `corporate/connect` -- neither endpoint exists
/// yet, confirmed 21 Aug: `scope/lib/corporate.js` is explicitly
/// read-only by its own header comment). Shipping a button that looks
/// interactive but silently does nothing would be worse than not shipping
/// it -- Phase 5 wires these controls up for real.
class CorporateDetailView extends StatelessWidget {
  const CorporateDetailView({super.key, required this.orgId});
  final String orgId;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final snap = services.store
        .detail('corporate', orgId, '/api/corporate/detail?id=$orgId');
    return Scaffold(
      appBar: ShellAppBar(title: orgId, showBrand: false),
      body: SnapshotView(
        snapshot: snap,
        builder: (context, data) {
          final eng = fmt.m(data);
          final active = fmt.b(eng['active']);
          final status = fmt.s(eng['status']);
          final stats = fmt.m(eng['stats']);
          final people = fmt.lm(eng['people']);
          final decisions = fmt.lm(eng['decisions']);
          final risks = fmt.lm(eng['risks']);
          final tasks = fmt.lm(eng['tasks']);
          final doctrine = fmt.m(eng['doctrine']);
          final always = fmt.l(doctrine['always']);
          final never = fmt.l(doctrine['never']);
          final note = fmt.s(eng['note']);

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(fmt.s(eng['name']), style: T.title),
                    if (fmt.s(eng['role']).isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(fmt.s(eng['role']),
                          style: T.small.copyWith(color: C.text3)),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (status.isNotEmpty)
                          Badge2(status,
                              color: _EngagementCard.statusColor(status)
                                  .withValues(alpha: 0.12),
                              textColor:
                                  _EngagementCard.statusColor(status)),
                      ],
                    ),
                  ],
                ),
              ),
              if (!active && note.isNotEmpty)
                Panel(
                  child: Text(note, style: T.small.copyWith(color: C.text3)),
                ),
              if (active && stats.isNotEmpty) ...[
                const SectionLabel('Stats'),
                Panel(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _StatChip('open tasks', fmt.i(stats['open'])),
                      if (fmt.i(stats['overdue']) > 0)
                        _StatChip('overdue', fmt.i(stats['overdue']),
                            warn: true),
                      _StatChip('decisions', fmt.i(stats['decisions'])),
                      if (fmt.i(stats['decisionsPending']) > 0)
                        _StatChip('pending', fmt.i(stats['decisionsPending']),
                            warn: true),
                      _StatChip('risks', fmt.i(stats['risks'])),
                      _StatChip('people', fmt.i(stats['people'])),
                    ],
                  ),
                ),
              ],
              if (tasks.isNotEmpty) ...[
                const SectionLabel('Tasks'),
                Panel(
                  child: Column(
                    children: [
                      for (final t in tasks)
                        KvRow(fmt.s(t['status']), fmt.s(t['title'])),
                    ],
                  ),
                ),
              ],
              if (people.isNotEmpty) ...[
                const SectionLabel('People'),
                Panel(
                  child: Column(
                    children: [
                      for (final p in people)
                        KvRow(fmt.s(p['role']), fmt.s(p['name'])),
                    ],
                  ),
                ),
              ],
              if (decisions.isNotEmpty || risks.isNotEmpty) ...[
                const SectionLabel('Decisions & risks'),
                Panel(
                  child: Column(
                    children: [
                      for (final d in decisions)
                        KvRow(fmt.s(d['id']), fmt.s(d['title'])),
                      for (final r in risks)
                        KvRow(fmt.s(r['id']), fmt.s(r['title'])),
                    ],
                  ),
                ),
              ],
              if (always.isNotEmpty || never.isNotEmpty) ...[
                const SectionLabel('Doctrine'),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final a in always)
                        Text('✓ ${fmt.s(a)}',
                            style: T.small.copyWith(color: C.green)),
                      for (final n in never)
                        Text('✗ ${fmt.s(n)}',
                            style: T.small.copyWith(color: C.red)),
                    ],
                  ),
                ),
              ],
              const SectionLabel('Connections'),
              const Panel(
                child: _ConnectionsPanel(),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Read-only per the class-level note above -- Gmail/M365/Jira wiring
/// status has no backend yet (Phase 5), so this shows the three services
/// as not-yet-connected rather than faking live data or a button with
/// nothing behind it.
class _ConnectionsPanel extends StatelessWidget {
  const _ConnectionsPanel();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: const [
        KvRow('Gmail', 'Not connected'),
        KvRow('Microsoft 365', 'Not connected'),
        KvRow('Jira', 'Not connected'),
        SizedBox(height: 6),
        Text('Connecting a service is not available yet.',
            style: TextStyle(fontSize: 12, color: Colors.grey)),
      ],
    );
  }
}

/// BI26112931: Docket's dashboard. The square is the engagements on the docket, how many are active beneath; beside
/// it QProw and XKeel (tap to open); the strip counts iArchitect, all projects and engagement roles; then each
/// engagement with its role, and the projects by family.
class DocketDashboard extends StatefulWidget {
  const DocketDashboard({super.key, this.onOpenSub});
  final void Function(int sub)? onOpenSub;

  @override
  State<DocketDashboard> createState() => _DocketDashboardState();
}

/// BI26122355: the overview leads with what needs him across every engagement, then the figures for all of them
/// together, then a card each. All of it from copies on the phone.
class _DocketDashboardState extends State<DocketDashboard> {
  Snapshot? _tide;
  ActivityTimer? _timer;
  final Map<String, (Snapshot?, Snapshot?)> _snaps = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_timer != null) return;
    _timer = ActivityTimerCard.of(context)..load();
    _tide = tideOverviewOf(context);
    _tide!.hydrate().then((_) => _tide!.ensureFresh(maxAge: const Duration(minutes: 15)));
  }

  /// Each engagement's rows and record, asked for once per visit.
  void _follow(List<DocketEngagement> all) {
    final store = AppScope.of(context).store;
    for (final e in all) {
      if (_snaps.containsKey(e.key)) continue;
      final pair = (e.work(store), e.registry(store));
      _snaps[e.key] = pair;
      for (final s in [pair.$1, pair.$2]) {
        s?.hydrate().then((_) => s.ensureFresh(maxAge: const Duration(minutes: 10)));
      }
    }
  }

  void _open(DocketEngagement e, EngagementTab tab) => Navigator.push(
      context, MaterialPageRoute<void>(builder: (_) => SecondaryScreen(title: e.name, child: EngagementView(engagement: e, initial: tab))));

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final onOpenSub = widget.onOpenSub;
    return ListenableBuilder(
      listenable: Listenable.merge([store.corporate, store.projects, store.circle, store.state]),
      builder: (context, _) {
        final all = docketEngagements(store.corporate.value);
        _follow(all);
        return ListenableBuilder(
          listenable: Listenable.merge([_tide, _timer, for (final p in _snaps.values) ...[?p.$1, ?p.$2]]),
          builder: (context, _) {
            final now = DateTime.now();
            final dash = ProjectsDash.from(fmt.lm(fmt.m(store.projects.value)['projects']));
            final families = {
              'QProw': dash.byCategory['Product'] ?? 0,
              'xKeel': dash.byCategory['Platform'] ?? 0,
              'iArc': dash.byCategory['Practice'] ?? 0,
              'Corporate': dash.byCategory['Corporate'] ?? 0,
            };
            final needs = <(DocketEngagement, Attention)>[];
            final open = <String, num>{}, hours = <String, num>{}, owed = <String, double>{};
            var mine = 0;
            final touches = <DateTime?>[];
            for (final e in all) {
              final snaps = _snaps[e.key];
              final work = WorkCount.from(openRows(snaps?.$1?.value).map(rowState));
              final money = EngagementMoney.from(fmt.lm(fmt.m(snaps?.$2?.value)['receivables']));
              final last = docketPeople(e, store.circle.value, now).map((p) => p.lastTouch).toList();
              final digest = EngagementDigest.from(e.key, circle: store.circle.value, state: store.state.value, now: now);
              touches.addAll(last);
              mine += work.mine;
              open[e.name] = work.total;
              hours[e.name] = engagementHours(_timer!, e).inMinutes;
              if (money.owed > 0) owed[money.currency] = (owed[money.currency] ?? 0) + money.owed;
              for (final a in attentionFor(
                  money: money, work: work, overduePeople: digest.overdue.length, cover: ContactCover.from(last, now), outreach: e.inTide ? OutreachStats.from(_tide!.value) : null)) {
                needs.add((e, a));
              }
            }
            needs.sort((a, b) => (b.$2.urgent ? 1 : 0) - (a.$2.urgent ? 1 : 0));
            final cover = ContactCover.from(touches, now);
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 96),
              child: SpaceDashboard(
                layout: DashLayout.banner,
                key: const Key('docket-dashboard'),
                hero: DashHero(
                  main: DashStat(label: 'Engagements', value: all.length.toDouble(), icon: Icons.handshake_rounded,
                      sub: all.isEmpty ? 'none on record yet' : all.map((e) => e.name).take(2).join(', ')),
                  second: DashStat(label: 'rows wait on you', value: mine.toDouble(), icon: Icons.front_hand_rounded, color: mine > 0 ? C.amber : C.text2),
                ),
                side: [
                  DashStat(label: 'People in touch', value: (cover.warm ?? 0).toDouble(), format: (v) => cover.warm == null ? '-' : '${v.round()}%',
                      sub: 'of ${cover.total}, last 30 days', icon: Icons.groups_rounded, color: C.cyan),
                  DashStat(label: 'Hours, 7 days', value: hours.values.fold<num>(0, (a, b) => a + b).toDouble(), format: dashMins, icon: Icons.timer_outlined, color: C.violet),
                ],
                tri: [
                  DashStat(label: 'open rows', value: open.values.fold<num>(0, (a, b) => a + b).toDouble(), color: C.text),
                  DashStat(label: 'products', value: families['QProw']!.toDouble(), color: C.greenBright, onTap: onOpenSub == null ? null : () => ShellJump.instance.goSpace('projects-product', 'Overview')),
                  DashStat(label: 'platforms', value: families['xKeel']!.toDouble(), color: C.violet, onTap: onOpenSub == null ? null : () => ShellJump.instance.goSpace('projects-platform', 'Overview')),
                ],
                blocks: [
                  if (needs.isNotEmpty)
                    DashBlock(
                      section: 'Needs you',
                      lead: true,
                      title: 'Across every engagement',
                      caption: owed.isEmpty ? null : 'Money late on ${owed.length == 1 ? 'one currency' : '${owed.length} currencies'}, amounts below.',
                      accent: C.amber,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        for (final (i, (e, a)) in needs.take(6).indexed)
                          AttentionLine(key: Key('docket-need-$i-${e.key}-${a.tab.name}'), title: a.text, sub: '${e.name}. ${a.why}', color: a.urgent ? C.amber : C.text3, onTap: () => _open(e, a.tab)),
                        for (final o in owed.entries)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: VeilText('Owed ${fmt.money(o.value, currency: o.key)}', style: T.w600(T.body2).copyWith(color: C.amber)),
                          ),
                      ]),
                    ),
                  // BI26121237 (Sconl, 12 Dec 2026): "in the docket overview, I want each engagement to have it's own
                  // dedicated card/tile". One tile per engagement: its name and role, what to follow up, due and open,
                  // tap for its workspace (BI26120613).
                  for (final e in all)
                    DashBlock(
                      title: e.name,
                      caption: e.role.isEmpty ? null : e.role,
                      accent: C.amber,
                      child: EngagementCard(engagement: e, bare: true),
                    ),
                  if (all.isEmpty)
                    DashBlock(
                      title: 'Engagements',
                      accent: C.amber,
                      child: Text('Engagements appear here from the career vault.', style: T.small.copyWith(color: C.text3)),
                    ),
                  if (open.values.any((v) => v > 0))
                    DashBlock(section: 'Load', title: 'Open work by engagement', accent: C.greenBright, child: DashBreakdown(items: open)),
                  if (hours.values.any((v) => v > 0))
                    DashBlock(title: 'Hours by engagement, 7 days', accent: C.violet, child: DashBreakdown(items: hours, format: dashMins)),
                  DashBlock(title: 'Projects by family', accent: const Color(0xFF58A6FF), child: DashBreakdown(items: families)),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

import 'package:flutter/material.dart';
import 'package:slate_ui/slate_ui.dart' show RowDetailScreen, RowSummary;

import '../../app_scope.dart';
import '../../services/slate_hub_client.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../widgets/common.dart';
import '../widgets/dashboard/space_dashboard.dart';

/// BI26121108 (Sconl, 11 Dec 2026: "architect, flesh out and build out the full iarchitect space"). iArchitect is
/// his practice (Judgment Systems: the nine practices in their branches, the enquiries and diagnostics that come to
/// them, the documents he shows, and the slate work that builds it), so the space reads every source that already has
/// a hub route: the sconl-practice engine (/api/practice/overview and /content), the leads funnel
/// (/api/practice/leads), slate rows of project `sconl` (/api/slate/rows) and the project's record
/// (/api/slate/docs/sconl.SESSION-RECORD.md). A source that does not answer says so; nothing is invented.

const architectProject = 'sconl';

/// One practice with its gate, as the engine reports it.
class ArchitectPractice {
  const ArchitectPractice({
    required this.slug,
    required this.name,
    required this.branch,
    required this.open,
    required this.leavesWithWork,
    required this.leavesNeeded,
    required this.offerDrafted,
    required this.leaves,
    this.publicCodex,
  });

  final String slug;
  final String name;
  final String branch;
  final bool open;
  final int leavesWithWork;
  final int leavesNeeded;
  final bool offerDrafted;
  final List<ArchitectLeaf> leaves;
  final int? publicCodex;

  bool get gateMet => leavesWithWork >= leavesNeeded && offerDrafted;
  int get works => leaves.fold(0, (a, l) => a + l.works);

  /// Gate progress, 0 to 1: leaves with a work count for most, the written offer for the last step.
  double get progress {
    final need = leavesNeeded <= 0 ? 3 : leavesNeeded;
    final leafPart = (leavesWithWork.clamp(0, need)) / need;
    return (leafPart * 0.75) + (offerDrafted ? 0.25 : 0);
  }

  /// Why it cannot open yet, in plain words, or '' when it can.
  String get blocker {
    final why = <String>[
      if (leavesWithWork < leavesNeeded) '$leavesWithWork of $leavesNeeded leaves have a work',
      if (!offerDrafted) 'the offer is not written',
    ];
    return why.join(' and ');
  }
}

class ArchitectLeaf {
  const ArchitectLeaf({required this.leaf, required this.name, required this.works, required this.visibility, this.titles = const [], this.consent});
  final String leaf;
  final String name;
  final int works;
  final String visibility;
  final List<String> titles;
  final String? consent;
}

const architectBranchLabels = {'architect': 'Architect', 'engineer': 'Engineer', 'designer': 'Designer'};

String architectBranchLabel(String b) => architectBranchLabels[b] ?? (b.isEmpty ? 'Practice' : '${b[0].toUpperCase()}${b.substring(1)}');

/// Parses the engine's overview and content into practices, leaves carrying their work titles and consent.
List<ArchitectPractice> parseArchitectPractices(Object? overview, Object? content) {
  final entries = fmt.lm(fmt.m(content)['entries']);
  return [
    for (final p in fmt.lm(fmt.m(overview)['practices']))
      () {
        final g = fmt.m(p['gate']);
        final slug = fmt.s(p['slug']);
        return ArchitectPractice(
          slug: slug,
          name: fmt.s(p['name']).isEmpty ? slug : fmt.s(p['name']),
          branch: fmt.s(p['branch']),
          open: fmt.s(p['status']) == 'open',
          leavesWithWork: fmt.i(g['leavesWithWork']),
          leavesNeeded: fmt.i(g['leavesNeeded'], 3),
          offerDrafted: g['offerDrafted'] == true,
          publicCodex: p['publicCodexEntries'] == null ? null : fmt.i(p['publicCodexEntries']),
          leaves: [
            for (final l in fmt.lm(p['leaves']))
              () {
                final e = entries.firstWhere((x) => fmt.s(x['practice']) == slug && fmt.s(x['leaf']) == fmt.s(l['leaf']), orElse: () => const {});
                return ArchitectLeaf(
                  leaf: fmt.s(l['leaf']),
                  name: fmt.s(l['name']).isEmpty ? fmt.s(l['leaf']) : fmt.s(l['name']),
                  works: fmt.i(l['works']),
                  visibility: fmt.s(l['visibility']).isEmpty ? 'no file' : fmt.s(l['visibility']),
                  titles: [for (final t in fmt.l(e['workTitles'])) fmt.s(t)],
                  consent: e['consent'] == null ? null : fmt.s(e['consent']),
                );
              }(),
          ],
        );
      }(),
  ];
}

/// Everything the Overview shows, built from whatever sources answered.
class ArchitectSummary {
  const ArchitectSummary({
    required this.practices,
    required this.funnel,
    required this.rows,
    required this.recordLead,
    required this.missing,
  });

  final List<ArchitectPractice>? practices;
  final Map<String, int>? funnel;
  final List<RowSummary>? rows;
  final String recordLead;
  final List<String> missing;

  int get openPractices => practices?.where((p) => p.open).length ?? 0;
  int get gatesMet => practices?.where((p) => !p.open && p.gateMet).length ?? 0;
  int get works => practices?.fold<int>(0, (a, p) => a + p.works) ?? 0;
  int get openRows => rows?.length ?? 0;
  Map<String, double> get rowsByType {
    final m = <String, double>{};
    for (final r in rows ?? const <RowSummary>[]) {
      m[r.type] = (m[r.type] ?? 0) + 1;
    }
    return m;
  }

  /// The practice closest to opening: highest gate progress among those not open.
  ArchitectPractice? get nextToOpen {
    final closed = (practices ?? const <ArchitectPractice>[]).where((p) => !p.open).toList()
      ..sort((a, b) => b.progress.compareTo(a.progress));
    return closed.isEmpty ? null : closed.first;
  }
}

/// The first paragraph of the record's newest Current State entry, stripped of markdown emphasis.
String architectRecordLead(String text) {
  final i = text.indexOf('## Current State');
  if (i < 0) return '';
  final body = text.substring(i + '## Current State'.length);
  for (final para in body.split(RegExp(r'\n\s*\n'))) {
    final p = para.trim();
    if (p.isEmpty || p.startsWith('*Replaced') || p.startsWith('---') || p.startsWith('#')) continue;
    final clean = p.replaceAll(RegExp(r'\*\*|\*|`'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.length > 420 ? '${clean.substring(0, 417).trimRight()}...' : clean;
  }
  return '';
}

Future<ArchitectSummary> loadArchitectSummary(BuildContext context) async {
  final api = AppScope.of(context).api;
  final missing = <String>[];
  Future<R?> tryGet<R>(String label, Future<R> Function() f) async {
    try {
      return await f();
    } catch (_) {
      missing.add(label);
      return null;
    }
  }

  final results = await Future.wait<Object?>([
    tryGet('practice engine', () async {
      final r = await Future.wait([api.getJson('/api/practice/overview'), api.getJson('/api/practice/content')]);
      return parseArchitectPractices(r[0], r[1]);
    }),
    tryGet('leads', () async {
      final d = fmt.m(await api.getJson('/api/practice/leads'));
      final t = fmt.m(fmt.m(d['funnel'])['total']);
      return {for (final k in ['enquiries', 'bookings', 'proposals', 'won', 'lost']) k: fmt.i(t[k])};
    }),
    tryGet('slate', () => HubSlateClient(api).rows(project: architectProject)),
    tryGet('record', () async => architectRecordLead(fmt.s(fmt.m(await api.getJson('/api/slate/docs/sconl.SESSION-RECORD.md'))['text']))),
  ]);
  return ArchitectSummary(
    practices: results[0] as List<ArchitectPractice>?,
    funnel: results[1] as Map<String, int>?,
    rows: (results[2] as List<RowSummary>?)?.where((r) => r.status != 'done' && r.status != 'shelved').toList(),
    recordLead: (results[3] as String?) ?? '',
    missing: missing,
  );
}

/// iArchitect > Overview: where the practice stands, what opens next, the funnel, and the work on slate.
class ArchitectOverview extends StatefulWidget {
  const ArchitectOverview({super.key, this.onOpenTab});

  /// Opens a sibling tab of the space (Practices 1, Enquiries 2, Documents 3).
  final void Function(int tab)? onOpenTab;

  @override
  State<ArchitectOverview> createState() => _ArchitectOverviewState();
}

class _ArchitectOverviewState extends State<ArchitectOverview> {
  Future<ArchitectSummary>? _f;

  @override
  Widget build(BuildContext context) {
    _f ??= loadArchitectSummary(context);
    return FutureBuilder<ArchitectSummary>(
      future: _f,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const Padding(padding: EdgeInsets.all(32), child: Center(child: MiniSpinner()));
        if (snap.hasError || snap.data == null) {
          return ErrorRetry('Could not load iArc', onRetry: () => setState(() => _f = null));
        }
        final s = snap.data!;
        final f = s.funnel;
        final next = s.nextToOpen;
        final total = s.practices?.length ?? 0;
        final tab = widget.onOpenTab;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (s.missing.isNotEmpty)
            Panel(
              margin: const EdgeInsets.only(bottom: Sz.cardGap),
              child: Row(children: [
                const Icon(Icons.cloud_off_rounded, size: 16, color: C.amber),
                const SizedBox(width: 8),
                Expanded(child: Text('Not answering: ${s.missing.join(', ')}. What did answer shows below.', style: T.small.copyWith(color: C.amber))),
                TextButton(onPressed: () => setState(() => _f = null), child: const Text('Retry')),
              ]),
            ),
          SpaceDashboard(
            layout: DashLayout.mirror,
            key: const Key('iarchitect-dashboard'),
            hero: DashHero(
              main: DashStat(
                label: 'Practices open',
                value: s.openPractices.toDouble(),
                icon: Icons.architecture_rounded,
                color: C.greenBright,
                sub: s.practices == null ? 'engine not answering' : 'of $total · ${s.gatesMet} ready to open',
                onTap: tab == null ? null : () => tab(1),
              ),
              second: DashStat(label: 'works on record', value: s.works.toDouble(), icon: Icons.collections_bookmark_rounded, color: C.amber),
            ),
            side: [
              DashStat(
                label: 'Enquiries',
                value: (f?['enquiries'] ?? 0).toDouble(),
                icon: Icons.mark_email_unread_rounded,
                color: C.cyan,
                sub: f == null ? 'leads not answering' : '${f['bookings']} diagnostics booked',
                onTap: tab == null ? null : () => tab(2),
              ),
              DashStat(
                label: 'Open slate rows',
                value: s.openRows.toDouble(),
                icon: Icons.view_kanban_rounded,
                color: C.violet,
                sub: s.rows == null ? 'slate not answering' : 'tap for the list',
                onTap: () => showDashDetail(context, 'Practice work on slate', (_) => const ArchitectWork()),
              ),
            ],
            tri: [
              DashStat(label: 'proposals', value: (f?['proposals'] ?? 0).toDouble(), color: C.cyan),
              DashStat(label: 'won', value: (f?['won'] ?? 0).toDouble(), color: C.greenBright),
              DashStat(label: 'lost', value: (f?['lost'] ?? 0).toDouble(), color: C.red),
            ],
            blocks: [
              DashBlock(
                title: 'Next to open',
                accent: C.greenBright,
                caption: next == null ? null : architectBranchLabel(next.branch),
                onTap: tab == null ? null : () => tab(1),
                child: next == null
                    ? Text(s.practices == null ? 'The practice engine did not answer.' : 'Every practice is open.', style: T.small)
                    : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(next.name, style: T.w600(T.body2)),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(value: next.progress, minHeight: 6, backgroundColor: C.bgRaised, color: C.greenBright),
                        ),
                        const SizedBox(height: 8),
                        Text(next.gateMet ? 'Gate met, ready to open.' : 'Cannot open yet: ${next.blocker}.', style: T.small.copyWith(color: C.text2)),
                      ]),
              ),
              DashBlock(
                title: 'Practices by branch',
                accent: C.amber,
                child: s.practices == null || s.practices!.isEmpty
                    ? Text('No practices reported yet.', style: T.small)
                    : DashBreakdown(items: {
                        for (final b in {for (final p in s.practices!) p.branch})
                          architectBranchLabel(b): s.practices!.where((p) => p.branch == b).length.toDouble(),
                      }),
              ),
              DashBlock(
                title: 'Work on slate',
                accent: C.violet,
                onTap: () => showDashDetail(context, 'Practice work on slate', (_) => const ArchitectWork()),
                child: s.rows == null
                    ? Text('Slate did not answer.', style: T.small)
                    : s.rows!.isEmpty
                        ? Text('No open rows for the practice.', style: T.small)
                        : DashBreakdown(items: s.rowsByType),
              ),
              if (s.recordLead.isNotEmpty)
                DashBlock(
                  title: 'Latest on the record',
                  accent: C.cyan,
                  child: Text(s.recordLead, key: const Key('iarchitect-record'), style: T.small.copyWith(color: C.text2, height: 1.45)),
                ),
            ],
          ),
        ]);
      },
    );
  }
}

/// iArchitect > Practices: each branch, each practice with its gate, and its leaves with works and visibility.
class ArchitectPractices extends StatefulWidget {
  const ArchitectPractices({super.key});

  @override
  State<ArchitectPractices> createState() => _ArchitectPracticesState();
}

class _ArchitectPracticesState extends State<ArchitectPractices> {
  Future<List<ArchitectPractice>>? _f;

  Future<List<ArchitectPractice>> _load() async {
    final api = AppScope.of(context).api;
    final r = await Future.wait([api.getJson('/api/practice/overview'), api.getJson('/api/practice/content')]);
    return parseArchitectPractices(r[0], r[1]);
  }

  @override
  Widget build(BuildContext context) {
    _f ??= _load();
    return FutureBuilder<List<ArchitectPractice>>(
      future: _f,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const Padding(padding: EdgeInsets.all(32), child: Center(child: MiniSpinner()));
        if (snap.hasError) {
          return ErrorRetry('The practice engine did not answer. No numbers are shown rather than guessed ones.', onRetry: () => setState(() => _f = null));
        }
        final ps = snap.data ?? const [];
        if (ps.isEmpty) return const EmptyState('No practices yet', 'They appear as the practice engine reports them.', icon: Icons.architecture_rounded);
        final branches = [for (final b in {for (final p in ps) p.branch}) b];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final b in branches) ...[
            SectionLabel(
              architectBranchLabel(b),
              trailing: Text('${ps.where((p) => p.branch == b && p.open).length} open of ${ps.where((p) => p.branch == b).length}', style: T.tiny.copyWith(color: C.text3)),
            ),
            for (final p in ps.where((p) => p.branch == b)) _PracticeCard(p: p),
            const SizedBox(height: 8),
          ],
        ]);
      },
    );
  }
}

class _PracticeCard extends StatelessWidget {
  const _PracticeCard({required this.p});
  final ArchitectPractice p;

  @override
  Widget build(BuildContext context) {
    final color = p.open ? C.greenBright : p.gateMet ? C.amber : C.text3;
    return Panel(
      margin: const EdgeInsets.only(bottom: Sz.cardGap),
      padding: EdgeInsets.zero,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: Key('practice-${p.slug}'),
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          title: Text(p.name, style: T.w600(T.body2)),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(value: p.open ? 1 : p.progress, minHeight: 4, backgroundColor: C.bgRaised, color: color),
              ),
              const SizedBox(height: 6),
              Text(
                p.open ? 'Open · ${fmt.plural(p.works, 'work')}' : p.gateMet ? 'Gate met, ready to open' : 'Cannot open yet: ${p.blocker}',
                style: T.tiny.copyWith(color: C.text3),
              ),
            ]),
          ),
          trailing: Badge2(p.open ? 'open' : 'closed', color: p.open ? C.greenBg : C.bgRaised, textColor: color),
          children: [
            for (final l in p.leaves)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(l.name, style: T.small.copyWith(color: C.text))),
                    Text('${fmt.plural(l.works, 'work')} · ${l.visibility}${l.consent == null ? '' : ' · consent ${l.consent}'}', style: T.tiny.copyWith(color: C.text3)),
                  ]),
                  if (l.titles.isNotEmpty) Text(l.titles.join(' · '), style: T.tiny.copyWith(color: C.text2)),
                ]),
              ),
            if (p.publicCodex != null)
              Padding(padding: const EdgeInsets.only(top: 10), child: Text('Public Codex entries: ${p.publicCodex}', style: T.tiny.copyWith(color: C.text3))),
          ],
        ),
      ),
    );
  }
}

/// iArchitect's work list (Overview > Work on slate): the practice's open slate rows, grouped by type, each opening its row.
class ArchitectWork extends StatefulWidget {
  const ArchitectWork({super.key});

  @override
  State<ArchitectWork> createState() => _ArchitectWorkState();
}

const _typeOrder = ['plan', 'build', 'work', 'content', 'light', 'manual'];
const _typeLabels = {'plan': 'Plan', 'build': 'Build', 'work': 'Work', 'content': 'Content', 'light': 'Light', 'manual': 'Your hands'};

/// Open rows grouped by type in the working order, each group by priority.
List<MapEntry<String, List<RowSummary>>> groupArchitectRows(List<RowSummary> rows) {
  final g = <String, List<RowSummary>>{};
  for (final r in rows) {
    if (r.status == 'done' || r.status == 'shelved') continue;
    (g[r.type] ??= []).add(r);
  }
  for (final l in g.values) {
    l.sort((a, b) => (a.priority ?? 9).compareTo(b.priority ?? 9));
  }
  final keys = g.keys.toList()
    ..sort((a, b) {
      final ia = _typeOrder.indexOf(a), ib = _typeOrder.indexOf(b);
      return (ia < 0 ? 99 : ia).compareTo(ib < 0 ? 99 : ib);
    });
  return [for (final k in keys) MapEntry(k, g[k]!)];
}

class _ArchitectWorkState extends State<ArchitectWork> {
  Future<List<RowSummary>>? _f;

  void _open(RowSummary r) {
    final app = AppScope.of(context);
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => RowDetailScreen(client: HubSlateClient(app.api), stepUp: passkeyWriteStepUp(app.api, app.session.passkeys), id: r.id, project: r.project),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _f ??= HubSlateClient(AppScope.of(context).api).rows(project: architectProject);
    return FutureBuilder<List<RowSummary>>(
      future: _f,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const Padding(padding: EdgeInsets.all(32), child: Center(child: MiniSpinner()));
        if (snap.hasError) return ErrorRetry('Slate did not answer', onRetry: () => setState(() => _f = null));
        final groups = groupArchitectRows(snap.data ?? const []);
        if (groups.isEmpty) return const EmptyState('No open work', 'Rows for the practice appear here as they are filed in slate.', icon: Icons.view_kanban_rounded);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final g in groups) ...[
            SectionLabel(_typeLabels[g.key] ?? g.key, trailing: Text('${g.value.length}', style: T.tiny.copyWith(color: C.text3))),
            for (final r in g.value)
              Panel(
                margin: const EdgeInsets.only(bottom: Sz.cardGap),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: InkWell(
                  key: Key('iarchitect-row-${r.id}'),
                  onTap: () => _open(r),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text)),
                        const SizedBox(height: 3),
                        Text(
                          [r.id, if (r.gate != null && r.gate!.isNotEmpty) 'waits on ${r.gate}', if (r.isClaimed) 'in progress', r.status].join(' · '),
                          style: T.tiny.copyWith(color: C.text3),
                        ),
                      ]),
                    ),
                    const Icon(Icons.chevron_right_rounded, size: 18, color: C.text3),
                  ]),
                ),
              ),
            const SizedBox(height: 6),
          ],
        ]);
      },
    );
  }
}

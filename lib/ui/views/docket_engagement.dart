/// BI26120613 (Sconl, 6 and 10 Dec 2026: "Use all knowledge you have about my engagement to populate the docket view,
/// design the interface well and it has to be powerful and actually useful."): one workspace per engagement (wabba,
/// viva), built from what the phone already holds, so it works offline from the last sync:
///  - follow-ups: the people tagged with the engagement in circle, overdue first, then this week;
///  - tasks and reminders: open scope tasks naming the engagement, by due date;
///  - documents: hold files naming the engagement (the offer sheets, briefs and reports), PDFs drawn in the preview,
///    with Open, Save to phone and a 24 h share link;
///  - everyone else on the engagement, by circle.
/// BI26121106 (Sconl, 11 Dec 2026: "Why do we still have no work, no engagement and no people on record yet we have a
/// lot of coverage for WABBA? Have it pulled, built and rendered well."): the work is slate's rows for the engagement's
/// project (tasks retired from scope into slate, so scope's task list is empty), and the key people, decisions and
/// risks come from the career registry's detail when the engagement is on it.
/// Nothing here names a person or a deal: the facts come from his own data, never from this public repo.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:slate_ui/slate_ui.dart' show RowDetailScreen;

import '../../app_scope.dart';
import '../../data/hold_data.dart';
import '../../data/store.dart' show Store, Snapshot;
import '../../services/slate_hub_client.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../shell.dart' show SecondaryScreen;
import '../widgets/privacy_veil.dart';
import '../widgets/common.dart';
import 'hold_space.dart' show openHoldEntry;
import 'circle.dart' show CircleView;
import 'social.dart';

/// An engagement on the docket: [key] is the word his records tag it with.
class DocketEngagement {
  const DocketEngagement(this.key, this.name, {this.role = '', this.corporateId = '', String? slateProject})
      : slateProject = slateProject ?? key;
  final String key;
  final String name;
  final String role;
  /// The career registry's id for it (/api/corporate/detail?id=), empty when the registry does not list it.
  final String corporateId;
  /// The slate project its work lives in.
  final String slateProject;

  /// slate's rows for the engagement, value order (first page).
  Snapshot work(Store store) => store.detail('slaterows', slateProject, '/api/slate/rows?project=${Uri.encodeQueryComponent(slateProject)}');

  /// The registry detail (people, decisions, risks), or null when the registry does not list it.
  Snapshot? registry(Store store) =>
      corporateId.isEmpty ? null : store.detail('corporate', corporateId, '/api/corporate/detail?id=${Uri.encodeQueryComponent(corporateId)}');
}

/// BI26121324: the balance still owed across an engagement's receivables (`[{month, fee, paid, paidOn, note}]`), in
/// words. Amounts come from the registry's data on the server, never from this public code.
String receivablesOutstanding(List<Map<String, dynamic>> rows) {
  var owed = 0.0;
  var cur = 'KES';
  for (final r in rows) {
    final fee = fmt.d(r['fee']), paid = fmt.d(r['paid']);
    if (fee > paid) owed += fee - paid;
    if (fmt.s(r['currency']).isNotEmpty) cur = fmt.s(r['currency']);
  }
  return owed <= 0 ? 'settled' : '${fmt.money(owed, currency: cur)} outstanding';
}

/// One line per month: the fee, what was paid and when, and the balance.
class ReceivablesTable extends StatelessWidget {
  const ReceivablesTable({super.key, required this.rows});
  final List<Map<String, dynamic>> rows;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(fmt.s(r['month']), style: T.body2.copyWith(color: C.text)),
                  Text(
                    [
                      'fee ${fmt.money(r['fee'], currency: fmt.s(r['currency']).isEmpty ? 'KES' : fmt.s(r['currency']))}',
                      if (fmt.d(r['paid']) > 0) 'paid ${fmt.money(r['paid'], currency: fmt.s(r['currency']).isEmpty ? 'KES' : fmt.s(r['currency']))}${fmt.s(r['paidOn']).isEmpty ? '' : ' on ${fmt.s(r['paidOn'])}'}',
                      if (fmt.s(r['note']).isNotEmpty) fmt.s(r['note']),
                    ].join(' · '),
                    style: T.small.copyWith(color: C.text3),
                  ),
                ]),
              ),
              Builder(builder: (_) {
                final bal = fmt.d(r['fee']) - fmt.d(r['paid']);
                return VeilText(bal <= 0 ? 'paid' : fmt.money(bal, currency: fmt.s(r['currency']).isEmpty ? 'KES' : fmt.s(r['currency'])),
                    key: Key('receivable-${fmt.s(r['month'])}'),
                    style: T.mono.copyWith(color: bal <= 0 ? C.greenBright : C.amber));
              }),
            ]),
          ),
      ]);
}

/// The open rows in a slate rows answer, as plain maps (id, project, type, subset, title, status).
List<Map<String, dynamic>> openRows(Object? v) {
  final m = v is List ? {'rows': v} : fmt.m(v);
  return [
    for (final r in fmt.lm(m['rows']))
      if (!const {'done', 'shelved'}.contains(fmt.s(r['effectiveStatus']).isNotEmpty ? fmt.s(r['effectiveStatus']) : fmt.s(r['status']))) r,
  ];
}

/// Plain words for a row's state.
String rowState(Map<String, dynamic> r) {
  final st = fmt.s(r['effectiveStatus']).isNotEmpty ? fmt.s(r['effectiveStatus']) : fmt.s(r['status']);
  final gate = fmt.lm(r['blockedOn']).isEmpty ? fmt.s((r['blockedOn'] is List && (r['blockedOn'] as List).isNotEmpty) ? (r['blockedOn'] as List).first : '') : '';
  if (st == 'blocked') {
    final on = r['blockedOn'] is List ? (r['blockedOn'] as List).map((e) => '$e').join(', ') : gate;
    return on.contains('sconl:') ? 'waits on you' : 'blocked';
  }
  if (st == 'claimed' || fmt.s(r['claimedBy']).isNotEmpty) return 'in progress';
  return st.isEmpty ? 'ready' : st;
}

const _typeWord = {'build': 'Build', 'work': 'Work', 'plan': 'Plan', 'light': 'Light', 'content': 'Content', 'manual': 'Your hands'};
String rowTypeWord(Map<String, dynamic> r) => _typeWord[fmt.s(r['type'])] ?? fmt.s(r['type']);

/// Opens one slate row on the phone.
void openSlateRow(BuildContext context, Map<String, dynamic> r) {
  final app = AppScope.of(context);
  Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => RowDetailScreen(
          client: HubSlateClient(app.api),
          stepUp: passkeyWriteStepUp(app.api, app.session.passkeys),
          id: fmt.s(r['id']),
          project: fmt.s(r['project']).isEmpty ? '_' : fmt.s(r['project'])),
    ),
  );
}

/// One slate row as a list line: type, title, state.
class SlateRowTile extends StatelessWidget {
  const SlateRowTile(this.row, {super.key});
  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    final state = rowState(row);
    final mine = state == 'waits on you';
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: SizedBox(
        width: 64,
        child: Text(rowTypeWord(row), style: T.small.copyWith(color: C.text3)),
      ),
      title: Text(fmt.s(row['title']), style: T.body2.copyWith(color: C.text), maxLines: 3, overflow: TextOverflow.ellipsis),
      subtitle: Text([fmt.s(row['id']), if (fmt.s(row['subset']).isNotEmpty) fmt.s(row['subset'])].join(' · '),
          style: T.small.copyWith(color: C.text3)),
      trailing: Text(state, style: T.small.copyWith(color: mine ? C.amber : (state == 'in progress' ? C.green : C.text2))),
      onTap: () => openSlateRow(context, row),
    );
  }
}

/// The engagements always on the docket, plus any the career registry (/api/corporate) adds.
List<DocketEngagement> docketEngagements(Object? corporate) {
  final out = <DocketEngagement>[
    const DocketEngagement('wabba', 'WABBA Global'),
    const DocketEngagement('viva', 'Viva Valentia'),
  ];
  final reg = fmt.lm(fmt.m(corporate)['engagements']).where((e) => fmt.s(e['status']).toLowerCase() != 'disabled' && !fmt.s(e['id']).startsWith('_'));
  for (final e in reg) {
    final name = fmt.s(e['name']);
    final rawId = fmt.s(e['id']);
    final id = rawId.toLowerCase();
    if (name.isEmpty) continue;
    final i = out.indexWhere((d) => id.contains(d.key) || name.toLowerCase().contains(d.key));
    if (i >= 0) {
      // The first registry entry for an engagement wins; an active one replaces it.
      if (out[i].corporateId.isEmpty || e['active'] == true) {
        out[i] = DocketEngagement(out[i].key, out[i].name,
            role: fmt.s(e['role']).isNotEmpty ? fmt.s(e['role']) : out[i].role, corporateId: rawId, slateProject: out[i].slateProject);
      }
    } else {
      out.add(DocketEngagement(id.isEmpty ? name.toLowerCase() : id, name, role: fmt.s(e['role']), corporateId: rawId));
    }
  }
  return out;
}

bool _mentions(String hay, String key) => RegExp('\\b${RegExp.escape(key)}', caseSensitive: false).hasMatch(hay);

/// One person on the engagement with their follow-up state.
class EngagementPerson {
  const EngagementPerson(this.raw, this.dueIn);
  final Map<String, dynamic> raw;
  final int? dueIn;
  String get name => fmt.s(raw['NAME']).isNotEmpty ? fmt.s(raw['NAME']) : fmt.s(raw['ID']);
  String get role => [fmt.s(raw['ROLE']), fmt.s(raw['ORG'])].where((x) => x.isNotEmpty && x != '-').join(' · ');
  String get ring => fmt.s(raw['CIRCLE']).trim();
}

/// Everything the workspace shows, worked out from the snapshots.
class EngagementDigest {
  const EngagementDigest({
    required this.overdue,
    required this.thisWeek,
    required this.others,
    required this.tasks,
  });
  final List<EngagementPerson> overdue;
  final List<EngagementPerson> thisWeek;
  final List<EngagementPerson> others;
  final List<Map<String, dynamic>> tasks;

  int get people => overdue.length + thisWeek.length + others.length;
  int get overdueTasks => tasks.where((t) => (_taskDueIn(t, DateTime.now()) ?? 0) < 0).length;

  static EngagementDigest from(String key, {required Object? circle, required Object? state, required DateTime now}) {
    final overdue = <EngagementPerson>[], week = <EngagementPerson>[], rest = <EngagementPerson>[];
    for (final p in fmt.lm(fmt.m(circle)['people'])) {
      final tags = '${fmt.s(p['GROUP'])} ${fmt.s(p['CIRCLE'])} ${fmt.s(p['ORG'])} ${fmt.s(p['TAGS'])}';
      if (!_mentions(tags, key)) continue;
      final d = SocialView.dueInOf(p, now);
      final ep = EngagementPerson(p, d);
      if (d != null && d <= 0) {
        overdue.add(ep);
      } else if (d != null && d <= 7) {
        week.add(ep);
      } else {
        rest.add(ep);
      }
    }
    overdue.sort((a, b) => a.dueIn!.compareTo(b.dueIn!));
    week.sort((a, b) => a.dueIn!.compareTo(b.dueIn!));
    rest.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final tasks = fmt.lm(fmt.m(state)['tasks']).where((t) {
      if (fmt.s(t['STATUS']).toLowerCase() == 'done') return false;
      return _mentions('${fmt.s(t['TAG'])} ${fmt.s(t['TITLE'])} ${fmt.s(t['PROJECT'])}', key);
    }).toList()
      ..sort((a, b) {
        final da = _taskDueIn(a, now), db = _taskDueIn(b, now);
        if (da == null && db == null) return fmt.s(a['TITLE']).compareTo(fmt.s(b['TITLE']));
        if (da == null) return 1;
        if (db == null) return -1;
        return da.compareTo(db);
      });
    return EngagementDigest(overdue: overdue, thisWeek: week, others: rest, tasks: tasks);
  }
}

int? _taskDueIn(Map<String, dynamic> t, DateTime now) {
  final d = DateTime.tryParse(fmt.s(t['DUE_DATE']));
  if (d == null) return null;
  return DateTime(d.year, d.month, d.day).difference(DateTime(now.year, now.month, now.day)).inDays;
}

String dueWords(int? d) {
  if (d == null) return 'no date';
  if (d < 0) return '${-d} d overdue';
  if (d == 0) return 'due today';
  if (d == 1) return 'tomorrow';
  return 'in $d d';
}

/// The Docket card for one engagement: the counts he acts on, tap for the workspace.
class EngagementCard extends StatelessWidget {
  const EngagementCard({super.key, required this.engagement, this.bare = false});
  final DocketEngagement engagement;

  /// BI26121237: inside its own Docket tile, which already names it; the card drops its name row and its panel.
  final bool bare;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    return ListenableBuilder(
      listenable: Listenable.merge([store.circle, store.state]),
      builder: (context, _) {
        final d = EngagementDigest.from(engagement.key, circle: store.circle.value, state: store.state.value, now: DateTime.now());
        void open() => Navigator.push(
            context,
            MaterialPageRoute<void>(
                builder: (_) => SecondaryScreen(title: engagement.name, child: EngagementView(engagement: engagement))));
        final pills = Wrap(spacing: 6, runSpacing: 6, children: [
              Pill('${d.overdue.length} to follow up', color: d.overdue.isEmpty ? C.text3 : C.amber),
              Pill('${d.thisWeek.length} this week', color: C.text2),
              Pill('${d.tasks.length} open tasks', color: d.overdueTasks > 0 ? C.amber : C.text2),
              Pill('${d.people} people', color: C.text3),
            ]);
        if (bare) {
          return InkWell(
            key: Key('docket-tile-${engagement.key}'),
            onTap: open,
            child: Row(children: [Expanded(child: pills), const Icon(Icons.chevron_right_rounded, color: C.text3, size: 18)]),
          );
        }
        return Panel(
          margin: const EdgeInsets.only(bottom: Sz.cardGap),
          onTap: open,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(engagement.name, style: T.w600(T.body2.copyWith(color: C.text)))),
              const Icon(Icons.chevron_right_rounded, color: C.text3, size: 18),
            ]),
            if (engagement.role.isNotEmpty) Text(engagement.role, style: T.small.copyWith(color: C.text3)),
            const SizedBox(height: 8),
            pills,
          ]),
        );
      },
    );
  }
}

/// One engagement, in full.
class EngagementView extends StatefulWidget {
  const EngagementView({super.key, required this.engagement, this.holdApi});
  final DocketEngagement engagement;
  final HoldApi? holdApi;

  @override
  State<EngagementView> createState() => _EngagementViewState();
}

class _EngagementViewState extends State<EngagementView> {
  HoldApi? _hold;
  List<HoldEntry>? _files;
  String? _filesError;
  Snapshot? _work;
  Snapshot? _registry;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hold == null) {
      final app = AppScope.of(context);
      _hold = widget.holdApi ?? HttpHoldApi(app.api);
      _work = widget.engagement.work(app.store);
      _registry = widget.engagement.registry(app.store);
      for (final s in [_work, _registry]) {
        if (s != null) s.hydrate().then((_) => s.refresh());
      }
      _loadFiles();
    }
  }

  Future<void> _loadFiles() async {
    try {
      final hits = await _hold!.search(widget.engagement.key, limit: 60);
      final files = hits.where((e) => !e.isFolder && !e.trashed).toList()
        ..sort((a, b) {
          final pa = a.kind == 'pdf' ? 0 : 1, pb = b.kind == 'pdf' ? 0 : 1;
          if (pa != pb) return pa - pb;
          return (b.modified ?? DateTime(0)).compareTo(a.modified ?? DateTime(0));
        });
      if (mounted) setState(() => _files = files);
    } catch (e) {
      if (mounted) setState(() => _filesError = e is HoldException ? e.message : 'hold could not be reached');
    }
  }

  Future<void> _share(HoldEntry e) async {
    try {
      final s = await _hold!.share(e.path);
      await Clipboard.setData(ClipboardData(text: s.url));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Link copied, expires ${fmt.fullDate(s.expires)}')));
      }
    } on HoldException catch (x) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(x.message)));
    }
  }

  void _openPerson(EngagementPerson p) => Navigator.push(
      context,
      MaterialPageRoute<void>(
          builder: (_) => SecondaryScreen(
              title: 'Circle',
              child: SingleChildScrollView(padding: const EdgeInsets.all(14), child: CircleView(ring: p.ring)))));

  Widget _personRow(EngagementPerson p, {bool due = false}) => ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(p.name, style: T.body2.copyWith(color: C.text)),
        subtitle: p.role.isEmpty ? null : Text(p.role, style: T.small.copyWith(color: C.text3)),
        trailing: due
            ? Text(dueWords(p.dueIn), style: T.small.copyWith(color: (p.dueIn ?? 1) <= 0 ? C.amber : C.text2))
            : null,
        onTap: () => _openPerson(p),
      );

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    return ListenableBuilder(
      listenable: Listenable.merge([store.circle, store.state, ?_work, ?_registry]),
      builder: (context, _) {
        final now = DateTime.now();
        final work = openRows(_work?.value);
        final mineFirst = [...work]..sort((a, b) => (rowState(a) == 'waits on you' ? 0 : 1) - (rowState(b) == 'waits on you' ? 0 : 1));
        final reg = fmt.m(_registry?.value);
        final regPeople = fmt.lm(reg['people']);
        final decisions = fmt.lm(reg['decisions']);
        final risks = fmt.lm(reg['risks']);
        final d = EngagementDigest.from(widget.engagement.key, circle: store.circle.value, state: store.state.value, now: now);
        final files = _files;
        return RefreshIndicator(
          onRefresh: () async {
            await Future.wait([store.circle.refresh(), store.state.refresh(), if (_work != null) _work!.refresh(), if (_registry != null) _registry!.refresh()]);
            await _loadFiles();
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 96),
            children: [
              Wrap(spacing: 6, runSpacing: 6, children: [
                Pill('${d.overdue.length} to follow up', color: d.overdue.isEmpty ? C.text3 : C.amber),
                Pill('${d.thisWeek.length} this week', color: C.text2),
                Pill('${work.length} open rows', color: C.text2),
                Pill('${d.tasks.length} open tasks', color: C.text2),
                Pill('${d.people + regPeople.length} people', color: C.text3),
                Pill('${files?.length ?? 0} documents', color: C.text3),
              ]),
              const SizedBox(height: 14),
              SectionLabel('The work (${work.length} open in slate)'),
              Panel(
                child: _work?.value == null
                    ? (_work?.error != null
                        ? Text('slate could not be reached: ${_work!.error}', style: T.small.copyWith(color: C.text3))
                        : const Padding(padding: EdgeInsets.all(8), child: Center(child: MiniSpinner())))
                    : work.isEmpty
                        ? Text('No open slate row for ${widget.engagement.name}.', style: T.small.copyWith(color: C.text3))
                        : Column(children: [
                            for (final r in mineFirst.take(15)) SlateRowTile(r),
                            if (work.length > 15)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text('and ${work.length - 15} more in xSlate', style: T.small.copyWith(color: C.text3)),
                              ),
                          ]),
              ),
              if (regPeople.isNotEmpty) ...[
                const SizedBox(height: 12),
                SectionLabel('Key people (${regPeople.length})'),
                Panel(
                  child: Column(children: [
                    for (final p in regPeople)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(fmt.s(p['name']), style: T.body2.copyWith(color: C.text)),
                        subtitle: fmt.s(p['role']).isEmpty ? null : Text(fmt.s(p['role']), style: T.small.copyWith(color: C.text3)),
                      ),
                  ]),
                ),
              ],
              // BI26121324 (Sconl, 13 Dec 2026: "About what wabba owes me, have it documented in my entities or
              // engagements information"): the registry's receivables, month by month, veiled like every amount.
              if (fmt.lm(reg['receivables']).isNotEmpty) ...[
                const SizedBox(height: 12),
                SectionLabel('Owed to you · ${receivablesOutstanding(fmt.lm(reg['receivables']))}'),
                Veiled(child: Panel(child: ReceivablesTable(rows: fmt.lm(reg['receivables'])))),
              ],
              if (decisions.isNotEmpty || risks.isNotEmpty) ...[
                const SizedBox(height: 12),
                const SectionLabel('Decisions and risks'),
                Panel(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (final x in decisions) KvRow('Decision', fmt.s(x['title'])),
                    for (final x in risks) KvRow('Risk', fmt.s(x['title'])),
                  ]),
                ),
              ],
              const SizedBox(height: 12),
              const SectionLabel('Follow up now'),
              Panel(
                child: d.overdue.isEmpty
                    ? Text('Nobody is due a touch.', style: T.small.copyWith(color: C.text3))
                    : Column(children: [for (final p in d.overdue) _personRow(p, due: true)]),
              ),
              if (d.thisWeek.isNotEmpty) ...[
                const SizedBox(height: 12),
                const SectionLabel('Coming up this week'),
                Panel(child: Column(children: [for (final p in d.thisWeek) _personRow(p, due: true)])),
              ],
              const SizedBox(height: 12),
              const SectionLabel('Tasks and reminders'),
              Panel(
                child: d.tasks.isEmpty
                    ? Text('No open task names this engagement.', style: T.small.copyWith(color: C.text3))
                    : Column(children: [
                        for (final t in d.tasks)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(fmt.s(t['TITLE']), style: T.body2.copyWith(color: C.text)),
                            trailing: Text(dueWords(_taskDueIn(t, now)),
                                style: T.small.copyWith(color: (_taskDueIn(t, now) ?? 1) < 0 ? C.amber : C.text3)),
                          ),
                      ]),
              ),
              const SizedBox(height: 12),
              const SectionLabel('Documents'),
              Panel(
                child: files == null
                    ? (_filesError != null
                        ? Text(_filesError!, style: T.small.copyWith(color: C.text3))
                        : const Padding(padding: EdgeInsets.all(8), child: Center(child: MiniSpinner())))
                    : files.isEmpty
                        ? Text('No file in hold names this engagement yet.', style: T.small.copyWith(color: C.text3))
                        : Column(children: [
                            for (final f in files)
                              ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(f.kind == 'pdf' ? Icons.picture_as_pdf_rounded : Icons.insert_drive_file_rounded,
                                    color: f.kind == 'pdf' ? C.amber : C.text3, size: 20),
                                title: Text(f.name, style: T.body2.copyWith(color: C.text), maxLines: 2, overflow: TextOverflow.ellipsis),
                                subtitle: Text(
                                    [if (f.modified != null) fmt.fullDate(f.modified!), fmt.bytesLabel(f.size)].join(' · '),
                                    style: T.small.copyWith(color: C.text3)),
                                trailing: IconButton(
                                  tooltip: 'Share link (24 h)',
                                  icon: const Icon(Icons.ios_share_rounded, size: 18, color: C.text2),
                                  onPressed: () => _share(f),
                                ),
                                onTap: () => openHoldEntry(context, _hold!, f),
                              ),
                          ]),
              ),
              if (d.others.isNotEmpty) ...[
                const SizedBox(height: 12),
                SectionLabel('Everyone on it (${d.others.length})'),
                Panel(child: Column(children: [for (final p in d.others) _personRow(p)])),
              ],
            ],
          ),
        );
      },
    );
  }
}

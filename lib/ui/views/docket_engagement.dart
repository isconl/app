/// BI26120613 (Sconl, 6 and 10 Dec 2026: "Use all knowledge you have about my engagement to populate the docket view,
/// design the interface well and it has to be powerful and actually useful."): one workspace per engagement (wabba,
/// viva), built from what the phone already holds, so it works offline from the last sync:
///  - follow-ups: the people tagged with the engagement in circle, overdue first, then this week;
///  - tasks and reminders: open scope tasks naming the engagement, by due date;
///  - documents: hold files naming the engagement (the offer sheets, briefs and reports), PDFs drawn in the preview,
///    with Open, Save to phone and a 24 h share link;
///  - everyone else on the engagement, by circle.
/// Nothing here names a person or a deal: the facts come from his own data, never from this public repo.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../../app_scope.dart';
import '../../data/hold_data.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../shell.dart' show SecondaryScreen;
import '../widgets/common.dart';
import 'hold_space.dart' show openHoldEntry;
import 'circle.dart' show CircleView;
import 'social.dart';

/// An engagement on the docket: [key] is the word his records tag it with.
class DocketEngagement {
  const DocketEngagement(this.key, this.name, {this.role = ''});
  final String key;
  final String name;
  final String role;
}

/// The engagements always on the docket, plus any the career registry (/api/corporate) adds.
List<DocketEngagement> docketEngagements(Object? corporate) {
  final out = <DocketEngagement>[
    const DocketEngagement('wabba', 'WABBA Global'),
    const DocketEngagement('viva', 'Viva Valentia'),
  ];
  for (final e in fmt.lm(fmt.m(corporate)['engagements'])) {
    final name = fmt.s(e['name']);
    final id = fmt.s(e['id']).toLowerCase();
    if (name.isEmpty) continue;
    final i = out.indexWhere((d) => id.contains(d.key) || name.toLowerCase().contains(d.key));
    if (i >= 0) {
      out[i] = DocketEngagement(out[i].key, out[i].name, role: fmt.s(e['role']));
    } else {
      out.add(DocketEngagement(id.isEmpty ? name.toLowerCase() : id, name, role: fmt.s(e['role'])));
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
  const EngagementCard({super.key, required this.engagement});
  final DocketEngagement engagement;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    return ListenableBuilder(
      listenable: Listenable.merge([store.circle, store.state]),
      builder: (context, _) {
        final d = EngagementDigest.from(engagement.key, circle: store.circle.value, state: store.state.value, now: DateTime.now());
        return Panel(
          margin: const EdgeInsets.only(bottom: 10),
          onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                  builder: (_) => SecondaryScreen(title: engagement.name, child: EngagementView(engagement: engagement)))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(engagement.name, style: T.w600(T.body2.copyWith(color: C.text)))),
              const Icon(Icons.chevron_right_rounded, color: C.text3, size: 18),
            ]),
            if (engagement.role.isNotEmpty) Text(engagement.role, style: T.small.copyWith(color: C.text3)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              Pill('${d.overdue.length} to follow up', color: d.overdue.isEmpty ? C.text3 : C.amber),
              Pill('${d.thisWeek.length} this week', color: C.text2),
              Pill('${d.tasks.length} open tasks', color: d.overdueTasks > 0 ? C.amber : C.text2),
              Pill('${d.people} people', color: C.text3),
            ]),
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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hold == null) {
      _hold = widget.holdApi ?? HttpHoldApi(AppScope.of(context).api);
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
      listenable: Listenable.merge([store.circle, store.state]),
      builder: (context, _) {
        final now = DateTime.now();
        final d = EngagementDigest.from(widget.engagement.key, circle: store.circle.value, state: store.state.value, now: now);
        final files = _files;
        return RefreshIndicator(
          onRefresh: () async {
            await Future.wait([store.circle.refresh(), store.state.refresh()]);
            await _loadFiles();
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 96),
            children: [
              Wrap(spacing: 6, runSpacing: 6, children: [
                Pill('${d.overdue.length} to follow up', color: d.overdue.isEmpty ? C.text3 : C.amber),
                Pill('${d.thisWeek.length} this week', color: C.text2),
                Pill('${d.tasks.length} open tasks', color: C.text2),
                Pill('${files?.length ?? 0} documents', color: C.text3),
              ]),
              const SizedBox(height: 14),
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

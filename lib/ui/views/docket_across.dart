/// BI26121304 (Sconl, 13 Dec 2026: "i will want docket entities, docket work and docket people to be built out and
/// populated accordingly"). Docket's Entities, Work and People tabs read only the career registry, which is empty on
/// engines, so all three showed nothing while his own data held plenty. They now read the same live sources as each
/// engagement's workspace, for every engagement on the docket (wabba and viva always, plus any the registry adds):
///  - Entities: the client itself, then every organisation named on the engagement's circle people, with logos;
///  - Work: slate's open rows for the engagement's project, deck documents whose title names it, and hold folders
///    and files whose name names it (hold's search route is missing on the live hub, so the archive's top level is
///    read instead);
///  - People: circle people tagged with the engagement, with their role, when he last touched them and when they
///    are due, plus the registry's key people when it lists any.
/// Nothing here names a person or a deal: the facts come from his own data, never from this public repo.
library;

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../data/hold_data.dart';
import '../../data/store.dart' show Snapshot;
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../shell.dart' show SecondaryScreen;
import '../widgets/common.dart';
import '../widgets/entity_logo.dart';
import 'channel_subs.dart' show DeckDraft, DeckDraftScreen, DeckStudio;
import 'circle.dart' show CircleView;
import 'corporate.dart' show docketEntities;
import 'docket_engagement.dart';
import 'docket_workspace.dart' show EngagementView;
import 'hold_space.dart' show openHoldEntry;

// ── Pure model, tested ─────────────────────────────────────────────────────

bool _blank(String s) => s.trim().isEmpty || s.trim() == '-';

/// The organisation a circle person belongs to: their ORG, else the one their role names ("Partner at X",
/// "Head of M&A, X", "Lawyer (X)"), else null. Only what the record says, never a guess from the name.
String? orgOfPerson(Map<String, dynamic> p) {
  final org = fmt.s(p['ORG']);
  if (!_blank(org)) return org.trim();
  final role = fmt.s(p['ROLE']);
  if (_blank(role)) return null;
  final at = RegExp(r'\b(?:at|@|with)\s+([A-Z][\w&.\-]*(?:\s+[A-Z][\w&.\-]*){0,4})').firstMatch(role);
  if (at != null) return at.group(1)!.trim();
  final paren = RegExp(r'\(([A-Z][^()]{1,40})\)').firstMatch(role);
  if (paren != null) {
    final x = paren.group(1)!.trim();
    // "(viva)" or "(viva/wabba)" is the engagement tag, not an organisation.
    if (!RegExp(r'^[a-z/ ]+$').hasMatch(x)) return x;
  }
  return null;
}

class DocketOrg {
  const DocketOrg(this.name, this.people);
  final String name;
  final int people;
}

/// The organisations named on an engagement's people, most people first, the engagement itself left out.
List<DocketOrg> docketOrgs(DocketEngagement e, Object? circle, DateTime now) {
  final d = EngagementDigest.from(e.key, circle: circle, state: null, now: now);
  final count = <String, int>{};
  final display = <String, String>{};
  for (final p in [...d.overdue, ...d.thisWeek, ...d.others]) {
    final o = orgOfPerson(p.raw);
    if (o == null) continue;
    final k = o.toLowerCase();
    if (k.contains(e.key) || k == e.name.toLowerCase()) continue;
    count[k] = (count[k] ?? 0) + 1;
    display.putIfAbsent(k, () => o);
  }
  final out = [for (final k in count.keys) DocketOrg(display[k]!, count[k]!)]
    ..sort((a, b) => b.people != a.people ? b.people - a.people : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return out;
}

/// One person on an engagement, as the People tab lists them.
class DocketPerson {
  const DocketPerson({required this.name, required this.role, required this.ring, this.lastTouch, this.dueIn, this.org});
  final String name, role, ring;
  final DateTime? lastTouch;
  final int? dueIn;
  final String? org;
}

DateTime? _when(Object? v) {
  if (v == null) return null;
  if (v is num) return DateTime.fromMillisecondsSinceEpoch(v > 1e11 ? v.toInt() : (v * 1000).toInt());
  final s = fmt.s(v);
  if (_blank(s)) return null;
  return DateTime.tryParse(s);
}

/// Everyone tagged with the engagement: due or overdue first (soonest first), then the most recently touched.
List<DocketPerson> docketPeople(DocketEngagement e, Object? circle, DateTime now) {
  final d = EngagementDigest.from(e.key, circle: circle, state: null, now: now);
  DocketPerson of(EngagementPerson p) => DocketPerson(
        name: p.name,
        role: _blank(fmt.s(p.raw['ROLE'])) ? '' : fmt.s(p.raw['ROLE']).trim(),
        ring: p.ring,
        lastTouch: _when(p.raw['lastTouch']) ?? _when(p.raw['LAST_TOUCH']),
        dueIn: p.dueIn,
        org: orgOfPerson(p.raw),
      );
  final due = [for (final p in [...d.overdue, ...d.thisWeek]) of(p)];
  final rest = [for (final p in d.others) of(p)]
    ..sort((a, b) {
      final ta = a.lastTouch, tb = b.lastTouch;
      if (ta == null && tb == null) return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      if (ta == null) return 1;
      if (tb == null) return -1;
      return tb.compareTo(ta);
    });
  return [...due, ...rest];
}

/// When he last touched someone, in plain words.
String lastContactWords(DateTime? last, DateTime now) {
  if (last == null) return 'no contact logged';
  final days = DateTime(now.year, now.month, now.day).difference(DateTime(last.year, last.month, last.day)).inDays;
  if (days <= 0) return 'today';
  if (days == 1) return 'yesterday';
  if (days < 14) return '$days d ago';
  if (days < 60) return '${days ~/ 7} wk ago';
  return fmt.fullDate(last);
}

/// The words a title or name must carry to belong to the engagement: its key, and its name when that is not generic.
List<String> _marks(DocketEngagement e) => {
      e.key.toLowerCase(),
      for (final w in e.name.toLowerCase().split(RegExp(r'\s+')))
        if (w.length >= 5 && !const {'global', 'group', 'limited', 'company', 'holdings'}.contains(w)) w,
    }.toList();

bool _names(String text, DocketEngagement e) {
  final t = text.toLowerCase();
  return _marks(e).any((m) => RegExp('(^|[^a-z])${RegExp.escape(m)}').hasMatch(t));
}

/// Deck documents whose title names the engagement, newest first.
List<DeckDraft> docketDeckDocs(DocketEngagement e, DeckStudio studio) =>
    [for (final d in studio.drafts) if (_names(d.title, e)) d]..sort((a, b) => (b.updatedAt ?? DateTime(2000)).compareTo(a.updatedAt ?? DateTime(2000)));

/// hold folders and files whose name names the engagement, newest first, the trash left out.
List<HoldEntry> docketHoldDocs(DocketEngagement e, List<HoldEntry> entries) =>
    [for (final x in entries) if (!x.trashed && _names(x.name.replaceAll('_', ' '), e)) x]
      ..sort((a, b) => (b.modified ?? DateTime(2000)).compareTo(a.modified ?? DateTime(2000)));

// ── Shared loading ──────────────────────────────────────────────────────────

/// hold's entries for the Work tab: its search when the hub serves it, else the archive's top level.
Future<List<HoldEntry>> docketHoldEntries(HoldApi api, List<String> keys) async {
  try {
    final out = <String, HoldEntry>{};
    for (final k in keys) {
      for (final e in await api.search(k, limit: 60)) {
        out[e.path] = e;
      }
    }
    return out.values.toList();
  } on HoldException {
    final page = await api.list('', sort: HoldSort.modified, descending: true, limit: 500);
    return page.items;
  }
}

/// Engagement list with a slate rows snapshot each, hydrated once.
List<(DocketEngagement, Snapshot)> _withWork(BuildContext context) {
  final store = AppScope.of(context).store;
  return [
    for (final e in docketEngagements(store.corporate.value)) (e, e.work(store)),
  ];
}

void _ensure(Snapshot s) {
  if (!s.hasData && !s.loading) s.hydrate().then((_) => s.refresh());
}

void _openWorkspace(BuildContext context, DocketEngagement e) => Navigator.push(
    context, MaterialPageRoute<void>(builder: (_) => SecondaryScreen(title: e.name, child: EngagementView(engagement: e))));

/// ListTiles paint on the nearest Material, and Panel paints its own background: each list gets a transparent one.
class _Tiles extends StatelessWidget {
  const _Tiles(this.children);
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Material(type: MaterialType.transparency, child: Column(children: children));
}

Widget _orgIcon(double size) => Icon(Icons.apartment_rounded, size: size * 0.6, color: C.text3);

// ── Entities ───────────────────────────────────────────────────────────────

class DocketEntitiesTab extends StatelessWidget {
  const DocketEntitiesTab({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    for (final s in [store.corporate, store.circle, store.projects, store.deckStudio]) {
      _ensure(s);
    }
    final engagements = _withWork(context);
    for (final (_, w) in engagements) {
      _ensure(w);
    }
    return ListenableBuilder(
      listenable: Listenable.merge([store.corporate, store.circle, store.projects, store.deckStudio, for (final (_, w) in engagements) w]),
      builder: (context, _) {
        final now = DateTime.now();
        final studio = DeckStudio.parse(store.deckStudio.value);
        final cards = [
          for (final (e, w) in engagements)
            DocketEntityCard(
              engagement: e,
              orgs: docketOrgs(e, store.circle.value, now),
              people: docketPeople(e, store.circle.value, now).length,
              openRows: w.value == null ? null : openRows(w.value).length,
              documents: docketDeckDocs(e, studio).length,
              onOpen: () => _openWorkspace(context, e),
            ),
        ];
        // Anything else the registries hold that is not one of the engagements above.
        final known = {for (final (e, _) in engagements) e.name.toLowerCase()};
        final extra = docketEntities(fmt.lm(fmt.m(store.corporate.value)['engagements']), fmt.lm(fmt.m(store.projects.value)['projects']))
            .where((x) => !known.contains(fmt.s(x['name']).toLowerCase()) && !engagements.any((p) => _names(fmt.s(x['name']), p.$1)))
            .toList();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ...cards,
          if (extra.isNotEmpty) ...[
            const SectionLabel('Also on record'),
            for (final x in extra)
              Panel(
                margin: const EdgeInsets.only(bottom: Sz.cardGap),
                child: Row(children: [
                  EntityLogo(text: fmt.s(x['name']), size: 28, fallback: _orgIcon(28)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(fmt.s(x['name']), style: T.w600(T.body2))),
                  if (fmt.s(x['status']).isNotEmpty) Text(fmt.s(x['status']), style: T.small.copyWith(color: C.text3)),
                ]),
              ),
          ],
        ]);
      },
    );
  }
}

/// One engagement as an entity: the client, its counts, and the organisations its people belong to.
class DocketEntityCard extends StatelessWidget {
  const DocketEntityCard({super.key, required this.engagement, required this.orgs, required this.people, this.openRows, this.documents = 0, this.onOpen});
  final DocketEngagement engagement;
  final List<DocketOrg> orgs;
  final int people;
  final int? openRows;
  final int documents;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    return Panel(
      key: Key('docket-entity-${engagement.key}'),
      margin: const EdgeInsets.only(bottom: Sz.cardGap),
      onTap: onOpen,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          EntityLogo(text: engagement.name, size: 36, fallback: _orgIcon(36)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(engagement.name, style: T.w600(T.body2.copyWith(color: C.text))),
              Text(engagement.role.isNotEmpty ? engagement.role : 'Client', style: T.small.copyWith(color: C.text3)),
            ]),
          ),
          const Icon(Icons.chevron_right_rounded, color: C.text3, size: 18),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 6, children: [
          Pill('$people people', color: C.text2),
          Pill(openRows == null ? 'rows loading' : '$openRows open rows', color: C.text2),
          Pill('$documents deck documents', color: C.text3),
          Pill('${orgs.length} organisations', color: C.text3),
        ]),
        if (orgs.isNotEmpty) ...[
          const SizedBox(height: 10),
          for (final o in orgs.take(12))
            Padding(
              key: Key('docket-org-${o.name}'),
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                EntityLogo(text: o.name, size: 24, fallback: _orgIcon(24)),
                const SizedBox(width: 10),
                Expanded(child: Text(o.name, style: T.body2.copyWith(color: C.text))),
                Text('${o.people} ${o.people == 1 ? 'person' : 'people'}', style: T.small.copyWith(color: C.text3)),
              ]),
            ),
        ] else ...[
          const SizedBox(height: 8),
          Text('No organisation is named on its people in circle yet (ORG, or "at <org>" in the role).',
              style: T.tiny.copyWith(color: C.text3)),
        ],
      ]),
    );
  }
}

// ── Work ───────────────────────────────────────────────────────────────────

class DocketWorkTab extends StatefulWidget {
  const DocketWorkTab({super.key, this.holdApi});
  final HoldApi? holdApi;

  @override
  State<DocketWorkTab> createState() => _DocketWorkTabState();
}

class _DocketWorkTabState extends State<DocketWorkTab> {
  HoldApi? _hold;
  List<HoldEntry>? _entries;
  String? _holdError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hold != null) return;
    final app = AppScope.of(context);
    _hold = widget.holdApi ?? HttpHoldApi(app.api);
    _loadHold();
  }

  Future<void> _loadHold() async {
    final keys = [for (final e in docketEngagements(AppScope.of(context).store.corporate.value)) e.key];
    try {
      final x = await docketHoldEntries(_hold!, keys);
      if (mounted) setState(() => _entries = x);
    } catch (e) {
      if (mounted) setState(() => _holdError = e is HoldException ? e.message : 'hold could not be reached');
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    _ensure(store.deckStudio);
    final engagements = _withWork(context);
    for (final (_, w) in engagements) {
      _ensure(w);
    }
    return ListenableBuilder(
      listenable: Listenable.merge([store.deckStudio, for (final (_, w) in engagements) w]),
      builder: (context, _) {
        final studio = DeckStudio.parse(store.deckStudio.value);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (e, w) in engagements)
            DocketWorkSection(
              key: ValueKey('docket-work-${e.key}'),
              name: e.name,
              rows: w.value == null ? null : openRows(w.value),
              rowsError: w.value == null && w.error != null ? 'slate could not be reached' : null,
              deck: store.deckStudio.value == null ? null : docketDeckDocs(e, studio),
              hold: _entries == null ? null : docketHoldDocs(e, _entries!),
              holdError: _holdError,
              onOpenHold: (x) => x.isFolder
                  ? Navigator.push(context,
                      MaterialPageRoute<void>(builder: (_) => SecondaryScreen(title: x.name, child: _HoldFolder(api: _hold!, folder: x))))
                  : openHoldEntry(context, _hold!, x),
              onOpenDeck: (d) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => DeckDraftScreen(id: d.id, title: d.title))),
              onOpenAll: () => _openWorkspace(context, e),
            ),
        ]);
      },
    );
  }
}

/// One engagement's work: slate rows, deck documents and hold entries. null means still loading.
class DocketWorkSection extends StatelessWidget {
  const DocketWorkSection({
    super.key,
    required this.name,
    required this.rows,
    required this.deck,
    required this.hold,
    this.rowsError,
    this.holdError,
    this.onOpenHold,
    this.onOpenDeck,
    this.onOpenAll,
  });
  final String name;
  final List<Map<String, dynamic>>? rows;
  final List<DeckDraft>? deck;
  final List<HoldEntry>? hold;
  final String? rowsError, holdError;
  final void Function(HoldEntry)? onOpenHold;
  final void Function(DeckDraft)? onOpenDeck;
  final VoidCallback? onOpenAll;

  static const _show = 8;

  Widget _wait(String? error) => error != null
      ? Text(error, style: T.small.copyWith(color: C.text3))
      : const Padding(padding: EdgeInsets.all(8), child: Center(child: MiniSpinner()));

  Widget _more(int n, String where) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text('and $n more in $where', style: T.small.copyWith(color: C.text3)),
      );

  @override
  Widget build(BuildContext context) {
    final r = rows, d = deck, h = hold;
    final mineFirst = r == null ? null : ([...r]..sort((a, b) => (rowState(a) == 'waits on you' ? 0 : 1) - (rowState(b) == 'waits on you' ? 0 : 1)));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: SectionLabel(name)),
        if (onOpenAll != null) TextButton(onPressed: onOpenAll, child: const Text('Workspace')),
      ]),
      Text(r == null ? 'Open in slate' : 'Open in slate (${r.length})', style: T.small.copyWith(color: C.text2)),
      Panel(
        child: mineFirst == null
            ? _wait(rowsError)
            : mineFirst.isEmpty
                ? Text('No open slate row for $name.', style: T.small.copyWith(color: C.text3))
                : _Tiles([
                    for (final x in mineFirst.take(_show)) SlateRowTile(x),
                    if (mineFirst.length > _show) _more(mineFirst.length - _show, 'xSlate'),
                  ]),
      ),
      const SizedBox(height: 8),
      Text(d == null ? 'Deck documents' : 'Deck documents (${d.length})', style: T.small.copyWith(color: C.text2)),
      Panel(
        child: d == null
            ? _wait(null)
            : d.isEmpty
                ? Text('No deck document names $name.', style: T.small.copyWith(color: C.text3))
                : _Tiles([
                    for (final x in d.take(_show))
                      ListTile(
                        key: Key('docket-deck-${x.id}'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.description_outlined, size: 20, color: C.cyan),
                        title: Text(x.title, style: T.body2.copyWith(color: C.text), maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: x.updatedAt == null ? null : Text(fmt.fullDate(x.updatedAt!), style: T.small.copyWith(color: C.text3)),
                        onTap: onOpenDeck == null ? null : () => onOpenDeck!(x),
                      ),
                    if (d.length > _show) _more(d.length - _show, 'deck'),
                  ]),
      ),
      const SizedBox(height: 8),
      Text(h == null ? 'In hold' : 'In hold (${h.length})', style: T.small.copyWith(color: C.text2)),
      Panel(
        child: h == null
            ? _wait(holdError)
            : h.isEmpty
                ? Text('No folder or file in hold names $name yet.', style: T.small.copyWith(color: C.text3))
                : _Tiles([
                    for (final x in h.take(_show))
                      ListTile(
                        key: Key('docket-hold-${x.path}'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                            x.isFolder ? Icons.folder_rounded : (x.kind == 'pdf' ? Icons.picture_as_pdf_rounded : Icons.insert_drive_file_rounded),
                            size: 20,
                            color: x.isFolder ? C.amber : C.text3),
                        title: Text(x.name, style: T.body2.copyWith(color: C.text), maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: Text([if (x.modified != null) fmt.fullDate(x.modified!), fmt.bytesLabel(x.size)].join(' · '),
                            style: T.small.copyWith(color: C.text3)),
                        onTap: onOpenHold == null ? null : () => onOpenHold!(x),
                      ),
                    if (h.length > _show) _more(h.length - _show, 'hold'),
                  ]),
      ),
      const SizedBox(height: 16),
    ]);
  }
}

/// A hold folder from the Work tab: its files, each opening in hold's preview.
class _HoldFolder extends StatefulWidget {
  const _HoldFolder({required this.api, required this.folder});
  final HoldApi api;
  final HoldEntry folder;

  @override
  State<_HoldFolder> createState() => _HoldFolderState();
}

class _HoldFolderState extends State<_HoldFolder> {
  List<HoldEntry>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.api.list(widget.folder.path, limit: 200).then((p) {
      if (mounted) setState(() => _items = p.items);
    }).catchError((Object e) {
      if (mounted) setState(() => _error = e is HoldException ? e.message : 'hold could not be reached');
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (items == null) {
      return Center(child: _error == null ? const MiniSpinner() : Text(_error!, style: T.small.copyWith(color: C.text3)));
    }
    if (items.isEmpty) return const EmptyState('Empty folder', 'Nothing in this folder yet.', icon: Icons.folder_open_rounded);
    return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 96), children: [
      for (final x in items)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(x.isFolder ? Icons.folder_rounded : Icons.insert_drive_file_rounded, size: 20, color: x.isFolder ? C.amber : C.text3),
          title: Text(x.name, style: T.body2.copyWith(color: C.text)),
          subtitle: Text(fmt.bytesLabel(x.size), style: T.small.copyWith(color: C.text3)),
          onTap: () => x.isFolder
              ? Navigator.push(context,
                  MaterialPageRoute<void>(builder: (_) => SecondaryScreen(title: x.name, child: _HoldFolder(api: widget.api, folder: x))))
              : openHoldEntry(context, widget.api, x),
        ),
    ]);
  }
}

// ── People ─────────────────────────────────────────────────────────────────

class DocketPeopleTab extends StatelessWidget {
  const DocketPeopleTab({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    _ensure(store.circle);
    _ensure(store.corporate);
    return ListenableBuilder(
      listenable: Listenable.merge([store.circle, store.corporate]),
      builder: (context, _) {
        final now = DateTime.now();
        final engagements = docketEngagements(store.corporate.value);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final e in engagements)
            DocketPeopleSection(
              key: ValueKey('docket-people-${e.key}'),
              name: e.name,
              people: store.circle.value == null ? null : docketPeople(e, store.circle.value, now),
              now: now,
              onOpen: (p) => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                      builder: (_) => SecondaryScreen(
                          title: 'Circle', child: SingleChildScrollView(padding: const EdgeInsets.all(14), child: CircleView(ring: p.ring))))),
            ),
        ]);
      },
    );
  }
}

/// One engagement's people: name, role and organisation, last contact, and when they are due.
class DocketPeopleSection extends StatelessWidget {
  const DocketPeopleSection({super.key, required this.name, required this.people, required this.now, this.onOpen});
  final String name;
  final List<DocketPerson>? people;
  final DateTime now;
  final void Function(DocketPerson)? onOpen;

  @override
  Widget build(BuildContext context) {
    final ps = people;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel(ps == null ? name : '$name (${ps.length})'),
      Panel(
        child: ps == null
            ? const Padding(padding: EdgeInsets.all(8), child: Center(child: MiniSpinner()))
            : ps.isEmpty
                ? Text('Nobody in circle is tagged $name yet (GROUP, CIRCLE or TAGS).', style: T.small.copyWith(color: C.text3))
                : _Tiles([
                    for (final p in ps)
                      ListTile(
                        key: Key('docket-person-${p.name}'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(p.name, style: T.body2.copyWith(color: C.text)),
                        subtitle: Text(
                          [
                            if (p.role.isNotEmpty) p.role,
                            if (p.org != null && !p.role.contains(p.org!)) p.org!,
                            'last contact ${lastContactWords(p.lastTouch, now)}',
                          ].join(' · '),
                          style: T.small.copyWith(color: C.text3),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: p.dueIn != null && p.dueIn! <= 7
                            ? Text(dueWords(p.dueIn), style: T.small.copyWith(color: p.dueIn! <= 0 ? C.amber : C.text2))
                            : null,
                        onTap: onOpen == null ? null : () => onOpen!(p),
                      ),
                  ]),
      ),
      const SizedBox(height: 16),
    ]);
  }
}

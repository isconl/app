import 'package:flutter/material.dart';


import '../widgets/dashboard/space_dashboard.dart';
import 'channels_dash_model.dart' show ChannelsDash;
import '../../app_scope.dart';
import '../../data/db.dart';
import '../../theme.dart';
import '../brand.dart';
import 'deck_live.dart';
import '../../util/fmt.dart' as fmt;
import '../nav_menu.dart' show parseNavGroups;
import '../widgets/common.dart';
import '../widgets/reader.dart';
import '../widgets/space_header.dart';
import 'github.dart';
import 'jira.dart';
import 'social.dart';
import '../widgets/tenant_link.dart';
import 'read_later.dart' show ReadLaterButton;

/// BI26092637: the Channels sub-tabs come from `/api/nav`, never from a list in
/// the app. Mobile shows Inbox (landing), Deck, Teams and Tools; the nav views
/// jira, social and github fold into the one Tools tab, at the position of
/// the first of them. Press is not a mobile sub-tab (Sconl, 27 Sep 2026).
/// BI26111597: circle is iSocial (people, isconl's social engine) and cove is QCove (every chat's home).
/// BI26121501 (Sconl, 14 Dec 2026): Channels is Inbox, iSocial, QBeau (every kind of relationship), xCover, Tools.
/// QDeck and Teams moved to Work; their kinds stay so older nav payloads still parse.
enum ChannelKind { inbox, circle, beau, tide, cove, deck, teams, tools }

class ChannelSub {
  const ChannelSub(this.kind, this.label);
  final ChannelKind kind;
  final String label;
}

const toolViews = ['jira', 'social', 'github'];

/// The Channels sub-tabs, fixed in the app since BI26121501 (Sconl, 14 Dec 2026): Inbox, iSocial, QBeau, xCover, Tools.
/// The nav payload no longer reorders them or adds QDeck and Teams (they live in Work now); it only decides which tools
/// Tools offers ([toolViewsIn]).
/// BI26121518 (Sconl, 15 Dec 2026): Inbox, iSocial, QTide, xCove. QTide takes QBeau's place (the product being pushed),
/// cove is written cove again (RENAMES, 23 Oct 2026), and Tools moved to Work as toolx.
const channelOrder = [
  ChannelSub(ChannelKind.inbox, 'Inbox'),
  ChannelSub(ChannelKind.circle, 'iSocial'),
  ChannelSub(ChannelKind.tide, 'QTide'),
  ChannelSub(ChannelKind.cove, 'xCove'),
  // BI26122351 (Sconl, 23 Dec 2026): Beaux (the product is QBeau) is the last Channels sub-tab.
  ChannelSub(ChannelKind.beau, 'Beaux'),
];

List<ChannelSub> channelPlan(dynamic navValue) => channelOrder;

/// The tool views the nav offers, in nav order (a subset of [toolViews]); all three without a nav.
List<String> toolViewsIn(dynamic navValue) {
  final flow = parseNavGroups(navValue).where((g) => g.key == 'flow').toList();
  final found = <String>[];
  if (flow.isNotEmpty) {
    for (final item in flow.first.items) {
      if (toolViews.contains(item.view) && !found.contains(item.view)) found.add(item.view);
    }
  }
  return found.isEmpty ? List.of(toolViews) : found;
}

/// Which tool Tools shows, remembered across restarts. Tiles elsewhere set it before opening Tools.
class ToolsPrefs extends ChangeNotifier {
  ToolsPrefs._();
  static final ToolsPrefs instance = ToolsPrefs._();

  @visibleForTesting
  ToolsPrefs.forTesting();

  static const _key = 'channels.tools.v1';
  String selected = 'jira';
  bool _loaded = false;

  Future<void> ensureLoaded(AppDb db) async {
    if (_loaded) return;
    _loaded = true;
    try {
      final v = (await db.getSnapshot(_key))?.$1;
      if (v is Map && toolViews.contains(v['selected'])) {
        selected = v['selected'] as String;
        notifyListeners();
      }
    } catch (_) {}
  }

  /// BI26112930: a link that names a tool opens it once; otherwise Tools lands on its dashboard.
  String? openNext;
  String? takeOpenNext() {
    final v = openNext;
    openNext = null;
    return v;
  }

  Future<void> select(String view, {AppDb? db}) async {
    if (!toolViews.contains(view)) return;
    selected = view;
    openNext = view;
    notifyListeners();
    if (db != null) {
      try {
        await db.putSnapshot(_key, {'selected': view});
      } catch (_) {}
    }
  }
}

/// Tools: Jira (Kanban), Social (Buffer) and GitHub as three tabs under the shared search, each view unchanged
/// (BI26101816). The tool a tile asked for (ToolsPrefs) opens first.
class ToolsView extends StatelessWidget {
  const ToolsView({super.key, this.views = toolViews, this.prefs});
  final List<String> views;

  /// Replaced in tests.
  final ToolsPrefs? prefs;

  static const tabLabels = ['Jira', 'Social', 'GitHub'];

  /// What the three tabs hold, for the search: each tool and the things it contains.
  static const searchTable = <(String, String, int)>[
    // After Overview (BI26112930).
    ('Jira', 'Kanban: issues and transitions', 1),
    ('Kanban', 'Jira issues by status', 1),
    ('Social', 'Buffer: queued posts and the desk', 2),
    ('Buffer', 'scheduled posts', 2),
    ('GitHub', 'contributions and repositories', 3),
  ];

  static List<SpaceHit> hitsFor(BuildContext context) => [for (final (t, sub, tab) in searchTable) SpaceHit(title: t, subtitle: sub, tab: tab)];

  @override
  Widget build(BuildContext context) {
    final p = prefs ?? ToolsPrefs.instance;
    if (prefs == null) p.ensureLoaded(AppScope.of(context).db);
    final open = p.takeOpenNext();
    return SpaceView(
      space: 'tools',
      searchHint: 'Search Jira, Social and GitHub',
      hits: hitsFor,
      openTab: open == null ? null : toolViews.indexOf(open) + 1,
      tabs: const [
        SpaceTab('Overview', ToolsDashboard()),
        SpaceTab('Jira', JiraView()),
        SpaceTab('Social', SocialView()),
        SpaceTab('GitHub', _GithubScroll()),
      ],
    );
  }
}

class _GithubScroll extends StatelessWidget {
  const _GithubScroll();
  @override
  Widget build(BuildContext context) => const SingleChildScrollView(padding: EdgeInsets.fromLTRB(14, 6, 14, 96), child: GithubView());
}

// ---- Deck ----

class DeckBoard {
  DeckBoard(this.id, this.title, this.staged);
  final String id;
  final String title;
  final int staged;
}

class DeckDraft {
  DeckDraft(this.id, this.title, this.updatedAt);
  final String id;
  final String title;
  final DateTime? updatedAt;
}

class DeckStudio {
  DeckStudio(this.boards, this.drafts);
  final List<DeckBoard> boards;
  final List<DeckDraft> drafts;
  bool get isEmpty => boards.isEmpty && drafts.isEmpty;

  /// `{boards:[{id,title,staged}], drafts:[{id,title,updatedAt}]}` from `GET /api/deck/studio`.
  static DeckStudio parse(dynamic json) {
    final m = fmt.m(json);
    return DeckStudio(
      [
        for (final b in fmt.lm(m['boards']))
          if (fmt.s(b['title']).isNotEmpty) DeckBoard(fmt.s(b['id']), fmt.s(b['title']), fmt.i(b['staged'])),
      ],
      [
        for (final d in fmt.lm(m['drafts']))
          if (fmt.s(d['title']).isNotEmpty) DeckDraft(fmt.s(d['id']), fmt.s(d['title']), fmt.parseDate(d['updatedAt'])),
      ],
    );
  }
}

/// Deck on the phone, under the shared search: Boards, Drafts and Sent (the approved documents).
class DeckChannelView extends StatelessWidget {
  const DeckChannelView({super.key});

  static const tabLabels = ['Boards', 'Drafts', 'Sent'];

  /// BI26122186: deck's own colours (sail brands.json).
  static final _bars = [Brand.deck.accent, Brand.deck.hi, Brand.deck.lo];

  static const _publishedPath = '/api/deck/published';

  /// The search finds a board, a draft or a sent document and opens the tab that holds it.
  static List<SpaceHit> hitsFor(BuildContext context) {
    final store = AppScope.of(context).store;
    final studio = DeckStudio.parse(store.deckStudio.value);
    return [
      for (final b in studio.boards) SpaceHit(title: b.title, subtitle: '${b.staged} staged', tab: 1),
      for (final d in studio.drafts) SpaceHit(title: d.title, subtitle: 'draft', tab: 2),
      for (final x in fmt.lm(fmt.m(store.detail('deckpublished', 'all', _publishedPath).value)['documents']))
        if (fmt.s(x['title']).isNotEmpty) SpaceHit(title: fmt.s(x['title']), subtitle: [fmt.s(x['space']), fmt.s(x['version'])].where((e) => e.isNotEmpty).join(' · '), tab: 3),
    ];
  }

  /// BI26112930: Deck's dashboard. BD26122351 (Sconl, 23 Dec 2026): built out like tide's. It opens on what to do
  /// next, then what waits on him (drafts not yet approved, oldest first; boards with cards staged), then the figures,
  /// then the latest sent documents. A tap on a figure opens its rail destination.
  Widget _overview(BuildContext context, SpaceTabController tabs) {
    final store = AppScope.of(context).store;
    final sent = store.detail('deckpublished', 'all', _publishedPath);
    return ListenableBuilder(
      listenable: Listenable.merge([store.deckStudio, sent]),
      builder: (context, _) {
        final studio = DeckStudio.parse(store.deckStudio.value);
        final docs = fmt.lm(fmt.m(sent.value)['documents']);
        final now = DateTime.now();
        final staged = {for (final b in studio.boards) b.title: b.staged};
        final bySpace = <String, int>{};
        for (final d in docs) {
          final sp = fmt.s(d['space']).isEmpty ? 'other' : fmt.s(d['space']);
          bySpace[sp] = (bySpace[sp] ?? 0) + 1;
        }
        final weekDrafts = studio.drafts.where((d) => d.updatedAt != null && now.difference(d.updatedAt!).inDays < 7).length;
        bool within(Map<String, dynamic> d, int days) {
          final u = fmt.parseDate(d['updated']);
          return u != null && now.difference(u).inDays < days;
        }
        final monthSent = docs.where((d) => within(d, 30)).length;
        final weekSent = docs.where((d) => within(d, 7)).length;
        final waiting = [...studio.drafts]..sort((a, b) => (a.updatedAt ?? now).compareTo(b.updatedAt ?? now));
        final stale = waiting.where((d) => d.updatedAt != null && now.difference(d.updatedAt!).inDays > 3).length;
        final withWork = [for (final b in studio.boards) if (b.staged > 0) b]..sort((a, b) => b.staged.compareTo(a.staged));
        final stagedCards = staged.values.fold(0, (a, v) => a + v);
        final steps = deckDoNext(drafts: studio.drafts.length, staleDrafts: stale, boardsWithWork: withWork.length, stagedCards: stagedCards, sentThisWeek: weekSent);
        final latest = [...docs]..sort((a, b) => (fmt.parseDate(b['updated']) ?? DateTime(0)).compareTo(fmt.parseDate(a['updated']) ?? DateTime(0)));
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 96),
          child: SpaceDashboard(
            layout: DashLayout.banner,
            key: const Key('deck-dashboard'),
            top: steps.isEmpty ? null : DeckDoNext(steps),
            hero: DashHero(
              main: DashStat(label: 'drafts', value: studio.drafts.length.toDouble(), icon: Icons.edit_document, color: Brand.deck.accent,
                  sub: '${studio.boards.length} boards', onTap: () => tabs.select(2)),
              second: DashStat(label: 'staged', value: stagedCards.toDouble(), icon: Icons.view_kanban_rounded, color: Brand.deck.hi, onTap: () => tabs.select(1)),
            ),
            side: [
              DashStat(label: 'Sent', value: docs.length.toDouble(), icon: Icons.send_rounded, color: Brand.deck.hi, onTap: () => tabs.select(3)),
              DashStat(label: 'Boards', value: studio.boards.length.toDouble(), icon: Icons.dashboard_customize_rounded, color: Brand.deck.lo, onTap: () => tabs.select(1)),
            ],
            tri: [
              DashStat(label: 'drafts, 7 days', value: weekDrafts.toDouble(), color: C.text, onTap: () => tabs.select(4)),
              DashStat(label: 'waiting 3+ days', value: stale.toDouble(), color: stale > 0 ? C.amber : C.text2, onTap: () => tabs.select(2)),
              DashStat(label: 'sent, 30 days', value: monthSent.toDouble(), color: Brand.deck.hi, onTap: () => tabs.select(3)),
            ],
            blocks: [
              if (waiting.isNotEmpty)
                DashBlock(
                  section: 'Needs you',
                  lead: true,
                  title: '${waiting.length} ${waiting.length == 1 ? 'draft waits' : 'drafts wait'} for approval',
                  caption: 'Oldest first. Tap one to read it.',
                  accent: stale > 0 ? C.amber : Brand.deck.accent,
                  child: Column(key: const Key('deck-needs-you'), children: [
                    for (final d in waiting.take(4))
                      DeckRow(
                        title: d.title,
                        line: 'draft',
                        trailing: d.updatedAt == null ? '' : _ago(d.updatedAt!, now),
                        warm: d.updatedAt != null && now.difference(d.updatedAt!).inDays > 3,
                        onTap: () => Navigator.push<void>(context, MaterialPageRoute(builder: (_) => DeckDraftScreen(id: d.id, title: d.title))),
                      ),
                  ]),
                ),
              if (withWork.isNotEmpty)
                DashBlock(
                  title: 'Ready to compose',
                  caption: 'Boards with cards staged for a review.',
                  accent: Brand.deck.hi,
                  child: Column(key: const Key('deck-ready'), children: [
                    for (final b in withWork.take(4))
                      DeckRow(
                        title: b.title,
                        line: 'board',
                        icon: Icons.view_kanban_rounded,
                        trailing: '${b.staged} staged',
                        onTap: () => Navigator.push<void>(context, MaterialPageRoute(builder: (_) => DeckBoardScreen(id: b.id, title: b.title))),
                      ),
                  ]),
                ),
              if (latest.isNotEmpty)
                DashBlock(
                  section: 'Sent',
                  title: 'Latest sent',
                  caption: 'The newest approved documents. Tap for all of them.',
                  accent: Brand.deck.hi,
                  onTap: () => tabs.select(3),
                  child: Column(key: const Key('deck-latest'), children: [
                    for (final x in latest.take(3))
                      DeckRow(
                        title: fmt.s(x['title']),
                        line: [fmt.s(x['space']), fmt.s(x['version'])].where((e) => e.isNotEmpty).join(' · '),
                        icon: Icons.send_rounded,
                        trailing: fmt.parseDate(x['updated']) == null ? '' : _ago(fmt.parseDate(x['updated'])!, now),
                      ),
                  ]),
                ),
              if (bySpace.isNotEmpty)
                DashBlock(title: 'Sent by space', accent: Brand.deck.lo, child: DashBreakdown(items: bySpace, colors: _bars)),
            ],
          ),
        );
      },
    );
  }

  /// BD26122351: every draft touched and every document sent, day by day.
  Widget _activityTab(BuildContext context) {
    final store = AppScope.of(context).store;
    final sent = store.detail('deckpublished', 'all', _publishedPath);
    return ListenableBuilder(
      listenable: Listenable.merge([store.deckStudio, sent]),
      builder: (context, _) {
        final studio = DeckStudio.parse(store.deckStudio.value);
        final events = deckEvents([for (final d in studio.drafts) (d.id, d.title, d.updatedAt)], fmt.lm(fmt.m(sent.value)['documents']));
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 96),
          child: DeckActivityList(events, onOpen: (e) {
            if (!e.sent) Navigator.push<void>(context, MaterialPageRoute(builder: (_) => DeckDraftScreen(id: e.id, title: e.title)));
          }),
        );
      },
    );
  }

  static const _empty = EmptyState('QDeck is not connected yet', 'Boards and drafts appear here once the hub serves the studio.', icon: Icons.dashboard_customize_rounded);

  Widget _studioTab(BuildContext context, {required bool boards}) {
    final services = AppScope.of(context);
    return SnapshotView(
      snapshot: services.store.deckStudio,
      empty: _empty,
      builder: (context, data) {
        final studio = DeckStudio.parse(data);
        if (studio.isEmpty) {
          return const EmptyState('Nothing in the studio', 'Boards and drafts appear here as they are made.', icon: Icons.dashboard_customize_rounded);
        }
        final now = DateTime.now();
        if (boards) {
          if (studio.boards.isEmpty) return const EmptyState('No boards', 'Live-editable boards appear here.', icon: Icons.dashboard_customize_rounded);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final b in studio.boards)
              Padding(
                padding: const EdgeInsets.only(bottom: Sz.cardGap),
                child: Panel(
                  key: ValueKey('board-${b.id}'),
                  onTap: () => Navigator.push<void>(context, MaterialPageRoute(builder: (_) => DeckBoardScreen(id: b.id, title: b.title))),
                  child: Row(children: [
                    Expanded(child: Text(b.title, style: T.body2.copyWith(color: C.text))),
                    Text('${b.staged} staged', style: T.monoSmall),
                  ]),
                ),
              ),
          ]);
        }
        if (studio.drafts.isEmpty) return const EmptyState('No drafts', 'Documents that are not yet approved appear here.', icon: Icons.edit_note_rounded);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final d in studio.drafts)
            Padding(
              padding: const EdgeInsets.only(bottom: Sz.cardGap),
              child: Panel(
                key: ValueKey('draft-${d.id}'),
                onTap: () => Navigator.push<void>(context, MaterialPageRoute(builder: (_) => DeckDraftScreen(id: d.id, title: d.title))),
                child: Row(children: [
                  Expanded(child: Text(d.title, style: T.body2.copyWith(color: C.text))),
                  Text(d.updatedAt == null ? '' : 'updated ${_ago(d.updatedAt!, now)}', style: T.monoSmall),
                ]),
              ),
            ),
        ]);
      },
    );
  }

  Widget _sentTab(BuildContext context) {
    final snap = AppScope.of(context).store.detail('deckpublished', 'all', _publishedPath);
    return SnapshotView(
      snapshot: snap,
      empty: const EmptyState('Nothing sent yet', 'Approved documents appear here.', icon: Icons.send_rounded),
      builder: (context, data) {
        final docs = fmt.lm(fmt.m(data)['documents']);
        if (docs.isEmpty) return const EmptyState('Nothing sent yet', 'Approved documents appear here.', icon: Icons.send_rounded);
        final now = DateTime.now();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final x in docs)
            Padding(
              padding: const EdgeInsets.only(bottom: Sz.cardGap),
              child: Panel(
                key: ValueKey('sent-${fmt.s(x['id'])}'),
                child: Row(children: [
                  Expanded(child: Text(fmt.s(x['title']), style: T.body2.copyWith(color: C.text))),
                  Text(
                    [fmt.s(x['version']), if (fmt.parseDate(x['updated']) != null) _ago(fmt.parseDate(x['updated'])!, now)].where((e) => e.isNotEmpty).join(' · '),
                    style: T.monoSmall,
                  ),
                ]),
              ),
            ),
        ]);
      },
    );
  }

  @override
  Widget build(BuildContext context) => _DeckSpace(view: this);
}

/// Holds the rail's controller so a figure on the Overview can open its destination.
class _DeckSpace extends StatefulWidget {
  const _DeckSpace({required this.view});
  final DeckChannelView view;
  @override
  State<_DeckSpace> createState() => _DeckSpaceState();
}

class _DeckSpaceState extends State<_DeckSpace> {
  final _tabs = SpaceTabController();

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.view;
    return SpaceView(
      space: 'deck',
      searchHint: 'Search boards, drafts and sent documents',
      hits: DeckChannelView.hitsFor,
      controller: _tabs,
      tabs: [
        // BI26112930: Deck lands on its dashboard; the tenant link line sits on top of it, where it is seen first.
        // BD26122351: Overview first, Activity last, like tide.
        SpaceTab('Overview', withTenantLink('deck', '/api/deck/studio', v._overview(context, _tabs)),
            actions: SpaceSquircle(icon: Icons.open_in_new_rounded, tip: 'Open deck on the web', onTap: () => openDeckWeb())),
        SpaceTab(DeckChannelView.tabLabels[0], v._studioTab(context, boards: true)),
        SpaceTab(DeckChannelView.tabLabels[1], v._studioTab(context, boards: false)),
        SpaceTab(DeckChannelView.tabLabels[2], v._sentTab(context)),
        SpaceTab('Activity', v._activityTab(context)),
      ],
    );
  }
}

String _ago(DateTime t, DateTime now) {
  final d = now.difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes}m ago';
  if (d.inHours < 48) return '${d.inHours}h ago';
  return '${d.inDays}d ago';
}

/// One staged card on a board, as `GET /api/deck/board/<id>/items` serves it.
class DeckCard {
  const DeckCard({required this.id, required this.kind, required this.title, required this.body, required this.project, required this.field, required this.link, required this.ask});
  final String id, kind, title, body, project, field, link, ask;

  static List<DeckCard> parse(dynamic json) => [
        for (final x in fmt.lm(fmt.m(json)['items']))
          if (fmt.s(x['title']).isNotEmpty)
            DeckCard(id: fmt.s(x['id']), kind: fmt.s(x['kind']), title: fmt.s(x['title']), body: fmt.s(x['body']), project: fmt.s(x['project']), field: fmt.s(x['field']), link: fmt.s(x['link']), ask: fmt.s(x['ask'])),
      ];
}

/// The five fields of a weekly review, in Deck's order, as column headings.
const deckFields = [('signal', 'Signal'), ('substance', 'Substance'), ('trajectory', 'Trajectory'), ('risks', 'Risks'), ('asks', 'Asks')];

/// A board's staged cards grouped under the review's five headings, with a project filter. Read only on the phone:
/// editing, moving, removing and composing are the account owner's on deck.qprow.com (BI26101813 follow-up).
class DeckBoardScreen extends StatefulWidget {
  const DeckBoardScreen({super.key, required this.id, required this.title});
  final String id;
  final String title;

  @override
  State<DeckBoardScreen> createState() => _DeckBoardScreenState();
}

class _DeckBoardScreenState extends State<DeckBoardScreen> {
  String _project = '';

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final snap = services.store.detail('deckboard', widget.id, '/api/deck/board/${Uri.encodeComponent(widget.id)}/items');
    return Scaffold(
      backgroundColor: C.bg,
      // BI26102007: a board can be saved to read later.
      appBar: AppBar(title: Text(widget.title, overflow: TextOverflow.ellipsis), actions: [ReadLaterButton(source: 'deck', ref: 'board:${widget.id}', title: widget.title)]),
      body: SnapshotView(
        snapshot: snap,
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 56),
        empty: const EmptyState('Nothing staged', 'Cards staged on this board appear here.', icon: Icons.dashboard_customize_rounded),
        builder: (context, data) {
          final cards = DeckCard.parse(data);
          if (cards.isEmpty) return const EmptyState('Nothing staged', 'Cards staged on this board appear here.', icon: Icons.dashboard_customize_rounded);
          final projects = ({for (final c in cards) if (c.project.isNotEmpty) c.project}.toList()..sort());
          final shown = [for (final c in cards) if (_project.isEmpty || c.project == _project) c];
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (projects.length > 1)
              SingleChildScrollView(
                key: const Key('deck-project-filter'),
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text('All ${cards.length}'), selected: _project.isEmpty, onSelected: (_) => setState(() => _project = ''))),
                  for (final p in projects)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(key: Key('deck-filter-$p'), label: Text('$p ${cards.where((c) => c.project == p).length}'), selected: _project == p, onSelected: (_) => setState(() => _project = p)),
                    ),
                ]),
              ),
            for (final (key, heading) in deckFields)
              if (shown.any((c) => c.field == key)) ...[
                SectionLabel('$heading (${shown.where((c) => c.field == key).length})'),
                for (final c in shown.where((c) => c.field == key))
                  Padding(
                    padding: const EdgeInsets.only(bottom: Sz.cardGap),
                    child: Panel(
                      key: ValueKey('card-${c.id}'),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(c.title, style: T.w600(T.body2)),
                        if (c.body.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(c.body, style: T.small.copyWith(color: C.text2))),
                        if (c.ask.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Ask: ${c.ask}', style: T.small.copyWith(color: C.amber))),
                        Padding(padding: const EdgeInsets.only(top: 6), child: Text([c.kind, c.project].where((e) => e.isNotEmpty).join(' · '), style: T.monoSmall)),
                      ]),
                    ),
                  ),
              ],
            if (shown.every((c) => !deckFields.any((f) => f.$1 == c.field)) && shown.isNotEmpty)
              for (final c in shown)
                Padding(padding: const EdgeInsets.only(bottom: Sz.cardGap), child: Panel(child: Text(c.title, style: T.body2))),
          ]);
        },
      ),
    );
  }
}

/// A draft, read-only.
class DeckDraftScreen extends StatelessWidget {
  const DeckDraftScreen({super.key, required this.id, required this.title});
  final String id;
  final String title;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final snap = services.store.detail('deckdraft', id, '/api/deck/drafts/${Uri.encodeComponent(id)}');
    return Scaffold(
      backgroundColor: C.bg,
      // BI26102007: a draft can be saved to read later.
      appBar: AppBar(title: Text(title, overflow: TextOverflow.ellipsis), actions: [ReadLaterButton(source: 'deck', ref: 'draft:$id', title: title)]),
      body: SnapshotView(
        snapshot: snap,
        padding: const EdgeInsets.fromLTRB(0, 0, 0, 56),
        builder: (context, data) => ReadingSurface(children: [ReadingBody(fmt.s(fmt.m(data)['content']))]),
      ),
    );
  }
}

/// BI26112930: Tools' dashboard. The square is Jira work open, overdue beneath; beside it GitHub notifications and
/// repositories; the strip is Jira by state; then issues by status and repositories by language.
class ToolsDashboard extends StatelessWidget {
  const ToolsDashboard({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    return ListenableBuilder(
      listenable: Listenable.merge([store.jira, store.github]),
      builder: (context, _) {
        final issues = fmt.lm(fmt.m(store.jira.value)['issues']);
        final gh = fmt.m(store.github.value);
        final repos = fmt.lm(gh['repos']);
        final notes = fmt.lm(gh['notifications']);
        final today = fmt.isoDate(DateTime.now());
        String statusOf(Map<String, dynamic> i) => ChannelsDash.statusOf(i);
        final byStatus = <String, int>{};
        for (final i in issues) {
          final st = statusOf(i);
          byStatus[st] = (byStatus[st] ?? 0) + 1;
        }
        bool isDone(Map<String, dynamic> i) => statusOf(i).toLowerCase().contains('done');
        final open = issues.where((i) => !isDone(i)).toList();
        String due(Map<String, dynamic> i) => fmt.s(fmt.m(i['fields'])['duedate']).isNotEmpty ? fmt.s(fmt.m(i['fields'])['duedate']) : fmt.s(i['duedate']);
        final overdue = open.where((i) => due(i).isNotEmpty && due(i).compareTo(today) < 0).length;
        final langs = <String, int>{};
        for (final r in repos) {
          final l = fmt.s(r['language']).isNotEmpty ? fmt.s(r['language']) : fmt.s(fmt.m(r['primaryLanguage'])['name']);
          if (l.isEmpty) continue;
          langs[l] = (langs[l] ?? 0) + 1;
        }
        int st(String w) => byStatus.entries.where((e) => e.key.toLowerCase().contains(w)).fold(0, (a, e) => a + e.value);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 96),
          child: SpaceDashboard(
            layout: DashLayout.mirror,
            key: const Key('tools-dashboard'),
            hero: DashHero(
              main: DashStat(label: 'Jira open', value: open.length.toDouble(), icon: Icons.bug_report_rounded, color: const Color(0xFF58A6FF),
                  sub: '${issues.length} on the board', detail: (_) => DashBreakdown(items: byStatus)),
              second: DashStat(label: 'overdue', value: overdue.toDouble(), icon: Icons.event_busy_rounded, color: overdue > 0 ? C.red : C.greenBright),
            ),
            side: [
              DashStat(label: 'GitHub notifications', value: notes.length.toDouble(), icon: Icons.notifications_rounded, color: const Color(0xFFBC8CFF),
                  detail: notes.isEmpty ? null : (_) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        for (final n in notes.take(20))
                          Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(fmt.s(fmt.m(n['subject'])['title']).isEmpty ? fmt.s(n['title']) : fmt.s(fmt.m(n['subject'])['title']))),
                      ])),
              DashStat(label: 'Repositories', value: repos.length.toDouble(), icon: Icons.folder_copy_rounded, color: C.greenBright,
                  sub: '${repos.where((r) => r['isPrivate'] == true).length} private'),
            ],
            tri: [
              DashStat(label: 'to do', value: st('to do').toDouble(), color: C.text),
              DashStat(label: 'in progress', value: st('progress').toDouble(), color: const Color(0xFF58A6FF)),
              DashStat(label: 'done', value: st('done').toDouble(), color: C.greenBright),
            ],
            blocks: [
              DashBlock(title: 'Jira by status', accent: const Color(0xFF58A6FF), child: DashBreakdown(items: byStatus)),
              DashBlock(title: 'Repositories by language', accent: C.amber, child: DashBreakdown(items: langs)),
            ],
          ),
        );
      },
    );
  }
}

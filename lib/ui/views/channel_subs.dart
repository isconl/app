import 'package:flutter/material.dart';


import '../widgets/dashboard/space_dashboard.dart';
import 'channels_dash_model.dart' show ChannelsDash;
import '../../app_scope.dart';
import '../../data/db.dart';
import '../../theme.dart';
import '../brand.dart';
import '../../data/deck_docs.dart';
import 'deck_doc.dart';
import 'deck_library.dart';
import 'deck_live.dart';
import 'deck_new.dart';
import 'deck_shelf_view.dart';
import '../../util/fmt.dart' as fmt;
import '../nav_menu.dart' show parseNavGroups;
import '../widgets/common.dart';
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

/// Deck on the phone (BI26122541): Overview, Documents (every document in the tenant), Boards and Activity.
class DeckChannelView extends StatefulWidget {
  const DeckChannelView({super.key});

  static const tabLabels = ['Documents', 'Boards', 'Shared', 'Activity'];

  @override
  State<DeckChannelView> createState() => _DeckChannelViewState();
}

class _DeckChannelViewState extends State<DeckChannelView> {
  final _tabs = SpaceTabController();
  final _filter = DeckFilterState();

  /// What anyone with a link can open, kept apart from the filter on Documents.
  final _shared = DeckFilterState()..value = const DeckFilter(sharing: 'shared');
  List<String> _recent = const [];
  bool _started = false;

  /// BI26122186: deck's own colours (sail brands.json).
  static final _bars = [Brand.deck.accent, Brand.deck.hi, Brand.deck.lo];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final store = AppScope.of(context).store;
    store.deckLibrary.hydrate().then((_) => store.deckLibrary.refresh());
    _readRecent();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _filter.dispose();
    _shared.dispose();
    super.dispose();
  }

  Future<void> _readRecent() async {
    final v = (await AppScope.of(context).db.getSnapshot(deckRecentKey))?.$1;
    if (mounted) setState(() => _recent = [for (final x in v is List ? v : const []) '$x']);
  }

  Future<void> _open(DeckDoc d) async {
    await openDeckDoc(context, d.id, d.title);
    if (mounted) await _readRecent();
  }

  Widget get _newDocument => SpaceSquircle(key: const Key('deck-new'), icon: Icons.add_rounded, tip: 'New document', onTap: () async {
        await openDeckNew(context);
        if (mounted) await _readRecent();
      });

  void _documents(DeckFilter f) {
    _filter.value = f;
    _tabs.select(1);
  }

  /// Where he left off first, then what is ready to go out, then what changed, then the spaces and folders to open.
  Widget _overview(BuildContext context) {
    final store = AppScope.of(context).store;
    return ListenableBuilder(
      listenable: Listenable.merge([store.deckLibrary, store.deckStudio]),
      builder: (context, _) {
        final lib = DeckLibrary.parse(store.deckLibrary.value);
        final studio = DeckStudio.parse(store.deckStudio.value);
        final now = DateTime.now();
        final waiting = [for (final d in lib.docs) if (d.sent == 'pending_send') d];
        final sent = lib.docs.where((d) => d.sent == 'sent').length;
        final open = lib.docs.where((d) => !d.private).length;
        final week = lib.docs.where((d) => d.updated != null && now.difference(d.updated!).inDays < 7).length;
        final again = [for (final id in _recent) ?lib.byId(id)];
        final withWork = [for (final b in studio.boards) if (b.staged > 0) b]..sort((a, b) => b.staged.compareTo(a.staged));
        final stagedCards = studio.boards.fold(0, (a, b) => a + b.staged);
        final steps = deckDoNext(waiting: waiting.length, boardsWithWork: withWork.length, stagedCards: stagedCards);
        Widget rows(Key key, List<DeckDoc> docs) => Column(key: key, children: [
              for (final d in docs)
                DeckRow(
                  title: d.title,
                  line: [if (d.place.isNotEmpty) d.place, d.status].join(' · '),
                  icon: d.private ? Icons.description_rounded : Icons.link_rounded,
                  trailing: d.updated == null ? '' : fmt.ago(d.updated!.toIso8601String()),
                  onTap: () => _open(d),
                ),
            ]);
        Widget places(Key key, Map<String, int> of, IconData icon, DeckFilter Function(String) to) => Column(key: key, children: [
              for (final e in of.entries.take(8)) DeckRow(title: e.key, line: fmt.plural(e.value, 'document'), icon: icon, onTap: () => _documents(to(e.key))),
            ]);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 96),
          child: Column(children: [
            SpaceDashboard(
            layout: DashLayout.banner,
            key: const Key('deck-dashboard'),
            top: steps.isEmpty ? null : DeckDoNext(steps),
            hero: DashHero(
              main: DashStat(label: 'documents', value: lib.total.toDouble(), icon: Icons.description_rounded, color: Brand.deck.accent,
                  sub: '${fmt.plural(lib.spaces.length, 'space')} · $week changed this week', onTap: () => _documents(const DeckFilter())),
              second: DashStat(label: 'staged', value: stagedCards.toDouble(), icon: Icons.view_kanban_rounded, color: Brand.deck.hi, onTap: () => _tabs.select(2)),
            ),
            side: [
              DashStat(label: 'Open by link', value: open.toDouble(), icon: Icons.link_rounded, color: Brand.deck.hi, onTap: () => _documents(const DeckFilter(sharing: 'shared'))),
              DashStat(label: 'Boards', value: studio.boards.length.toDouble(), icon: Icons.dashboard_customize_rounded, color: Brand.deck.lo, onTap: () => _tabs.select(2)),
            ],
            tri: [
              DashStat(label: 'waiting to send', value: waiting.length.toDouble(), color: waiting.isEmpty ? C.text2 : C.amber, onTap: () => _documents(const DeckFilter(status: 'pending_send'))),
              DashStat(label: 'sent', value: sent.toDouble(), color: Brand.deck.hi, onTap: () => _documents(const DeckFilter(status: 'sent'))),
              DashStat(label: 'private', value: (lib.docs.length - open).toDouble(), color: C.text, onTap: () => _documents(const DeckFilter(sharing: 'private'))),
            ],
            blocks: [
              if (again.isNotEmpty)
                DashBlock(section: 'Continue', lead: true, title: 'Where you left off', accent: Brand.deck.accent, child: rows(const Key('deck-continue'), again.take(3).toList())),
              if (waiting.isNotEmpty)
                DashBlock(section: 'Needs you', title: 'Waiting to send', accent: C.amber, onTap: () => _documents(const DeckFilter(status: 'pending_send')), child: rows(const Key('deck-waiting'), waiting.take(4).toList())),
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
              if (lib.docs.isNotEmpty)
                DashBlock(title: 'Changed last', caption: 'Tap for every document.', accent: Brand.deck.hi, onTap: () => _documents(const DeckFilter()), child: rows(const Key('deck-latest'), lib.docs.take(4).toList())),
              if (lib.spaces.isNotEmpty)
                DashBlock(title: 'Spaces', accent: Brand.deck.lo, child: places(const Key('deck-spaces'), lib.spaces, Icons.workspaces_rounded, (s) => DeckFilter(space: s))),
              if (lib.folders.isNotEmpty)
                DashBlock(title: 'Folders', accent: Brand.deck.lo, child: places(const Key('deck-folders'), lib.folders, Icons.folder_rounded, (s) => DeckFilter(folder: s))),
              if (studio.boards.length > 1)
                DashBlock(title: 'Staged by board', accent: Brand.deck.lo, child: DashBreakdown(items: {for (final b in studio.boards) b.title: b.staged}, colors: _bars)),
            ],
          ),
            TextButton.icon(key: const Key('deck-open-web'), onPressed: () => openDeckWeb(), icon: const Icon(Icons.open_in_new_rounded, size: 16), label: const Text('Open deck on the web')),
          ]),
        );
      },
    );
  }

  /// BD26122351: what changed on deck, day by day; the newest 100.
  Widget _activity(BuildContext context) {
    final store = AppScope.of(context).store;
    return ListenableBuilder(
      listenable: store.deckLibrary,
      builder: (context, _) {
        final events = deckEvents(DeckLibrary.parse(store.deckLibrary.value).docs).take(100).toList();
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 96),
          child: DeckActivityList(events, onOpen: (e) => openDeckDoc(context, e.id, e.title)),
        );
      },
    );
  }

  Widget _boards(BuildContext context) => SnapshotView(
        snapshot: AppScope.of(context).store.deckStudio,
        empty: const EmptyState('No boards yet', 'Boards appear here as they are made on deck.', icon: Icons.dashboard_customize_rounded),
        builder: (context, data) {
          final boards = DeckStudio.parse(data).boards;
          if (boards.isEmpty) return const EmptyState('No boards yet', 'Boards appear here as they are made on deck.', icon: Icons.dashboard_customize_rounded);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final b in boards)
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
        },
      );

  @override
  Widget build(BuildContext context) => SpaceView(
        space: 'deck',
        searchHint: 'Search every document and board',
        onSearch: (c) => Navigator.push<void>(c, MaterialPageRoute(builder: (_) => const DeckSearchScreen())),
        controller: _tabs,
        tabs: [
          SpaceTab('Overview', withTenantLink('deck', '/api/deck/studio', _overview(context)), actions: [_newDocument]),
          SpaceTab(DeckChannelView.tabLabels[0], DeckLibraryView(filter: _filter), actions: [_newDocument]),
          SpaceTab(DeckChannelView.tabLabels[1], _boards(context)),
          SpaceTab(DeckChannelView.tabLabels[2], DeckLibraryView(filter: _shared, base: const DeckFilter(sharing: 'shared'))),
          SpaceTab(DeckChannelView.tabLabels[3], _activity(context)),
        ],
      );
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

/// A document opened from the Docket or from Read later: deck's own document screen.
class DeckDraftScreen extends StatelessWidget {
  const DeckDraftScreen({super.key, required this.id, required this.title});
  final String id;
  final String title;

  @override
  Widget build(BuildContext context) => DeckDocScreen(id: id, title: title);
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

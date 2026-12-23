import 'dart:async';
import '../services/note_attachments.dart';
import '../data/hold_data.dart' show HttpHoldApi;
import '../services/lights_out.dart';
import 'package:flutter/material.dart';
import 'widgets/sync_sheet.dart';
import 'package:flutter/services.dart';

import '../app_scope.dart';
import '../services/cycle_word.dart';
import '../util/equicycle.dart';
import '../data/store.dart' show Snapshot;
import '../data/sync.dart' show SyncPhase;
import '../main.dart' show BrandMark;
import '../readiness/readiness_host.dart';
import '../services/alerts.dart';
import '../services/restore.dart';
import '../theme.dart';
import '../util/fmt.dart' as fmt;
import 'views/articles.dart';
import 'views/audit.dart';
import 'views/calendar.dart';
import 'views/channel_subs.dart';
import 'views/channels_home.dart';
import 'views/chat.dart';
import 'views/circle.dart';
import 'views/isocial.dart';
import 'views/cover_pane.dart';
import 'views/corporate.dart';
import 'views/decisions.dart';
import 'views/accounts_space.dart';
import 'views/hold_space.dart';
import 'views/finance.dart';
import 'views/github.dart';
import 'views/hosted_services.dart';
import 'views/hub.dart';
import 'views/codex.dart';
import 'views/identity.dart';
import 'views/ideas.dart';
import 'views/inbox.dart';
import 'views/jira.dart';
import 'views/journal.dart';
import 'views/learning.dart';
import 'views/media_view.dart';
import 'views/notifications.dart';
import 'views/ops.dart';
import 'views/outbox_view.dart';
import 'views/study_notes_view.dart';
import '../data/lesson_notes.dart' show LessonNotesRepository;
import 'views/planning.dart';
import 'views/practice.dart';
import 'views/projects.dart';
import 'views/beaux_view.dart';
import 'views/tide/tide_home.dart';
import 'views/rhythm.dart';
import 'views/mind_view.dart';
import 'views/settings.dart';
import 'nav_menu.dart';
import 'status_chip.dart';
import 'views/slate.dart';
import 'views/social.dart';
import 'views/spaces.dart';
import 'views/circle_tools.dart';
import 'views/documents.dart';
import 'views/ledger_tools.dart';
import 'views/surfaced.dart';
import 'views/teams.dart';
import 'package:kit_apps/kit_apps.dart' show AppGridButton;

import 'note_spot.dart';
import 'widgets/global_fab.dart';
import 'whats_new_sheet.dart';
import 'widgets/command_palette.dart';
import 'widgets/common.dart';
import 'widgets/space_header.dart' show SpaceOpen;
import '../data/app_errors.dart';
import 'widgets/space_manifest.dart' show spaceTitles;
import 'widgets/nav_bar.dart';
import 'widgets/privacy_veil.dart' show UiTips;
import 'widgets/system_status.dart';
export 'widgets/offline_banner.dart' show OfflineBanner;
import 'widgets/offline_banner.dart';
import 'views/qsail.dart';
import 'views/vitals.dart' show VitalsView;


/// The shell: Command · Channels · Personal · Projects · Settings (5 true tabs).
/// FAB = chat. Hamburger in app bar opens the full navigation menu sheet.
/// Each tab has a horizontal sub-tab strip for inner views.
class Shell extends StatefulWidget {
  const Shell({super.key, this.initialTab = 0, this.initialSub = 0});
  final int initialTab;
  final int initialSub;

  @override
  State<Shell> createState() => _ShellState();
}

// ─── Sub-tab label + view definitions ────────────────────────────────────────
@visibleForTesting
class SubTab {
  const SubTab(this.label, this.view);
  final String label;
  final Widget view;
}

typedef _SubTab = SubTab;

// BN26091012: reordered Calendar before Planning, per Sconl.
// BI26121501 (Sconl, 14 Dec 2026): the bottom tab is Hub, so its landing sub-tab reads HOME; QProw and xKeel move
// here from Work; Alerts closes the row. QSail and xSlate leave (QSail stays in the menu, xSlate goes to Work).
const _commandSubs = [
  // BI26122351 (Sconl, 23 Dec 2026): the hub and home labels swap: the bottom tab reads Home, its landing sub-tab Hub.
  _SubTab('Hub',       HubView()),
  _SubTab('iSignal',   CalendarView()),
  _SubTab('QProw',     ProjectsView(cat: 'product')),
  _SubTab('xKeel',     ProjectsView(cat: 'platform')),
  // BI26121518 (Sconl, 15 Dec 2026): the last Hub tab is Alertx.
  _SubTab('Alertx',    NotificationsView()),
];

// Channels & Personal subs are constructed dynamically (need onNavigate callback).
// They're wired inside _ShellState.

// BN26090606: Portfolio is now the hub-style sub (real PortfolioView --
// Sconl's curated CV/resume links, not the venture-category filter that
// used to sit here), reordered to Portfolio, Corporate, Products,
// Platforms per Sconl's explicit target order.
// BI26092606: Portfolio sub-tab renamed to Practice (PortfolioView unchanged).
// BI26092324: now a real PracticeView (Documents = PortfolioView unchanged,
// plus honest placeholders for Overview/Practices/Codex/Enquiries), matching
// the web console's renderPractice()/PRACTICE_TABS tab for tab.
// BI26100129: Practice carries the Projects dashboard, whose tiles open the siblings.
// BI26112931 (Sconl, 29 Nov 2026): Work is Docket (the landing view, corporate engagements inside), QProw (the
// products), XKeel (the platforms) and iArchitect (his practice, formerly Practice).
List<_SubTab> _projectsSubsFor(void Function(int) openSub) => [
  // BI26121501 (Sconl, 14 Dec 2026): Docket, iArc, QTide, QDeck, xSlate, Teams. QProw and xKeel moved to Hub; QDeck
  // and Teams came from Channels.
  _SubTab('Docket',     CorporateView(onOpenSub: openSub)),
  _SubTab('iArc',       PracticeView(onOpenSub: openSub)),
  // BI26121518 (Sconl, 15 Dec 2026): QTide moved to Channels; Teams folds into Docket's engagements and entities
  // (still in the menu); its slot is toolx, the tools that were in Channels (Jira, social, GitHub).
  const _SubTab('QDeck', DeckChannelView()),
  const _SubTab('xSlate', SlateView()),
  _SubTab('toolx', ToolsView(views: toolViewsIn(null))),
];

// BN26090606: target confirmed by Sconl -- Settings, Files, Ops, Security.
// Media/Audit/Outbox drop from this bottom-nav row (still reachable via
// the hamburger menu, which keeps every tool regardless of this tab's
// 4-item limit). BG26091020: Ops + Security merged into one tab (later
// relabelled back to "Ops", BG26091406) -- Security's stub content now
// renders as a section inside OpsView, so this row was down to 3
// sub-tabs. BG26091303: Backlog added as the 4th, and the tab itself
// relabelled Settings -> Systems (SettingsView() stays index 0/default).
// BI26100131: Settings carries the Systems dashboard, whose tiles open Ops and the Slate Register.
List<_SubTab> _settingsSubsFor(void Function(int) openSub) => [
  _SubTab('Settings', SettingsView(onOpenSub: openSub)),
  // BI26112926: xHold lives in Life only; Systems takes Vitals (fleet and data health) in its place.
  const _SubTab('Accounts', AccountsSpace()),
  const _SubTab('OpSec',    OpsView()),
  const _SubTab('Vitals',   VitalsView()),
];

class _ShellState extends State<Shell> {
  late int _tab;          // 0=Command 1=Channels 2=Projects 3=Personal 4=Systems
  late int _sub;          // sub-tab index within current tab

  // BI26092605: horizontal swipe now moves between the sub-tabs of the
  // current bottom-nav tab (e.g. Inbox -> Teams -> Kanban -> Buffer), never
  // between bottom-nav tabs. The bottom nav changes only when tapped.
  // Each bottom tab has its own PageController (recreated on tab change to
  // guarantee landing at sub 0); tapping a sub-tab animates it with easeOut
  // (240 ms); _sub is committed only in the sub PageView's onPageChanged.
  late final List<PageController> _subControllers;
  Snapshot? _nav;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    _sub = widget.initialSub;
    _subControllers = List.generate(
      5,
      (i) => PageController(initialPage: i == _tab ? _sub : 0),
    );
    ShellJump.instance.addListener(_onJump);
    GlobalFab.instance
      ..shellUp = true
      ..openChat = openChatSheet;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final services = AppScope.of(context);
      _nav = services.store.nav;
      _nav!.hydrate();
      UiTips.instance.ensureLoaded(services.db); // BI26121503
      // BI26121515: lights out, grey evenings and the lights-out notice.
      // BI26121516: note photos and files go to hold through their own resumable queue.
      unawaited(NoteAttachments.wire(HttpHoldApi(services.api), services.db));
      unawaited(LightsOut.instance.load(services.db).then((_) {
        LightsOut.instance.active();
        return AlertService.instance.scheduleLightsOut();
      }));
      _nav!.addListener(_onNav);
      services.sync.onNewAlerts =
          (fresh) => AlertService.instance.showAgentAlerts(fresh);
      services.sync.start();
      // BI26121107: a fresh install pulls every space and the newest phone backup back; other phones back up daily.
      unawaited(RestoreService.of(services).maybeFirstRun(say: (m) {
        // The shell may be gone, or not yet under a Scaffold, by the time a step reports.
        if (!mounted) return;
        try {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m)));
        } catch (_) {}
      }));
      // BI26100531: "What's new" once after an update; never blocks the shell and fails quietly.
      maybeShowWhatsNew(context);
      services.sync.fullSync(wake: true).then((_) async {
        await services.modules.check();
        await services.modules.prefetchAll();
        await services.sms.run();
        await services.sms.correspondence.run();
      });
    });
  }

  void _onJump() {
    if (!mounted) return;
    final sp = ShellJump.instance.space;
    if (sp != null) {
      ShellJump.instance.space = null;
      final label = shellLabelOfSpace[sp] ?? spaceTitles[sp] ?? sp;
      for (var t = 0; t < 5; t++) {
        final i = _subsFor(t).indexWhere((x) => x.label == label);
        if (i < 0) continue;
        if (_tab != t) {
          _subControllers[t].dispose();
          _subControllers[t] = PageController(initialPage: i);
          setState(() {
            _tab = t;
            _sub = i;
          });
        } else {
          _switchSub(i);
        }
        return;
      }
      return;
    }
    final t = ShellJump.instance.target;
    if (t == null) return;
    _switchTab(t.$1);
    if (_sub != t.$2) _switchSub(t.$2);
  }

  @override
  void dispose() {
    GlobalFab.instance.shellUp = false;
    ShellJump.instance.removeListener(_onJump);
    _nav?.removeListener(_onNav);
    for (final c in _subControllers) {
      c.dispose();
    }
    super.dispose();
  }

  /// A new nav can change how many Channels sub-tabs there are; keep the page index inside them.
  void _onNav() {
    if (!mounted) return;
    setState(() {
      final n = _subsFor(_tab).length;
      if (_sub >= n) _sub = n - 1;
    });
  }

  void _switchTab(int t) {
    GlobalFab.instance.foldFan(); // BI26121236
    if (_tab == t) {
      if (_sub != 0) {
        _switchSub(0);
      }
      return;
    }
    _subControllers[t].dispose();
    _subControllers[t] = PageController(initialPage: 0);
    setState(() {
      _tab = t;
      _sub = 0;
    });
  }

  void _switchSub(int s) {
    GlobalFab.instance.foldFan(); // BI26121236
    if (_sub == s) return;
    final controller = _subControllers[_tab];
    if (controller.hasClients) {
      controller.animateToPage(
        s,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    }
  }

  void _onSubPageChanged(int s) {
    GlobalFab.instance.foldFan(); // BI26121236
    if (_sub != s) {
      setState(() => _sub = s);
    }
  }

  // BN26090606: Buffer dropped to hit the 4-sub-tab target -- still
  // reachable via the hamburger menu (Sconl's explicit call, 6 Sep 2026).
  // BN26091013: Inbox is now the default/landing sub-tab, order Inbox,
  // Teams, Kanban, Buffer -- ChannelsHomeView's masonry-tile dashboard
  // drops OUT of the 4-tab bottom row (still reachable via the hamburger
  // menu), same precedent BN26090606 already set for Personal
  // (PersonalHomeView -> RhythmView, a real content view replacing a
  // generic dashboard landing).
  // BI26092637: the sub-tabs come from /api/nav (flow group): Inbox, Deck, Teams, Tools
  // (Kanban, Buffer and GitHub folded into Tools). Press is not a mobile sub-tab.
  List<_SubTab> get _channelSubs {
    final nav = AppScope.of(context).store.nav.value;
    final tools = toolViewsIn(nav);
    return [
      for (final p in channelPlan(nav))
        _SubTab(
          p.label,
          switch (p.kind) {
            ChannelKind.inbox => InboxView(onOpenView: _openChannelView),
            ChannelKind.circle => const ISocialView(),
            ChannelKind.beau => const BeauxView(),
            ChannelKind.tide => const TideHome(),
            ChannelKind.cove => const CoverPane(),
            ChannelKind.deck => const DeckChannelView(),
            ChannelKind.teams => const TeamsView(),
            ChannelKind.tools => ToolsView(views: tools),
          },
        ),
    ];
  }

  /// Opens the Channels sub-tab that holds [view] (a nav view slug), selecting the tool inside Tools.
  void _openChannelView(String view) {
    // BI26121501: QDeck and Teams live in Work now.
    // BI26121518: the tools (Jira, social, GitHub) live in Work as toolx; Teams folds into Docket.
    if (toolViews.contains(view)) ToolsPrefs.instance.select(view, db: AppScope.of(context).db);
    final work = switch (view) {
      'teams' => 'Docket',
      'canvas' || 'deck' => 'QDeck',
      'jira' || 'social' || 'github' => 'toolx',
      _ => null,
    };
    if (work != null) {
      final i = _projectsSubsFor(_switchSub).indexWhere((x) => x.label == work);
      _subControllers[2].dispose();
      _subControllers[2] = PageController(initialPage: i);
      setState(() {
        _tab = 2;
        _sub = i;
      });
      return;
    }
    final plan = channelPlan(AppScope.of(context).store.nav.value);
    final kind = switch (view) {
      'tide' || 'hitch' => ChannelKind.tide,
      _ => ChannelKind.inbox,
    };
    if (toolViews.contains(view)) ToolsPrefs.instance.select(view, db: AppScope.of(context).db);
    final i = plan.indexWhere((p) => p.kind == kind);
    if (i >= 0) _switchSub(i);
  }

  // BN26090606: hub-style sub swapped from PersonalHomeView to RhythmView
  // (was built but never wired into this tab) and relabeled Personal ->
  // Rhythm, matching the webconsole's own Personal-space nav exactly.
  // Ideas dropped to hit the 4-sub-tab target -- still reachable via the
  // hamburger menu (Sconl's explicit call, 6 Sep 2026).
  List<_SubTab> get _personalSubs => [
    _SubTab('Rhythm',    RhythmView(onOpenSub: _switchSub)),
    const _SubTab('iSpark', LearningView()),
    const _SubTab('QFloat',   FinanceView()),
    const _SubTab('xHold',   HoldSpace()),
    // BI26121501 (Sconl, 14 Dec 2026): Codex comes back as the fifth Life sub-tab.
    const _SubTab('Codex',   CodexView()),
  ];

  List<_SubTab> _subsFor(int tab) => switch (tab) {
    0 => _commandSubs,
    1 => _channelSubs,
    2 => _projectsSubsFor(_switchSub),
    3 => _personalSubs,
    4 => _settingsSubsFor(_switchSub),
    _ => _commandSubs,
  };

  // BI26112926 (Sconl, 29 Nov 2026, option A): one unique letter per tab, C I W L S.
  // BI26121501 (Sconl, 14 Dec 2026): Command is Hub (H) and Inbox is Channels (C).
  static const _tabLabels = ['Home', 'Channels', 'Work', 'Personal', 'Systems'];

  Widget _tabBody(BuildContext context, int tab, AppServices services) {
    final subs = _subsFor(tab);
    final safeSubIndex = _sub.clamp(0, subs.length - 1);
    return Column(
      children: [
        // BN26091004: the amber offline banner now mounts in Settings only
        // (index 4) -- every other tab relies on the compact SyncIndicator
        // beside the hamburger instead (see ShellAppBar's actions below).
        if (tab == 4) OfflineBanner(services: services),
        _SubTabBar(
          subs: subs,
          index: safeSubIndex,
          onSelect: _switchSub,
          services: services,
          tab: tab,
        ),
        Expanded(
          child: PageView(
            key: ValueKey('tab_sub_pageview_$tab'),
            controller: _subControllers[tab],
            onPageChanged: _onSubPageChanged,
            children: subs.map((s) => s.view).toList(),
          ),
        ),
      ],
    );
  }

  /// BI26092622: a view's own chip where it declares one (Systems > Backlog), else data freshness.
  StatusChipSource _chipSource(AppServices services) {
    void open(BuildContext c, String title, Widget page) => Navigator.push(
          c,
          MaterialPageRoute(builder: (_) => SecondaryScreen(title: title, child: page)),
        );
    final fallback = FreshnessChipSource(services, open);
    if (_tab == 0) EquicycleYears.instance.ensureLoaded(services.api, services.db);
    final StatusChipSource? specific = switch ((_tab, _sub)) {
      (4, 2) => OpsChipSource(services, open),
      (0, _) => CycleChipSource(open),
      _ => null,
    };
    return ChipSelector(specific, fallback);
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    // 5 Dec 2026: where a note taken from the logo button belongs ("Hub: Command", "iSignal: Life").
    final subs = _subsFor(_tab);
    final subLabel = _sub < subs.length ? subs[_sub].label : _tabLabels[_tab];
    NoteSpots.instance.set(context, NoteSpot(space: subLabel, title: _tabLabels[_tab], where: subLabel));
    return PopScope(
      // Allow the system to pop only when we are already at the root position
      // (tab 0, sub 0). Otherwise step back within the app ourselves.
      canPop: _tab == 0 && _sub == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return; // system handled it (we're at root)
        if (_sub > 0) {
          _switchSub(0);
        } else if (_tab > 0) {
          _switchTab(0);
        }
      },
      child: Scaffold(
        appBar: ShellAppBar(
          title: _tabLabels[_tab],
          chipSource: _chipSource(services),
          // BI26100539: ShellAppBar adds the one SyncIndicator itself; a second one here
          // is what drew two dots.
          onMenu: () => openMenu(context),
        ),
        body: _tabBody(context, _tab, services),
        // 5 Dec 2026: the logo button is app-wide now (GlobalFab, above the navigator); the shell tells it the bottom
        // bar's height so it sits where the Assistant button sat.
        bottomNavigationBar: ReportHeight(
          onHeight: (h) => GlobalFab.instance.barHeight = h,
          child: _BottomBar(
            tab: _tab,
            onTab: _switchTab,
            services: services,
          ),
        ),
      ),
    );
  }
}

/// Opens the navigation menu (BI26092617: a full-screen panel sliding in from the right).
void openMenu(BuildContext context) => openNavMenu(context);

// ─── Sub-tab horizontal strip ─────────────────────────────────────────────────
@visibleForTesting
class SubTabBar extends StatelessWidget {
  const SubTabBar({
    super.key,
    required this.subs,
    required this.index,
    required this.onSelect,
    this.services,
    this.tab,
    this.landingCount,
  });

  final List<SubTab> subs;
  final int index;
  final void Function(int) onSelect;
  final AppServices? services;
  final int? tab;
  final int? landingCount;

  static int? countFor(int tab, AppServices services) {
    switch (tab) {
      case 0: // Command -> Hub: open tasks due today (same as Hub's Today · N)
        final state = fmt.m(services.store.state.value);
        final tasks = fmt.lm(state['tasks']);
        final todays = tasks.where((t) {
          final st = fmt.s(t['STATUS']).toLowerCase();
          return st == 'today';
        }).length;
        return todays > 0 ? todays : null;
      case 1: // Channels -> Inbox: unread inbox items (same filter InboxView uses: STATUS == 'new')
        final state = fmt.m(services.store.state.value);
        final feed = fmt.lm(state['feed']);
        final unread = feed.where((m) => fmt.s(m['STATUS']) == 'new').length;
        return unread > 0 ? unread : null;
      case 2: // Work -> Docket: the corporate engagements running now (BI26112931; it counted portfolio entries before)
        final engagements = fmt.lm(fmt.m(services.store.corporate.value)['engagements']);
        final active = engagements.where((e) {
          final st = fmt.s(e['status']).toLowerCase();
          return st.isEmpty || st == 'active' || st == 'live' || st == 'ongoing';
        }).length;
        return active > 0 ? active : null;
      case 3: // Personal -> Rhythm: today's day blocks
        final dayData = fmt.m(services.store.day.value);
        final blocks = fmt.l(dayData['blocks']);
        return blocks.isNotEmpty ? blocks.length : null;
      case 4: // Systems -> Settings: no count
      default:
        return null;
    }
  }

  static Listenable? listenableFor(int tab, AppServices services) {
    switch (tab) {
      case 0:
      case 1:
        return services.store.state;
      case 2:
        return services.store.portfolio;
      case 3:
        return services.store.day;
      default:
        return null;
    }
  }

  // 5 Dec 2026 (Sconl: "in the primary views in the subtabs like hub, remove the count beside it"): the landing
  // sub-tab is its name alone. countFor stays for the bottom bar's badges.
  Widget _buildLandingTab(BuildContext context, bool selected) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onSelect(0),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        alignment: Alignment.center,
        child: FittedBox(fit: BoxFit.scaleDown, child: Text(
          subs[0].label.toUpperCase(),
          maxLines: 1,
          style: T.label.copyWith(
            // The landing label is Inter ExtraBold (w800) in the app's green, bright when selected and dim
            // when not (BI26100102). T.label itself is untouched: other labels share it.
            fontWeight: FontWeight.w800,
            color: selected ? C.green : C.greenDim,
          ),
        )),
      ),
    );
  }

  Widget _tab(BuildContext context, int i, bool selected) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onSelect(i),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: selected ? NavTint.bg : Colors.transparent,
          borderRadius: BorderRadius.circular(Sz.rSm),
          border: selected ? Border.all(color: NavTint.border) : null,
        ),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              subs[i].label,
              maxLines: 1,
              style: (selected ? T.body2.copyWith(color: NavTint.fg, fontWeight: FontWeight.w600) : T.body2).copyWith(fontSize: 12),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (subs.length <= 1) return const SizedBox.shrink();
    return Container(
      // BI26121517 (Sconl, 15 Dec 2026): a little taller, so the touch area never feels small.
      height: 42,
      decoration: const BoxDecoration(
        color: C.bg,
      ),
      // BI26121501 (Sconl, 14 Dec 2026): every sub-tab fits in one row, no horizontal scroll. Each tab takes room in
      // proportion to its label, and a label that still does not fit scales down rather than wrapping or clipping.
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          for (var i = 0; i < subs.length; i++)
            Expanded(
              flex: subs[i].label.length + 4,
              child: i == 0 ? _buildLandingTab(context, i == index) : _tab(context, i, i == index),
            ),
        ],
      ),
    );
  }
}

typedef _SubTabBar = SubTabBar;



/// App bar shared by the shell and pushed views: brand, title, equicycle
/// context, sync indicator. The shell passes [onMenu] to render a hamburger
/// icon in the actions trailing area; secondary screens omit it and get the
/// back arrow from the navigator instead.
class ShellAppBar extends StatelessWidget implements PreferredSizeWidget {
  const ShellAppBar({
    super.key,
    required this.title,
    this.chipSource,
    this.showBrand = true,
    this.actions = const [],
    this.onMenu,
  });
  final String title;

  /// BI26092622: the subtle status chip after the title. Null means no chip.
  final StatusChipSource? chipSource;
  final bool showBrand;

  /// Screen-specific controls, placed before the sync indicator so the
  /// indicator stays in the same corner on every screen.
  final List<Widget> actions;

  /// When non-null, renders a hamburger icon button as the leading trailing
  /// action. Used by the Shell; secondary screens leave this null.
  final VoidCallback? onMenu;

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final canPop = Navigator.of(context).canPop();
    return AppBar(
      automaticallyImplyLeading: false,
      leading: !showBrand && canPop
          ? IconButton(
              icon: const Icon(Icons.chevron_left_rounded, size: 26),
              tooltip: 'Back',
              onPressed: () {
                HapticFeedback.selectionClick();
                Navigator.of(context).maybePop();
              },
            )
          : null,
      titleSpacing: (showBrand || (!canPop && !showBrand)) ? 14 : 0,
      title: Row(
        children: [
          if (showBrand) ...[
            // Sconl, 29 Nov 2026 (iSpark note): the logo always goes to Hub, never back.
            GestureDetector(
              key: const Key('appbar-logo-hub'),
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                Navigator.of(context).popUntil((r) => r.isFirst);
                ShellJump.instance.go(0, 0);
              },
              child: const BrandMark(size: 26),
            ),
            const SizedBox(width: 10),
          ],
          // BI26101519: the title and the minified cycle line and chip on ONE row. The title is measured
          // first and never cut for the code part; the code part takes what is left and drops to nothing
          // (not to a second line) when there is no room.
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([services.store.state, CycleWordService.instance]),
              builder: (context, _) {
                CycleWordService.instance.attach(services.api);
                final eq = fmt.m(fmt.m(services.store.state.value)['time']);
                final line = withCycleWord(fmt.s(eq['eqShort']), CycleWordService.instance.value);
                return AppBarTitleRow(
                  title: title,
                  trailing: line.isEmpty && chipSource == null
                      ? null
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (line.isNotEmpty)
                              Flexible(
                                child: Text(line,
                                    key: const Key('appbar-cycle-line'),
                                    maxLines: 1,
                                    softWrap: false,
                                    style: T.monoSmall.copyWith(fontSize: 9.5, color: C.text3),
                                    overflow: TextOverflow.ellipsis),
                              ),
                            if (chipSource != null) StatusChipLabel(source: chipSource!, separator: line.isNotEmpty),
                          ],
                        ),
                );
              },
            ),
          ),
        ],
      ),
      actions: [
        // 28 Oct 2026: a screen's own SyncIndicator is dropped here, because the bar always draws the one below; the
        // Study track and course screens each passed one, and the bar showed two clouds.
        ...actions.where((a) => a is! SyncIndicator),
        // BI26092617: the sync indicator, then the app grid and the hamburger, right-most on every view.
        const SyncIndicator(),
        // BI26111903, moved by BI26120611 (Sconl, 6 Dec): sail's app grid sits right beside the hamburger. Every app opens
        // in the system's in-app browser tab; a native module joins `native` when one exists (Beau, empress:BE26111906).
        const AppGridButton(key: Key('appbar-app-grid'), owner: true, current: 'isconl'),
        IconButton(
          icon: const Icon(Icons.menu_rounded),
          tooltip: 'Navigation menu',
          onPressed: () {
            HapticFeedback.selectionClick();
            (onMenu ?? () => openMenu(context))();
          },
        ),
        const SizedBox(width: 4),
      ],
    );
  }
}

/// The title, then the minified code part on the same row (BI26101519). [trailing] is only shown in the
/// width the title leaves free, and only when that is wide enough to read; otherwise the title stands alone.
class AppBarTitleRow extends StatelessWidget {
  const AppBarTitleRow({super.key, required this.title, this.trailing});
  final String title;
  final Widget? trailing;

  static const _gap = 8.0;
  static const _minTrailing = 40.0;

  @override
  Widget build(BuildContext context) {
    final titleText = Text(title, style: T.title, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis);
    final t = trailing;
    if (t == null) return Align(alignment: Alignment.centerLeft, child: titleText);
    return LayoutBuilder(builder: (context, c) {
      final painter = TextPainter(
        text: TextSpan(text: title, style: T.title),
        maxLines: 1,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final left = c.maxWidth - painter.width - _gap;
      if (left < _minTrailing) return Align(alignment: Alignment.centerLeft, child: titleText);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          titleText,
          const SizedBox(width: _gap),
          // BI26111903: the app grid took 44 px of the bar; a chip wider than what is left scales down, never overflows.
          SizedBox(width: left, child: Align(alignment: Alignment.centerLeft, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: t))),
        ],
      );
    });
  }
}

/// The sync mark's state, kept apart from the widget so it can be tested without a service tree.
/// BI26121241: [error] is red: a view could not load (session not found and the like); the sheet lists what failed.
enum SyncMark { synced, waiting, offline, error }

/// BI26100539: green when online with nothing waiting, yellow while a sync runs or changes wait,
/// offline when there is no connection.
SyncMark syncMarkFor({required bool online, required bool busy, required int pending}) {
  if (!online) return SyncMark.offline;
  return busy || pending > 0 ? SyncMark.waiting : SyncMark.synced;
}

/// The words behind the mark: its screen-reader label and its tap message.
String syncMarkLabel(SyncMark mark, int pending) => switch (mark) {
      SyncMark.offline => 'Offline',
      SyncMark.waiting => pending > 0 ? '$pending waiting to sync' : 'Syncing',
      SyncMark.synced => 'All synced',
      SyncMark.error => 'Something failed, tap for details',
    };

/// One stroked cloud in the app bar (BI26100539): green when all is synced, yellow when something
/// waits, a crossed cloud offline. The count lives in the tap message, not a badge.
class SyncCloud extends StatelessWidget {
  const SyncCloud({super.key, required this.mark, required this.label, this.onTap, this.updateAvailable = false, this.count = 0});
  final SyncMark mark;

  /// BI26112941: changes waiting, as a yellow count on the cloud (the strip it replaces is gone).
  final int count;
  final String label;
  final VoidCallback? onTap;

  /// BI26101519: a new release is waiting. Shown as a dot on this one cloud, never as a second icon.
  final bool updateAvailable;

  @override
  Widget build(BuildContext context) {
    final icon = switch (mark) {
      SyncMark.offline => const Icon(Icons.cloud_off_outlined, size: 18, color: C.text3),
      SyncMark.waiting => const Icon(Icons.cloud_outlined, size: 18, color: C.amber),
      SyncMark.synced => const Icon(Icons.cloud_outlined, size: 18, color: C.green),
      SyncMark.error => const Icon(Icons.cloud_outlined, key: Key('sync-cloud-error'), size: 18, color: C.red),
    };
    return Semantics(
      label: updateAvailable ? '$label, update available' : label,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: ExcludeSemantics(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                icon,
                if (count > 0)
                  Positioned(
                    right: -9,
                    top: -7,
                    child: Container(
                      key: const Key('sync-count-badge'),
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      constraints: const BoxConstraints(minWidth: 15),
                      decoration: BoxDecoration(color: C.amber, borderRadius: BorderRadius.circular(8)),
                      child: Text(count > 99 ? '99+' : '$count',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.black, fontSize: 9, fontWeight: FontWeight.w700, height: 1.2)),
                    ),
                  ),
                if (updateAvailable)
                  const Positioned(
                    right: -2,
                    top: -2,
                    child: DecoratedBox(
                      key: Key('sync-update-dot'),
                      decoration: BoxDecoration(color: C.greenBright, shape: BoxShape.circle),
                      child: SizedBox(width: 7, height: 7),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SyncIndicator extends StatelessWidget {
  const SyncIndicator({super.key});

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([services.sync, services.outbox, services.updater, AppErrors.instance]),
      builder: (context, _) {
        final sync = services.sync;
        final pending = services.outbox.pending;
        final base = syncMarkFor(
            online: sync.online, busy: sync.phase != SyncPhase.idle, pending: pending);
        // BI26121241: an open error turns the cloud red, offline or not.
        final mark = AppErrors.instance.any
            ? SyncMark.error
            : sync.online && sync.serverUnreachable
                ? SyncMark.waiting
                : base;
        return SyncCloud(
          mark: mark,
          count: pending,
          updateAvailable: services.updater.updateAvailable,
          label: syncMarkLabel(mark, pending),
          onTap: () {
            HapticFeedback.selectionClick();
            showSyncSheet(context);
          },
        );
      },
    );
  }
}

/// BI26112941: a request to show a tab and sub-tab (the logo asks for Command, Hub). The shell listens.
class ShellJump extends ChangeNotifier {
  ShellJump._();
  static final ShellJump instance = ShellJump._();
  (int, int)? target;
  void go(int tab, int sub) {
    target = (tab, sub);
    space = null;
    notifyListeners();
  }

  /// BI26121213: open a space by its id and one of its views (the hub's quick-nav card). The shell finds which tab
  /// and sub-tab hold the space; the space selects the view.
  String? space;
  void goSpace(String spaceId, String view) {
    SpaceOpen.open(spaceId, view);
    space = spaceId;
    target = null;
    notifyListeners();
  }
}

/// The shell sub-tab label of a space id, where it differs from its dashboard title.
const shellLabelOfSpace = <String, String>{
  'projects-product': 'QProw',
  'projects-platform': 'xKeel',
  'study': 'iSpark',
  'iSpark': 'iSpark',
};

/// Where each tab (0 Command, 1 Inbox, 2 Work, 3 Life, 4 Systems) sits on the bar, and back: Life shows before Work.
const navSlotOfTab = [0, 1, 3, 2, 4];
const navTabOfSlot = [0, 1, 3, 2, 4];

/// BI26101809: the five bottom tabs. Channels, Projects, Personal and Systems wear Sconl's own icons (single-path SVGs
/// traced from his PNGs, under assets/icons/nav/), tinted by the nav: dim at rest, the nav green when selected. Command
/// keeps its glyph.
@visibleForTesting
List<PillNavItem> bottomNavItems({Widget? alerts}) => [
      const PillNavItem(icon: Icons.bolt_rounded, label: 'Home', initial: 'H'),
      const PillNavItem(icon: Icons.share_rounded, label: 'Channels', initial: 'C', svgAsset: 'assets/icons/nav/channels.svg'),
      // Sconl, 29 Nov 2026: Life comes before Work. Only the order shown changes; tab numbers stay (see navSlotOfTab).
      // Sconl, 15 Dec 2026: Life is named Personal (BI26121514).
      const PillNavItem(icon: Icons.person_rounded, label: 'Personal', initial: 'P', svgAsset: 'assets/icons/nav/personal.svg'),
      const PillNavItem(icon: Icons.folder_rounded, label: 'Work', initial: 'W', svgAsset: 'assets/icons/nav/projects.svg'),
      PillNavItem(icon: Icons.settings_rounded, label: 'Systems', initial: 'S', svgAsset: 'assets/icons/nav/systems.svg', badge: alerts),
    ];

/// Command · Channels · Projects · Personal · Settings — 5 true tabs.
/// The floating chat FAB replaces the old Ask slot.
/// The hamburger is now in the app bar; this bar is purely navigational.
class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.tab,
    required this.onTab,
    required this.services,
  });

  final int tab;
  final void Function(int) onTab;
  final AppServices services;

  @override
  Widget build(BuildContext context) {
    // BI26121601 (Sconl, 16 Dec 2026): the green alert count on the Systems tab is gone; alerts live in Hub · Alerts.
    return PillNavBar(
      index: navSlotOfTab[tab],
      onSelect: (slot) => onTab(navTabOfSlot[slot]),
      items: bottomNavItems(),
    );
  }
}


/// Grouped navigation, mirroring the web sidebar exactly.
class MenuSheet extends StatelessWidget {
  const MenuSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final state = fmt.m(services.store.state.value);
    final inboxCount = fmt.i(state['inbox_count']);
    final ideasCount = fmt.i(state['ideas_count']);

    void go(Widget view, String title) {
      Navigator.pop(context);
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => SecondaryScreen(title: title, child: view),
        ),
      );
    }

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.82,
      maxChildSize: 0.95,
      minChildSize: 0.4,
      builder: (ctx, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 30),
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 4),
              decoration: BoxDecoration(
                color: C.borderMid,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          // ── SETTINGS + SEARCH (top row) ───────────────────────
          // BN26090611: matches the web panel's own Settings-left/
          // Search-right single row, moved out of the bottom of Systems.
          // "Search" on web (`#cmd-trigger`) is the command palette
          // (Ctrl+K), not a text-search feature -- this app already has
          // one (`command_palette.dart`, desktop-only until now), so this
          // wires an existing widget in rather than building new search.
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Expanded(
                  child: _topRowButton(ctx, Icons.settings_rounded, 'Settings',
                      () => go(const SettingsView(), 'Settings')),
                ),
                const SizedBox(width: 8),
                _topRowButton(ctx, Icons.search_rounded, null,
                    () => showCommandPalette(
                        ctx, (item) => go(item.builder(), item.label)),
                    square: true),
              ],
            ),
          ),
          // ── COMMAND ──────────────────────────────────────────
          const SectionLabel('Home'),
          _item(ctx, Icons.bolt_rounded, 'Hub',
              () => go(const HubView(), 'Hub')),
          _item(ctx, Icons.calendar_month_rounded, 'iSignal',
              () => go(const CalendarView(), 'iSignal')),
          _item(ctx, Icons.task_alt_rounded, 'xSlate',
              () => go(const SlateView(), 'xSlate')),
          _item(ctx, Icons.explore_rounded, 'Compass',
              () => go(const PlanningView(), 'Compass')),
          _item(ctx, Icons.notifications_rounded, 'Alertx',
              () => go(const NotificationsView(), 'Alertx')),
          // BI26121501: QSail left the Hub sub-tabs; it stays here.
          _item(ctx, Icons.language_rounded, 'QSail',
              () => go(const QSailView(), 'QSail')),
          // ── CHANNELS ─────────────────────────────────────────
          const SectionLabel('Channels'),
          // BN26091013: ChannelsHomeView dropped out of the bottom-nav
          // 4-tab row (Inbox is now the landing tab) -- kept reachable
          // here, same pattern as Buffer/Ideas/Media/Audit/Outbox.
          _item(ctx, Icons.dashboard_rounded, 'Channels',
              () => go(const ChannelsHomeView(), 'Channels')),
          _item(ctx, Icons.flag_rounded, 'Surfaced',
              () => go(const SurfacedView(), 'Surfaced')),
          _item(ctx, Icons.groups_rounded, 'Teams',
              () => go(const TeamsView(), 'Teams')),
          _item(ctx, Icons.inbox_rounded, 'Inbox',
              () => go(const InboxView(), 'Inbox'),
              badge: inboxCount > 0 ? '$inboxCount' : null),
          _item(ctx, Icons.share_rounded, 'Buffer',
              () => go(const SocialView(), 'Buffer')),
          _item(ctx, Icons.view_kanban_rounded, 'Kanban',
              () => go(const JiraView(), 'Kanban')),
          _item(ctx, Icons.code_rounded, 'GitHub',
              () => go(const GithubView(), 'GitHub')),
          // ── PROJECTS ─────────────────────────────────────────
          const SectionLabel('Work'),
          _item(ctx, Icons.rocket_launch_rounded, 'iArc',
              () => go(const PracticeView(), 'iArc')),
          _item(ctx, Icons.inventory_2_rounded, 'Products',
              () => go(const ProjectsView(cat: 'product'), 'Products')),
          _item(ctx, Icons.layers_rounded, 'Platforms',
              () => go(const ProjectsView(cat: 'platform'), 'Platforms')),
          _item(ctx, Icons.apartment_rounded, 'Corporate',
              () => go(const CorporateView(), 'Corporate')),
          // ── PERSONAL ─────────────────────────────────────────
          const SectionLabel('Personal'),
          _item(ctx, Icons.local_fire_department_rounded, 'Rhythm',
              () => go(const RhythmView(), 'Rhythm')),
          _item(ctx, Icons.school_rounded, 'iSpark',
              () => go(const LearningView(), 'iSpark')),
          _item(ctx, Icons.edit_note_rounded, 'Study notes',
              () => go(const StudyNotesView(), 'Study notes'),
              badgeListenable: services.lessonNotes),
          _item(ctx, Icons.account_balance_wallet_rounded, 'QFloat',
              () => go(const FinanceView(), 'QFloat')),
          _item(ctx, Icons.edit_note_rounded, 'QFloat tools',
              () => go(const LedgerToolsScreen(), 'QFloat tools')),
          // BI26100207: Journal and Ideas are one item, Codex, each still on its own route.
          _item(ctx, Icons.auto_stories_rounded, 'Codex',
              () => go(const CodexView(), 'Codex'),
              badge: ideasCount > 0 ? '$ideasCount' : null),
          // BI26100207: the archetype spaces live under Identity, as on the web.
          _item(ctx, Icons.health_and_safety_rounded, 'Readiness',
              () => go(const ReadinessHost(), 'Readiness')),
          _item(ctx, Icons.badge_rounded, 'Identity',
              () => go(const IdentityView(), 'Identity')),
          // ── CIRCLE ───────────────────────────────────────────
          const SectionLabel('Circle'),
          _item(ctx, Icons.favorite_rounded, 'Family',
              () => go(const CircleView(ring: 'family'), 'Family')),
          _item(ctx, Icons.work_rounded, 'Professional',
              () => go(const CircleView(ring: 'professional'), 'Professional')),
          _item(ctx, Icons.celebration_rounded, 'Social',
              () => go(const CircleView(ring: 'social'), 'Social')),
          _item(ctx, Icons.hub_outlined, 'Circle tools',
              () => go(const CircleToolsScreen(), 'Circle tools')),
          _item(ctx, Icons.description_rounded, 'Documents',
              () => go(const DocumentsScreen(), 'Documents')),
          _item(ctx, Icons.contacts_rounded, 'Contacts',
              () => go(const ContactsView(), 'Contacts')),
          // ── SPACES ───────────────────────────────────────────
          const SectionLabel('Spaces'),
          _item(ctx, Icons.hub_rounded, 'All Spaces',
              () => go(const SpacesView(), 'Spaces')),
          // ── SYSTEMS ──────────────────────────────────────────
          // BN26090611: "System" -> "Systems", matching the web panel's
          // own rename (RG26090501). Ops added (new this session, wasn't
          // reachable from the drawer before). Articles/Decisions & Risks/
          // Services/Outbox have no literal web left-panel counterpart
          // (Outbox is a mobile-only offline-queue concept; Services
          // overlaps with the new Ops view but isn't identical -- kept as
          // real, working mobile features rather than dropped to force a
          // 1:1 match with a panel that doesn't have a slot for them) --
          // flagged rather than guessed, see build.md's BN26090611 note.
          const SectionLabel('Systems'),
          // BG26091020: Ops + Security merged into one "Opsec" entry --
          // Security's stub content now renders as a section inside OpsView.
          _item(ctx, Icons.dns_rounded, 'OpSec',
              () => go(const OpsView(), 'OpSec')),
          _item(ctx, Icons.apps_rounded, 'Services',
              () => go(const HostedServicesView(), 'Services')),
          _item(ctx, Icons.folder_rounded, 'xHold',
              () => go(const HoldSpace(), 'xHold')),
          _item(ctx, Icons.alternate_email_rounded, 'Accounts',
              () => go(const AccountsSpace(), 'Accounts')),
          _item(ctx, Icons.play_circle_filled_rounded, 'Media',
              () => go(const MediaView(), 'Media')),
          _item(ctx, Icons.link_rounded, 'Audit',
              () => go(const AuditView(), 'Audit')),
          _item(ctx, Icons.article_rounded, 'Articles',
              () => go(const ArticlesView(), 'Articles')),
          _item(ctx, Icons.gavel_rounded, 'Decisions & Risks',
              () => go(const DecisionsView(), 'Decisions & Risks')),
          _item(ctx, Icons.outbox_rounded, 'Outbox',
              () => go(const OutboxView(), 'Outbox'),
              badgeListenable: services.outbox),
          const SizedBox(height: 18),
          const Divider(),
          const SizedBox(height: 10),
          SystemStatusLines(services: services),
        ],
      ),
    );
  }


  Widget _item(BuildContext context, IconData icon, String label,
      VoidCallback onTap,
      {String? badge, Listenable? badgeListenable}) {
    Widget row = Row(
      children: [
        Icon(icon, size: 17, color: C.text2),
        const SizedBox(width: 12),
        Expanded(child: Text(label, style: T.w500(T.body2))),
        if (badge != null)
          Badge2(badge, color: C.greenDim, textColor: Colors.white),
        if (badgeListenable != null)
          ListenableBuilder(
            listenable: badgeListenable,
            builder: (context, _) {
              final services = AppScope.of(context);
              final n = badgeListenable is LessonNotesRepository
                  ? badgeListenable.waiting
                  : services.outbox.pending;
              return n > 0
                  ? Badge2('$n', color: C.amberBg, textColor: C.amber)
                  : const SizedBox.shrink();
            },
          ),
        const SizedBox(width: 4),
        const Icon(Icons.chevron_right_rounded, size: 16, color: C.text3),
      ],
    );
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(Sz.rMd),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: row,
        ),
      ),
    );
  }

  /// BN26090611: Settings/Search top row. `label == null` renders an
  /// icon-only square button (the Search/command-palette side, matching
  /// the web panel's own icon-only Ctrl+K trigger); otherwise a labeled
  /// pill filling the available width (the Settings side).
  Widget _topRowButton(
      BuildContext context, IconData icon, String? label, VoidCallback onTap,
      {bool square = false}) {
    return Material(
      color: C.surface,
      borderRadius: BorderRadius.circular(Sz.rMd),
      child: InkWell(
        borderRadius: BorderRadius.circular(Sz.rMd),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Padding(
          padding: square
              ? const EdgeInsets.all(12)
              : const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: label == null
              ? Icon(icon, size: 18, color: C.text2)
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 17, color: C.text2),
                    const SizedBox(width: 10),
                    Text(label, style: T.w500(T.body2)),
                  ],
                ),
        ),
      ),
    );
  }

}

/// Wrapper scaffold for views pushed from the Menu.
class SecondaryScreen extends StatelessWidget {
  const SecondaryScreen({super.key, required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // BN26091004: no OfflineBanner here -- ShellAppBar already renders the
    // compact SyncIndicator in this slot whenever onMenu is unset (every
    // pushed secondary screen), so connectivity is already visible without
    // the amber banner duplicating it.
    // BI26100541: every view opened from the menu wears the same bar as the main pages: logo
    // (tap to go back), title, the chips line and the cloud.
    final services = AppScope.of(context);
    // 5 Dec 2026: a note taken here belongs to this view, unless the view says more precisely where it is.
    final spots = NoteSpots.instance;
    if (!spots.hasOwn(context)) spots.set(context, NoteSpot(space: title, where: title), own: false);
    return Scaffold(
      appBar: ShellAppBar(
        title: title,
        chipSource: FreshnessChipSource(
          services,
          (c, t, page) => Navigator.push(
            c,
            MaterialPageRoute(builder: (_) => SecondaryScreen(title: t, child: page)),
          ),
        ),
      ),
      body: child,
      // BI26121514 (Sconl, 15 Dec 2026: "let us have the bottom nav bar visible in all views including this one"): a
      // view opened on top of the shell keeps the bar; a tap closes the stack and opens that tab.
      bottomNavigationBar: GlobalFab.instance.shellUp
          ? SafeArea(
              top: false,
              child: PillNavBar(
                index: -1,
                onSelect: (slot) {
                  Navigator.of(context).popUntil((r) => r.isFirst);
                  ShellJump.instance.go(navTabOfSlot[slot], 0);
                },
                items: bottomNavItems(),
              ),
            )
          : null,
    );
  }
}

/// Resolves a nav route key to its (view, title) pair.
(Widget, String)? viewForNavRoute(String route) {
  var r = route.toLowerCase().trim();
  if (r.startsWith('/')) r = r.substring(1);
  if (r.startsWith('api/')) r = r.substring(4);
  return switch (r) {
    'hub' || 'command' => (const HubView(), 'Hub'),
    'tasks' || 'slate' => (const SlateView(), 'xSlate'),
    'planning' || 'plans' => (const PlanningView(), 'Compass'),
    'calendar' || 'events' => (const CalendarView(), 'iSignal'),
    'notifications' || 'alerts' => (const NotificationsView(), 'Alertx'),
    'channels' => (const ChannelsHomeView(), 'Channels'),
    'teams' => (const TeamsView(), 'Teams'),
    'vela' || 'qsail' => (const QSailView(), 'QSail'),
    'beau' || 'qbeau' || 'beaux' => (const BeauxView(), 'Beaux'),
    'tide' || 'qtide' => (const TideHome(), 'QTide'),
    'surfaced' => (const SurfacedView(), 'Surfaced'),
    'circle-tools' => (const CircleToolsScreen(), 'Circle tools'),
    'documents' || 'writer' || 'quill' => (const DocumentsScreen(), 'Documents'),
    'inbox' => (const InboxView(), 'Inbox'),
    'buffer' || 'social' => (const SocialView(), 'Buffer'),
    'kanban' || 'jira' => (const JiraView(), 'Kanban'),
    'github' => (const GithubView(), 'GitHub'),
    'portfolio' || 'practice' || 'iarchitect' || 'iarch' || 'iarc' => (const PracticeView(), 'iArc'),
    'products' => (const ProjectsView(cat: 'product'), 'Products'),
    'platforms' => (const ProjectsView(cat: 'platform'), 'Platforms'),
    'corporate' => (const CorporateView(), 'Corporate'),
    'rhythm' => (const RhythmView(), 'Rhythm'),
    'wellbeing' || 'mind' || 'mood' || 'mental-state' => (const MindView(), wellbeingName),
    'study' || 'learning' => (const LearningView(), 'iSpark'),
    'ledger-tools' || 'flot-tools' || 'float-tools' => (const LedgerToolsScreen(), 'QFloat tools'),
    'holdings' || 'finance' || 'ledger' || 'flot' || 'float' =>(const FinanceView(), 'QFloat'),
    'codex' => (const CodexView(), 'Codex'),
    'identity' => (const IdentityView(), 'Identity'),
    'readiness' => (const ReadinessHost(), 'Readiness'),
    'journal' => (const JournalView(), 'Journal'),
    'ideas' => (const IdeasView(), 'Ideas'),
    'circle' || 'contacts' => (const ContactsView(), 'Contacts'),
    'family' => (const CircleView(ring: 'family'), 'Family'),
    'professional' => (const CircleView(ring: 'professional'), 'Professional'),
    'social_circle' => (const CircleView(ring: 'social'), 'Social'),
    'spaces' => (const SpacesView(), 'Spaces'),
    'ops' => (const OpsView(), 'OpSec'),
    'services' || 'hosted' => (const HostedServicesView(), 'Services'),
    'files' || 'hold' => (const HoldSpace(), 'xHold'),
    'accounts' => (const AccountsSpace(), 'Accounts'),
    'media' => (const MediaView(), 'Media'),
    'audit' => (const AuditView(), 'Audit'),
    'articles' => (const ArticlesView(), 'Articles'),
    'decisions' => (const DecisionsView(), 'Decisions & Risks'),
    'outbox' => (const OutboxView(), 'Outbox'),
    'notes' || 'study_notes' => (const StudyNotesView(), 'Study notes'),
    'settings' => (const SettingsView(), 'Settings'),
    'backlog' => (const SlateView(), 'xSlate'),
    _ => null,
  };
}

/// Navigates to a view by route name (pushing SecondaryScreen, same as MenuSheet).
void openNavRoute(BuildContext context, String route) {
  final pair = viewForNavRoute(route);
  if (pair != null) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SecondaryScreen(title: pair.$2, child: pair.$1),
      ),
    );
  }
}

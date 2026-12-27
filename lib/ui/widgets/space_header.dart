import 'package:flutter/material.dart';
import '../../data/analytics.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart' show HapticFeedback;

import '../../app_scope.dart';
import '../../data/db.dart';
import '../../theme.dart';
import '../brand.dart';
import '../../util/tab_memory.dart';
import 'common.dart';
import 'quick_pins_menu.dart' show showPinMenu;
import 'space_manifest.dart';
import 'sub_tabs.dart';
import 'global_fab.dart';

/// BI26101802: the header Study set the pattern for, as one widget every sub-tab space wears: a search entry, then
/// exactly three tabs. The search is tailored to the space (its hint names what it finds, its hits are that space's own
/// data) and opens a full search screen. A space with nothing searchable yet passes [filterHits] built from the list it
/// shows, so the box still filters what is on screen.
const int spaceTabCount = 3;

/// BI26102802: the rail is built for up to five destinations, so a space can grow past three without a redesign.
const int spaceMaxTabs = 5;

/// BI26102802 (Sconl's sketch, 28 Oct 2026): how a space moves between its destinations. [rail] is a vertical pill
/// of icons on the right edge, above the floating buttons; [tabs] is the row of tabs under the search entry.
enum SpaceNav { rail, tabs }

/// BI26122360: at this width and wider a space shows its destinations as a top bar, whatever the rail setting.
const spaceTopBarWidth = 900.0;

/// The one switch for every space, read once at start and changed live from Settings > General. Bare widget tests
/// never load it, so they keep [SpaceNav.tabs] and tap tabs as before; the app loads the stored choice, Rail when
/// none is stored.
class SpaceNavMode {
  SpaceNavMode._();

  static final ValueNotifier<SpaceNav> mode = ValueNotifier(SpaceNav.tabs);
  static const _key = 'space.nav.v1';

  static Future<void> load(AppDb db) async {
    try {
      final v = (await db.getSnapshot(_key))?.$1;
      mode.value = v is Map && v['mode'] == 'tabs' ? SpaceNav.tabs : SpaceNav.rail;
    } catch (_) {
      mode.value = SpaceNav.rail;
    }
  }

  static Future<void> set(AppDb db, SpaceNav m) async {
    mode.value = m;
    try {
      await db.putSnapshot(_key, {'mode': m.name});
    } catch (_) {}
  }
}

/// BI26102802: the rail is icon-only, so every destination label in the app has its own icon here, in one table, and
/// a test fails when a space gains a label this table does not know. [SpaceTab.icon] overrides it for one space.
const Map<String, IconData> spaceTabIcons = {
  // BI26102890: the five-destination list (space_manifest.dart). Activity is slot 5 in every space.
  'Activity': Icons.history_rounded,
  // BI26121102, BI26121108: Rhythm's Insights, iSocial's From chats and Publishing.
  'Insights': Icons.insights_rounded,
  'From chats': Icons.forum_rounded,
  'Publishing': Icons.campaign_rounded,
  'Notices': Icons.notifications_rounded,
  'Register': Icons.view_list_rounded,
  'Equicycle': Icons.blur_circular_rounded,
  'Month': Icons.calendar_month_rounded,
  'Planner': Icons.view_week_rounded,
  'Practices': Icons.workspaces_rounded,
  'Platforms': Icons.layers_rounded,
  'Focus': Icons.center_focus_strong_rounded,
  'Assets': Icons.account_balance_rounded,
  'Shared': Icons.share_rounded,
  'Gallery': Icons.photo_library_rounded,
  'Hosts': Icons.computer_rounded,
  'Security': Icons.shield_rounded,
  // Hub, Compass
  'Now': Icons.bolt_rounded,
  'Today': Icons.today_rounded,
  'Services': Icons.dns_rounded,
  'Next': Icons.upcoming_rounded,
  'Later': Icons.more_time_rounded,
  // Slate, Ledger, Practice
  'Overview': Icons.space_dashboard_rounded,
  'Grid': Icons.grid_view_rounded,
  'Asks': Icons.contact_support_rounded,
  'Transactions': Icons.receipt_long_rounded,
  'Plan': Icons.savings_rounded,
  'Documents': Icons.description_rounded,
  'Enquiries': Icons.contact_mail_rounded,
  // Study, Codex
  'Map': Icons.map_rounded,
  // BI26112914, BI26112922: Study's Notes and iSignal's Compass.
  'Notes': Icons.sticky_note_2_rounded,
  'Compass': Icons.stars_outlined, // BI26121329: a rose, not a needle
  'Campus': Icons.school_rounded,
  'Tracks': Icons.route_rounded,
  'Ideas': Icons.lightbulb_rounded,
  'Journals': Icons.menu_book_rounded,
  'Scans': Icons.document_scanner_rounded,
  // Inbox, Tools, Deck
  'Unread': Icons.mark_email_unread_rounded,
  'Waiting': Icons.hourglass_top_rounded,
  'All': Icons.all_inbox_rounded,
  'Jira': Icons.view_kanban_rounded,
  'Social': Icons.forum_rounded,
  'GitHub': Icons.code_rounded,
  'Boards': Icons.dashboard_rounded,
  'Drafts': Icons.edit_note_rounded,
  'Sent': Icons.send_rounded,
  // Corporate, Teams, Projects
  'Entities': Icons.business_rounded,
  'Work': Icons.work_rounded,
  'People': Icons.people_alt_rounded,
  // tide (BI26122186)
  'Pipeline': Icons.view_kanban_rounded,
  'This week': Icons.event_note_rounded,
  'Health': Icons.monitor_heart_rounded,
  'Active': Icons.play_circle_rounded,
  'Building': Icons.construction_rounded,
  'Shipped': Icons.rocket_launch_rounded,
  // Rhythm
  // BI26121233 (Sconl, 12 Dec 2026): a better icon for Habits than the bare repeat arrows: a day on the calendar that comes round again.
  'Habits': Icons.event_repeat_rounded,
  'Year': Icons.calendar_month_rounded,
  // OpSec, Hold, Accounts
  'Logs': Icons.notes_rounded,
  'Browse': Icons.folder_open_rounded,
  'Recent': Icons.history_rounded,
  'Device': Icons.smartphone_rounded,
  'Addresses': Icons.alternate_email_rounded,
  'Sign-ups': Icons.how_to_reg_rounded,
  'Renewals': Icons.event_repeat_rounded,
  'Seats': Icons.smart_toy_rounded,
  // Settings
  'General': Icons.tune_rounded,
  'Study and notes': Icons.sticky_note_2_rounded,
  'Account and sync': Icons.manage_accounts_rounded,
  'Day and night': Icons.nightlight_round,
  'Phone and account': Icons.phone_android_rounded,
};

/// The icon a destination wears on the rail: its own, else the table's, else a plain dot (which the test forbids).
IconData spaceTabIconFor(SpaceTab t) => t.icon ?? spaceTabIcons[t.label] ?? Icons.circle_outlined;

/// One search result: a title, a line under it, and what tapping it opens.
class SpaceHit {
  const SpaceHit({required this.title, this.subtitle = '', this.onOpen, this.tab});
  final String title;
  final String subtitle;

  /// Opens the hit's own detail screen, when the space has one.
  final void Function(BuildContext context)? onOpen;

  /// Otherwise the hit sends the space to the tab that holds it.
  final int? tab;
}

/// The words of [query] must all appear, in any order, in the title or subtitle; case does not matter.
List<SpaceHit> filterHits(List<SpaceHit> all, String query, {int limit = 60}) {
  final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return const [];
  final out = <SpaceHit>[];
  for (final h in all) {
    final hay = '${h.title} ${h.subtitle}'.toLowerCase();
    if (words.every(hay.contains)) {
      out.add(h);
      if (out.length >= limit) break;
    }
  }
  return out;
}

/// Lets a space's own code switch its tab (OpSec jumps to Logs when a service's logs are asked for).
/// BI26121213: a request from outside a space (the hub's quick-nav card) to open one of its views. The space that
/// matches takes it, whether it is already built or builds next, and clears it.
class SpaceOpen {
  SpaceOpen._();
  static final request = ValueNotifier<(String, String)?>(null);
  static void open(String space, String tab) => request.value = (space, tab);
}

class SpaceTabController extends ChangeNotifier {
  int? _requested;
  int? get requested => _requested;
  void select(int tab) {
    _requested = tab;
    notifyListeners();
  }
}

class SpaceTab {
  const SpaceTab(this.label, this.body, {this.icon, this.actions});
  final String label;
  final Widget body;

  /// BI26121517: small squircle buttons this destination shows in the label row, between the label and the search
  /// (at most two, so the row never holds more than three icons; [SpaceHeaderButtons] keeps the limit).
  final List<Widget>? actions;

  /// The rail's icon for this destination when [spaceTabIcons] should not decide it.
  final IconData? icon;
}

/// The search entry that sits above the three tabs. Same look as Study's.
class SpaceSearchEntry extends StatelessWidget {
  const SpaceSearchEntry({super.key, required this.hint, required this.onTap});
  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: onTap,
      child: Row(children: [
        const Icon(Icons.search_rounded, size: 18, color: C.text3),
        const SizedBox(width: 10),
        Expanded(child: Text(hint, style: T.body2.copyWith(color: C.text3), maxLines: 1, overflow: TextOverflow.ellipsis)),
      ]),
    );
  }
}

/// The search entry, then exactly three tabs. [onSearch] opens the space's search; when it is null the entry opens a
/// [SpaceSearchScreen] over [hits].
class SpaceView extends StatefulWidget {
  const SpaceView({
    super.key,
    required this.space,
    this.searchHint,
    required this.tabs,
    this.hits,
    this.onSearch,
    this.initialTab = 0,
    this.searchKey,
    this.subtitle,
    this.subtitleKey,
    this.top,
    this.showSearch = true,
    this.showViewLabel = true,
    this.controller,
    this.openTab,
  }) : assert(tabs.length >= 2 && tabs.length <= spaceMaxTabs, 'a space has two to $spaceMaxTabs destinations');

  /// Stable id for the key prefix and the remembered tab.
  final String space;
  final String? searchHint;
  final List<SpaceTab> tabs;
  final List<SpaceHit> Function(BuildContext)? hits;
  final void Function(BuildContext)? onSearch;
  final int initialTab;
  final Key? searchKey;

  /// A quiet line between the search entry and the tabs.
  final String? subtitle;
  final Key? subtitleKey;

  /// Something that sits above the search entry (OpSec's headline line).
  final Widget? top;
  final bool showSearch;

  /// BI26121210: hub Commander shows the date and time instead of the rail view label.
  final bool showViewLabel;
  final SpaceTabController? controller;

  /// BI26112930: a link that names a destination (a slot index) opens it this once instead of the dashboard.
  final int? openTab;

  @override
  State<SpaceView> createState() => _SpaceViewState();
}

class _SpaceViewState extends State<SpaceView> {
  // BI26102890: the space's own destinations laid onto its five slots (space_manifest.dart).
  List<SpaceTab> get _tabs => fiveDestinations(widget.space, widget.tabs);
  // BI26112930 (Sconl, 29 Nov 2026: "whenever i open a subtab, the landing view must always be the dashboard view,
  // even if i was previously in another view"): a space on the five-slot list always opens on Overview, its
  // dashboard. A space outside the list keeps its own first tab.
  late int _tab = widget.openTab ?? (spaceDestinations.containsKey(widget.space) ? 0 : widget.initialTab);
  int _restored = 0;
  bool _read = false;

  void _seen(int i) {
    final tabs = _tabs;
    if (tabs.isEmpty) return;
    Analytics.instance.viewSpace(widget.space, tabs[i.clamp(0, tabs.length - 1)].label);
  }

  int get _railIndex => (_tab == 0 && isPlannedDestination(_tabs[0])) ? firstRealDestination(_tabs) : _tab.clamp(0, _tabs.length - 1);
  int get _tabsIndex => _tab.clamp(0, widget.tabs.length - 1);

  @override
  void initState() {
    super.initState();
    widget.controller?.addListener(_onRequest);
    SpaceOpen.request.addListener(_onOpenRequest);
    _takeOpenRequest();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _seen(_railIndex);
    });
  }

  /// True when an outside request named this space; the view it named is selected.
  bool _takeOpenRequest() {
    final r = SpaceOpen.request.value;
    if (r == null || r.$1 != widget.space) return false;
    final i = _tabs.indexWhere((t) => t.label == r.$2);
    SpaceOpen.request.value = null;
    if (i < 0) return false;
    _tab = i;
    _restored++;
    _read = true; // the request wins over the remembered tab
    return true;
  }

  void _onOpenRequest() {
    if (!mounted) return;
    final before = _restored;
    _takeOpenRequest();
    if (_restored != before) setState(() {});
  }

  @override
  void dispose() {
    SpaceOpen.request.removeListener(_onOpenRequest);
    widget.controller?.removeListener(_onRequest);
    super.dispose();
  }

  void _onRequest() {
    final t = widget.controller?.requested;
    if (t == null || t < 0 || !mounted) return;
    setState(() {
      _tab = t;
      _restored++;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_read) return;
    _read = true;
    // Spaces on the list land on Overview every time, so the saved tab is not restored for them.
    if (spaceDestinations.containsKey(widget.space)) return;
    try {
      readTabIndex(AppScope.of(context).db, widget.space, _tabs.length).then((saved) {
        if (mounted && saved != null && saved != _tab) {
          setState(() {
            _tab = saved;
            _restored++;
          });
        }
      });
    } catch (_) {
      // No database in scope (a bare widget test): the default tab applies.
    }
  }

  Future<void> _search() async {
    if (!widget.showSearch || widget.searchHint == null) return;
    if (widget.onSearch != null) return widget.onSearch!(context);
    final hint = widget.searchHint!;
    final picked = await Navigator.push<SpaceHit>(
      context,
      MaterialPageRoute(
        builder: (ctx) => SpaceSearchScreen(title: hint, hint: hint, hits: widget.hits?.call(ctx) ?? const []),
      ),
    );
    if (picked?.tab != null && mounted) {
      setState(() {
        _tab = picked!.tab!;
        _restored++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasSearch = widget.showSearch && widget.searchHint != null;
    // A view with no toggle of its own gets the one every rail view has: rail or tabs. Not on a wide window, where the
    // destinations are always the top bar.
    final narrow = MediaQuery.sizeOf(context).width < spaceTopBarWidth;
    List<Widget> buttons(List<Widget>? own) => own != null && own.isNotEmpty ? own : [if (narrow) const SpaceNavToggle()];
    final view = ValueListenableBuilder<SpaceNav>(
      valueListenable: SpaceNavMode.mode,
      builder: (context, mode, _) {
        // BI26122360 (Sconl, 23 Dec 2026): "the rail items become the top bar in each view on the web". On a wide
        // window (the web console, a desktop) a space's destinations are its top bar; the rail is for the phone.
        final rail = mode == SpaceNav.rail && MediaQuery.sizeOf(context).width < spaceTopBarWidth;
        // BI26121210 (Sconl, 12 Dec 2026): in rail mode the view label and the search share ONE row: the label on the
        // left, the search as a squircle icon on the right, so the label costs no extra height.
        final labelRow = rail && widget.showViewLabel;
        final searchInLabel = labelRow && hasSearch;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.top != null)
              Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, hasSearch && !searchInLabel ? 0 : 8),
                child: widget.top,
              ),
            if (hasSearch && !searchInLabel)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: Row(children: [
                  Expanded(
                    child: KeyedSubtree(
                      key: widget.searchKey ?? Key('${widget.space}-search-entry'),
                      child: SpaceSearchEntry(hint: widget.searchHint!, onTap: _search),
                    ),
                  ),
                  // BI26122543: without a label row (a wide window) the pill and the view's buttons sit by the search.
                  if (!labelRow && spaceStatuses[widget.space] != null) ...[
                    const SizedBox(width: 10),
                    StatusPill(spaceStatuses[widget.space]!, brand: headerBrandOf(widget.space)),
                  ],
                  if (!labelRow && buttons(widget.tabs[_tabsIndex].actions).isNotEmpty) ...[
                    const SizedBox(width: 10),
                    SpaceHeaderButtons(brand: headerBrandOf(widget.space), actions: buttons(widget.tabs[_tabsIndex].actions)),
                  ],
                ]),
              ),
            if (widget.subtitle != null && !labelRow)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(widget.subtitle!, key: widget.subtitleKey, style: T.small.copyWith(color: C.text3)),
              ),
            Expanded(
              child: rail
                  ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (labelRow)
                        SpaceViewLabel(
                          space: spaceTitles[widget.space] ?? _titleCase(widget.space),
                          destination: _tabs[_railIndex].label,
                          onName: spaceViewExists(widget.space, _tabs[_railIndex].label) ? () => showPinMenu(context, widget.space, _tabs[_railIndex].label) : null,
                          brand: headerBrandOf(widget.space),
                          status: spaceStatuses[widget.space],
                          search: searchInLabel || buttons(_tabs[_railIndex].actions).isNotEmpty
                              ? SpaceHeaderButtons(
                                  brand: headerBrandOf(widget.space),
                                  actions: buttons(_tabs[_railIndex].actions),
                                  search: searchInLabel
                                      ? KeyedSubtree(
                                          key: widget.searchKey ?? Key('${widget.space}-search-entry'),
                                          child: SpaceSearchButton(hint: widget.searchHint!, onTap: _search),
                                        )
                                      : null,
                                )
                              : null,
                        ),
                      Expanded(
                        child: SpaceRailBody(
                          key: ValueKey('${widget.space}-rail-view-$_restored'),
                          space: widget.space,
                          tabs: _tabs,
                          index: _railIndex,
                          onSelect: (i) {
                            setState(() => _tab = i);
                            _remember(i);
                            _seen(i);
                          },
                        ),
                      ),
                    ])
                  : SubTabs(
                      key: ValueKey('${widget.space}-view-$_restored'),
                      keyPrefix: widget.space,
                      labels: [for (final t in widget.tabs) t.label],
                      initialIndex: _tabsIndex,
                      onChanged: (i) {
                        setState(() => _tab = i); // the buttons beside the search belong to the open view
                        _remember(i);
                        _seen(i);
                      },
                      children: [for (final t in widget.tabs) t.body],
                    ),
            ),
          ],
        );
      },
    );
    final brand = spaceBrands[widget.space];
    return brand == null ? view : Theme(data: brandTheme(context, brand), child: view);
  }

  void _remember(int i) {
    try {
      writeTabIndex(AppScope.of(context).db, widget.space, i);
    } catch (_) {}
  }
}

String _titleCase(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// BI26121104, reshaped by BI26121210: the label at the top of a space in rail mode, on one line. Sconl, 12 Dec 2026:
/// "the first part is the space like ispark and the second part being the rail view itself, the first part in green
/// light font and the rail label in bold white", with the search "a squirrel on the right side of this row".
class SpaceViewLabel extends StatelessWidget {
  const SpaceViewLabel({super.key, required this.space, required this.destination, this.search, this.brand, this.status, this.onName});

  /// BI26122572: a tap on the name opens the view's menu (Pin to Revisit).
  final VoidCallback? onName;

  /// BI26122186: the product's own colour for the space name, and where the product stands (Beta, Pro).
  final Brand? brand;
  final ProductStatus? status;
  final String space;
  final String destination;
  final Widget? search;

  @override
  Widget build(BuildContext context) {
    // Overview is the space's own dashboard, so it is named by the space alone.
    return Padding(
      key: const Key('space-view-label'),
      padding: const EdgeInsets.fromLTRB(18, 6, 12, 6),
      child: Row(children: [
        Expanded(
          child: Row(children: [
        Flexible(
          child: Semantics(
            header: true,
            label: '$space, $destination',
            button: onName != null,
            onTap: onName,
            onTapHint: onName == null ? null : 'open its menu',
            excludeSemantics: true,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              transitionBuilder: (child, a) => FadeTransition(opacity: a, child: child),
              // BI26121305 (Sconl, 13 Dec 2026): "the labels in the rail view, like rhythm . overview the text to be
              // aligned left, not center". AnimatedSwitcher's default layout centres its child, so it is pinned left.
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.centerLeft,
                children: [...previous, ?current],
              ),
              // BI26122543: with a pill and three buttons beside it, a phone has no room for the whole title at full size.
              // It gets smaller instead of losing its end.
              child: GestureDetector(
                key: ValueKey('$space/$destination'),
                behavior: HitTestBehavior.opaque,
                onTap: onName,
                child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text.rich(
                textAlign: TextAlign.left,
                TextSpan(children: [
                  TextSpan(
                    text: space,
                    style: T.headline.copyWith(fontSize: 20, fontWeight: FontWeight.w400, color: brand?.hi ?? C.greenBright),
                  ),
                  // BI26121237 (Sconl, 12 Dec 2026): "the labels for the overview rails need to be like 'Docket . Overview'
                  // not just docket... the dot separator in all of them".
                  ...[
                    TextSpan(
                      text: ' · ',
                      style: T.headline.copyWith(fontSize: 20, fontWeight: FontWeight.w400, color: C.text3),
                    ),
                    TextSpan(
                      text: destination,
                      style: T.headline.copyWith(fontSize: 20, fontWeight: FontWeight.w700, color: Colors.white),
                    ),
                  ],
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ))),
            ),
          ),
        ),
        if (status != null) ...[const SizedBox(width: 8), StatusPill(status!, brand: brand ?? Brand.qmint)],
          ]),
        ),
        if (search != null) ...[const SizedBox(width: 10), search!],
      ]),
    );
  }
}

/// Sconl, 27 Dec 2026: two buttons on every rail view, a toggle and then the search on the far right.
/// The one place a space's header buttons are laid out, all in the product's colour. A second action is a mistake in the view: it stops a debug build and is left out of a released one.
class SpaceHeaderButtons extends StatelessWidget {
  const SpaceHeaderButtons({super.key, required this.brand, this.actions = const [], this.search});
  final Brand brand;
  final List<Widget> actions;
  final Widget? search;

  static const maxActions = 1;

  @override
  Widget build(BuildContext context) {
    assert(actions.length <= maxActions, 'a space header holds the search and at most $maxActions toggle');
    final all = [...actions.take(maxActions), ?search];
    return _HeaderBrand(
      brand: brand,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final (i, b) in all.indexed) ...[if (i > 0) const SizedBox(width: 6), b],
      ]),
    );
  }
}

/// Hands the product's colour to the squircles inside [SpaceHeaderButtons], and to no other button.
class _HeaderBrand extends InheritedWidget {
  const _HeaderBrand({required this.brand, required super.child});
  final Brand brand;

  static Brand? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_HeaderBrand>()?.brand;

  @override
  bool updateShouldNotify(_HeaderBrand old) => old.brand != brand;
}

/// Switches every space between the rail and the tabs, in place. The same setting as Settings, Navigation.
class SpaceNavToggle extends StatelessWidget {
  const SpaceNavToggle({super.key});

  @override
  Widget build(BuildContext context) {
    final rail = SpaceNavMode.mode.value == SpaceNav.rail;
    return SpaceSquircle(
      key: const Key('space-nav-toggle'),
      icon: rail ? Icons.view_week_rounded : Icons.view_sidebar_rounded,
      tip: rail ? 'Show as tabs' : 'Show as a rail',
      onTap: () => SpaceNavMode.set(AppScope.of(context).db, rail ? SpaceNav.tabs : SpaceNav.rail),
    );
  }
}

/// BI26121210: the search as a squircle icon at the right end of the view label row.
class SpaceSearchButton extends StatelessWidget {
  const SpaceSearchButton({super.key, required this.hint, required this.onTap, this.brand});
  final Brand? brand;
  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // BI26122543 (Sconl, 25 Dec 2026): the product's colour, border included. It was green everywhere (BI26121517).
    final brand = this.brand ?? _HeaderBrand.of(context) ?? Brand.qmint;
    final shape = RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14));
    return Tooltip(
      message: hint,
      child: Material(
        color: Colors.transparent,
        shape: shape,
        child: Ink(
          decoration: ShapeDecoration(gradient: brand.grad, shape: shape),
          child: InkWell(
            customBorder: shape,
            onTap: onTap,
            child: SizedBox(width: 42, height: 42, child: Icon(Icons.search_rounded, size: 21, color: brand.on)),
          ),
        ),
      ),
    );
  }
}

/// BI26102802: a space in rail mode. The destination fills the canvas; the rail floats on the right edge, centred
/// over the floating-button column and just above its second small button ([ViewFab] slot 1), as in Sconl's sketch:
/// rail, secondary, secondary, primary. A destination is built the first time it is opened and kept after, so its
/// scroll position and loaded data survive switching away and back, and a space never loads all of them at once.
/// The rail slides off while the canvas scrolls down and comes back on the way up, so it never sits over reading.
class SpaceRailBody extends StatefulWidget {
  const SpaceRailBody({super.key, required this.space, required this.tabs, required this.index, required this.onSelect});

  final String space;
  final List<SpaceTab> tabs;
  final int index;
  final ValueChanged<int> onSelect;

  /// Centred over the 56 dp primary button at the screen's 16 dp margin, the same line [ViewFab] uses.
  static const double right = 16 + 28 - SpaceRail.width / 2;

  /// Clear of two small buttons: [ViewFab] slot 1's top (a small button takes 48 dp with its tap padding), plus a
  /// 10 dp gap, the stack's own spacing.
  static const double bottom = ViewFab.bottom + ViewFab.slotStep + 48 + 10;

  @override
  State<SpaceRailBody> createState() => _SpaceRailBodyState();
}

class _SpaceRailBodyState extends State<SpaceRailBody> {
  late final Set<int> _built = {widget.index};
  bool _shown = true;

  @override
  void didUpdateWidget(covariant SpaceRailBody old) {
    super.didUpdateWidget(old);
    _built.add(widget.index);
    if (old.index != widget.index) _shown = true; // BI26121236: a new view starts with its rail on screen
  }

  bool _onScroll(UserScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    // BI26121236: back at the top, or on a page too short to scroll back up, the rail always returns.
    final atTop = n.metrics.pixels <= n.metrics.minScrollExtent + 8 || n.metrics.maxScrollExtent <= 0;
    // The top check applies only once scrolling settles: a downward drag starts at the top, so testing it on
    // `reverse` kept the rail on screen for good (caught by space_rail_test, 13 Dec 2026).
    final show = switch (n.direction) {
      ScrollDirection.reverse => n.metrics.maxScrollExtent <= 0, // reading on: the rail steps aside, unless nothing scrolls
      ScrollDirection.forward => true, // heading back up: the rail returns
      ScrollDirection.idle => atTop || _shown,
    };
    if (show != _shown) setState(() => _shown = show);
    return false;
  }

  void _select(int i) {
    if (i == widget.index) return;
    HapticFeedback.selectionClick();
    setState(() {
      _built.add(i);
      _shown = true;
    });
    widget.onSelect(i);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: NotificationListener<UserScrollNotification>(
            onNotification: _onScroll,
            child: IndexedStack(
              index: widget.index,
              sizing: StackFit.expand,
              children: [
                for (var i = 0; i < widget.tabs.length; i++)
                  KeyedSubtree(
                    key: ValueKey('${widget.space}-rail-page-$i'),
                    child: _built.contains(i) ? widget.tabs[i].body : const SizedBox.shrink(),
                  ),
              ],
            ),
          ),
        ),
        Positioned(
          right: SpaceRailBody.right,
          bottom: SpaceRailBody.bottom,
          child: AnimatedSlide(
            offset: _shown ? Offset.zero : const Offset(1.6, 0),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: AnimatedOpacity(
              opacity: _shown ? 1 : 0,
              duration: const Duration(milliseconds: 180),
              child: IgnorePointer(
                ignoring: !_shown,
                child: SpaceRail(space: widget.space, tabs: widget.tabs, index: widget.index, onSelect: _select),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The rail itself: a raised pill holding one icon per destination. The active one sits on the nav green's pill with
/// the bright green icon, the rest are dim; each is a 48 dp target whose name shows on long press and is read out by
/// a screen reader.
class SpaceRail extends StatelessWidget {
  const SpaceRail({super.key, required this.space, required this.tabs, required this.index, required this.onSelect});

  final String space;
  final List<SpaceTab> tabs;
  final int index;
  final ValueChanged<int> onSelect;

  static const double width = 56;
  static const double item = 48;

  @override
  Widget build(BuildContext context) {
    // BI26121212: while the logo's fan is open the rail steps aside, so the drawer of buttons never sits on it.
    return ValueListenableBuilder<bool>(
      valueListenable: GlobalFab.instance.fanOpen,
      builder: (context, open, child) => IgnorePointer(
        ignoring: open,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 160),
          opacity: open ? 0 : 1,
          child: child,
        ),
      ),
      child: _rail(context),
    );
  }

  Widget _rail(BuildContext context) {
    final brand = spaceBrands[space];
    return Material(
      key: ValueKey('$space-rail'),
      // Sconl, 29 Nov 2026: no outline, and the whole rail filled with the secondary buttons' green (NavTint.fabBg);
      // the selected destination keeps its green fill and round border.
      color: brand?.solid(0.14) ?? NavTint.fabBg,
      elevation: 3,
      shadowColor: Colors.black54,
      shape: const StadiumBorder(),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: SizedBox(
          width: width,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < tabs.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: _RailItem(
                    key: ValueKey('$space-rail-${tabs[i].label.toLowerCase()}'),
                    label: tabs[i].label,
                    icon: spaceTabIconFor(tabs[i]),
                    selected: i == index,
                    brand: brand,
                    onTap: () => onSelect(i),
                    onHold: spaceViewExists(space, tabs[i].label) ? () => showPinMenu(context, space, tabs[i].label) : null,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({super.key, required this.label, required this.icon, required this.selected, required this.onTap, this.brand, this.onHold});

  /// BI26122572: holding a view opens its menu (Pin to Revisit), which also names it.
  final VoidCallback? onHold;
  final Brand? brand;
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onLongPress: onHold,
      onLongPressHint: onHold == null ? null : 'pin to Revisit',
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        preferBelow: false,
        triggerMode: onHold == null ? null : TooltipTriggerMode.manual, // a mouse still shows it on hover
        child: SizedBox(
          width: SpaceRail.item,
          height: SpaceRail.item,
          child: Material(
            color: selected && brand == null ? NavTint.bgOn : Colors.transparent,
            shape: StadiumBorder(side: selected && brand == null ? const BorderSide(color: NavTint.border) : BorderSide.none),
            child: Ink(
              decoration: selected && brand != null ? ShapeDecoration(gradient: brand!.grad, shape: const StadiumBorder()) : null,
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: onTap,
                onLongPress: onHold,
                child: Icon(icon, size: 22, color: selected ? (brand?.on ?? NavTint.fg) : C.text3),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A plain search screen over a list of hits: a field, then the hits that match every word typed.
class SpaceSearchScreen extends StatefulWidget {
  const SpaceSearchScreen({super.key, required this.title, required this.hint, required this.hits});
  final String title;
  final String hint;
  final List<SpaceHit> hits;

  @override
  State<SpaceSearchScreen> createState() => _SpaceSearchScreenState();
}

class _SpaceSearchScreenState extends State<SpaceSearchScreen> {
  final _field = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final found = filterHits(widget.hits, _q);
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          key: const Key('space-search-field'),
          controller: _field,
          autofocus: true,
          decoration: InputDecoration(hintText: widget.hint, border: InputBorder.none),
          style: T.body,
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      body: _q.trim().isEmpty
          ? const EmptyState('Search', 'Type to search this space.', icon: Icons.search_rounded)
          : found.isEmpty
              ? EmptyState('No matches', 'Nothing here matches "${_q.trim()}".', icon: Icons.search_off_rounded)
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
                  itemCount: found.length,
                  itemBuilder: (ctx, i) => ListTile(
                    key: Key('space-hit-$i'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(found[i].title, style: T.w600(T.body2)),
                    subtitle: found[i].subtitle.isEmpty ? null : Text(found[i].subtitle, style: T.small.copyWith(color: C.text3), maxLines: 2, overflow: TextOverflow.ellipsis),
                    onTap: () {
                      if (found[i].onOpen != null) {
                        found[i].onOpen!(ctx);
                      } else {
                        Navigator.pop(ctx, found[i]);
                      }
                    },
                  ),
                ),
    );
  }
}

/// BI26121517: a grey squircle for the label row ([SpaceTab.actions]); [on] tints it to show which view is open.
class SpaceSquircle extends StatelessWidget {
  const SpaceSquircle({super.key, required this.icon, required this.tip, required this.onTap, this.on = false});
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  final bool on;

  @override
  Widget build(BuildContext context) {
    // BI26122543: in a space's header this wears the product's colour; [on] fills it. Anywhere else it stays grey.
    final brand = _HeaderBrand.of(context);
    // In a product's header the fill is its gradient, so the pressed one is told apart by a light edge.
    final edge = brand == null ? BorderSide(color: on ? C.borderMid : C.border) : (on ? const BorderSide(color: C.text, width: 2) : BorderSide.none);
    final shape = RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14), side: edge);
    return Tooltip(
      message: tip,
      child: Material(
        color: brand == null ? (on ? C.panelHover : C.panel) : Colors.transparent,
        shape: shape,
        child: Ink(
          decoration: brand == null ? null : ShapeDecoration(gradient: brand.grad, shape: shape),
          child: InkWell(
            customBorder: shape,
            onTap: onTap,
            child: SizedBox(width: 42, height: 42, child: Icon(icon, size: 20, color: brand == null ? (on ? C.text : C.text3) : brand.on)),
          ),
        ),
      ),
    );
  }
}

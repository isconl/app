import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_scope.dart';
import '../../main.dart' show BrandMark;
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../views/articles.dart';
import '../views/audit.dart';
import '../views/buffer.dart';
import '../views/calendar.dart';
import '../views/circle.dart';
import '../views/corporate.dart';
import '../views/decisions.dart';
import '../views/finance.dart';
import '../views/github.dart';
import '../views/hosted_services.dart';
import '../views/hub.dart';
import '../views/ideas.dart';
import '../views/inbox.dart';
import '../views/jira.dart';
import '../views/journal.dart';
import '../../features/spark/screens/learning.dart';
import '../views/media_view.dart';
import '../views/notifications.dart';
import '../views/outbox_view.dart';
import '../views/planning.dart';
import '../views/projects.dart';
import '../views/rhythm.dart';
import '../views/settings.dart';
import '../views/spaces.dart';
import '../views/qsail.dart';
import '../views/slate.dart';
import '../views/teams.dart';
import '../nav_structure.dart';
import '../views/accounts_space.dart';
import '../views/beaux_view.dart';
import '../views/channel_subs.dart';
import '../views/codex.dart';
import '../views/cover_pane.dart';
import '../views/hold_space.dart';
import '../views/isocial.dart';
import '../views/ops.dart';
import '../views/practice.dart';
import '../views/product_pane.dart';
import '../views/tide/tide_home.dart';
import '../views/vitals.dart';
import 'common.dart';
import 'system_status.dart';

class NavItem {
  const NavItem(this.id, this.icon, this.label, this.builder);
  final String id;
  final IconData icon;
  final String label;
  final Widget Function() builder;
}

class NavGroup {
  const NavGroup(this.label, this.items);
  final String label;
  final List<NavItem> items;
}

/// BI26122360: the web menu is the app's own structure, read from the one manifest (nav_structure.dart): the five
/// spaces of the bottom bar as its groups, their five sub-tabs as its items, then the Settings folds for views with no
/// tab. Each id builds its view here; [navAliases] resolve by address but draw no line.
final Map<String, (IconData, Widget Function())> _navViews = {
  'hub': (Icons.bolt_rounded, () => const HubView()),
  'calendar': (Icons.calendar_month_rounded, () => const CalendarView()),
  'sail': (Icons.language_rounded, () => const QSailView()),
  'zest': (Icons.fitness_center_rounded, () => const ProductPane.zest()),
  'rope': (Icons.cable_rounded, () => const ProductPane.rope()),
  'qtrue': (Icons.rule_rounded, () => const ProductPane.qtrue()),
  'qprow': (Icons.rocket_launch_rounded, () => const ProjectsView(cat: 'product')),
  'xkeel': (Icons.hub_rounded, () => const ProjectsView(cat: 'platform')),
  'notifications': (Icons.notifications_rounded, () => const NotificationsView()),
  'inbox': (Icons.inbox_rounded, () => const InboxView()),
  'isocial': (Icons.diversity_3_rounded, () => const ISocialView()),
  'tide': (Icons.waves_rounded, () => const TideHome()),
  'cove': (Icons.storefront_rounded, () => const CoverPane()),
  'beau': (Icons.favorite_border_rounded, () => const BeauxView()),
  'corporate': (Icons.apartment_rounded, () => const CorporateView()),
  'practice': (Icons.architecture_rounded, () => const PracticeView()),
  'deck': (Icons.dashboard_customize_rounded, () => const DeckChannelView()),
  'tasks': (Icons.task_alt_rounded, () => const SlateView()),
  'tools': (Icons.handyman_rounded, () => ToolsView(views: toolViewsIn(null))),
  'rhythm': (Icons.local_fire_department_rounded, () => const RhythmView()),
  'learning': (Icons.school_rounded, () => const LearningView()),
  'finance': (Icons.account_balance_wallet_rounded, () => const FinanceView()),
  'files': (Icons.folder_rounded, () => const HoldSpace()),
  'codex': (Icons.menu_book_rounded, () => const CodexView()),
  'settings': (Icons.settings_rounded, () => const SettingsView(showIntegrations: true)),
  'accounts': (Icons.manage_accounts_rounded, () => const AccountsSpace()),
  'opsec': (Icons.shield_rounded, () => const OpsView()),
  'vitals': (Icons.monitor_heart_rounded, () => const VitalsView()),
  'planning': (Icons.explore_rounded, () => const PlanningView()),
  'jira': (Icons.view_kanban_rounded, () => const JiraView()),
  'github': (Icons.code_rounded, () => const GithubView()),
  'buffer': (Icons.share_rounded, () => const BufferView(compose: true)),
  'outbox': (Icons.outbox_rounded, () => const OutboxView()),
  'articles': (Icons.article_rounded, () => const ArticlesView()),
  'decisions': (Icons.gavel_rounded, () => const DecisionsView()),
  'audit': (Icons.link_rounded, () => const AuditView()),
  'media': (Icons.play_circle_filled_rounded, () => const MediaView()),
  'spaces': (Icons.hub_rounded, () => const SpacesView()),
  'projects': (Icons.folder_rounded, () => const ProjectsView()),
  'hosted-services': (Icons.dns_rounded, () => const HostedServicesView()),
  'ideas': (Icons.lightbulb_rounded, () => const IdeasView()),
  'journal': (Icons.auto_stories_rounded, () => const JournalView()),
  'teams': (Icons.groups_rounded, () => const TeamsView()),
  'family': (Icons.favorite_rounded, () => const CircleView(ring: 'family')),
  'professional': (Icons.work_rounded, () => const CircleView(ring: 'professional')),
  'social': (Icons.celebration_rounded, () => const CircleView(ring: 'social')),
};

NavItem _item(String id, String label) {
  final v = _navViews[id]!;
  return NavItem(id, v.$1, label, v.$2);
}

final List<NavGroup> navGroups = [
  for (final g in [...appSpaces, ...settingsFolds]) NavGroup(g.label, [for (final e in g.items) _item(e.id, e.label)]),
];

final List<NavItem> _aliasItems = [for (final a in navAliases) _item(a.$1, a.$2)];

NavItem findNavItem(String id) =>
    [...navGroups.expand((g) => g.items), ..._aliasItems].firstWhere((i) => i.id == id);

/// [findNavItem] for an id that may not exist (a web address, say): null instead of throwing.
NavItem? tryNavItem(String id) {
  for (final i in [...navGroups.expand((g) => g.items), ..._aliasItems]) {
    if (i.id == id) return i;
  }
  return null;
}

/// Persistent left rail for the desktop web console - the sidebar the
/// legacy dashboard has and the mobile app doesn't need (it uses a bottom
/// tab bar + [MenuSheet] instead). Pinned brand header, scrollable nav
/// groups, pinned settings/search/status footer - same three-zone shape as
/// dashboard/style.css's `.sidebar`.
/// Which group holds the nav item for a view.
String? _navGroupForView(String id) {
  for (final g in navGroups) {
    if (g.items.any((i) => i.id == id)) return g.label;
  }
  return null;
}

class SidebarRail extends StatefulWidget {
  const SidebarRail({
    super.key,
    required this.selected,
    required this.onSelect,
    required this.onCommandPalette,
  });

  final String selected;
  final void Function(NavItem) onSelect;
  final VoidCallback onCommandPalette;

  @override
  State<SidebarRail> createState() => _SidebarRailState();
}

/// One group open, ever - whichever holds the active view. Ported from the
/// web console's sidebar (see web/static/app.js's navOpenOnly): no
/// group is pinned, so the rail never shows more than the single group
/// holding the view currently on screen.
class _SidebarRailState extends State<SidebarRail> {
  late String? _openGroup = _navGroupForView(widget.selected);

  @override
  void didUpdateWidget(SidebarRail old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) {
      final g = _navGroupForView(widget.selected);
      if (g != null && g != _openGroup) setState(() => _openGroup = g);
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    return Container(
      width: 230,
      decoration: const BoxDecoration(
        color: C.bgRaised,
        border: Border(right: BorderSide(color: C.border)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
            child: Row(
              children: [
                const BrandMark(size: 30),
                const SizedBox(width: 10),
                Expanded(
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: 'i',
                          style: T.headline.copyWith(
                              fontSize: 17, letterSpacing: -0.3,
                              fontWeight: FontWeight.w700)),
                      TextSpan(text: 'Sconl',
                          style: T.headline.copyWith(
                              fontSize: 17, letterSpacing: -0.3,
                              fontWeight: FontWeight.w300, color: C.green)),
                      TextSpan(text: 'hub',
                          style: T.headline.copyWith(
                              fontSize: 17, letterSpacing: -0.3,
                              fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge(
                  [services.store.state, services.outbox, services.sync]),
              builder: (context, _) {
                final state = fmt.m(services.store.state.value);
                final inboxCount = fmt.i(state['inbox_count']);
                final ideasCount = fmt.i(state['ideas_count']);
                final alertsCount = services.sync.newAlerts;
                final outboxCount = services.outbox.pending;
                String? badgeFor(String id) => switch (id) {
                      'inbox' => inboxCount > 0 ? '$inboxCount' : null,
                      'ideas' => ideasCount > 0 ? '$ideasCount' : null,
                      'notifications' =>
                        alertsCount > 0 ? '$alertsCount' : null,
                      'outbox' => outboxCount > 0 ? '$outboxCount' : null,
                      _ => null,
                    };
                return ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  children: [
                    for (final group in navGroups) ...[
                      InkWell(
                        onTap: () => setState(() =>
                            _openGroup = _openGroup == group.label ? null : group.label),
                        child: SectionLabel(group.label,
                            padding: const EdgeInsets.fromLTRB(6, 14, 6, 6)),
                      ),
                      if (_openGroup == group.label)
                        for (final item in group.items)
                          _RailItem(
                            item: item,
                            selected: item.id == widget.selected,
                            badge: badgeFor(item.id),
                            onTap: () => widget.onSelect(item),
                          ),
                    ],
                  ],
                );
              },
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('Enter the Architect...', style: T.small),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => widget.onSelect(findNavItem('settings')),
                    icon: const Icon(Icons.settings_rounded, size: 15),
                    label: const Text('Settings'),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Command palette (Ctrl+K)',
                  onPressed: widget.onCommandPalette,
                  icon: const Icon(Icons.search_rounded, size: 18),
                  style: IconButton.styleFrom(
                    side: const BorderSide(color: C.border),
                    // BG26091015: app-wide, no full-circle edge buttons.
                    shape: Sz.buttonShape,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
            child: SystemStatusLines(services: services),
          ),
        ],
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem(
      {required this.item,
      required this.selected,
      required this.onTap,
      this.badge});
  final NavItem item;
  final bool selected;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? C.greenBg : Colors.transparent,
        borderRadius: BorderRadius.circular(Sz.rMd),
        child: InkWell(
          borderRadius: BorderRadius.circular(Sz.rMd),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                Icon(item.icon,
                    size: 16, color: selected ? C.greenBright : C.text2),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(item.label,
                      style: T.small.copyWith(
                        color: selected ? C.greenBright : C.text2,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w400,
                      ),
                      overflow: TextOverflow.ellipsis),
                ),
                if (badge != null)
                  Badge2(badge!, color: C.greenDim, textColor: Colors.white),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../nav_structure.dart';
import '../../theme.dart';
import '../widgets/dashboard/space_dashboard.dart';
import 'projects_dash_model.dart';

/// BI26100129: the Projects landing as a dashboard. BI26112930: on the shared iSpark-style layout, like every other
/// space. Tiles with no live source yet say so in their line; none shows an invented number. [onOpenSub] opens the
/// sibling sub-tab (QProw 1, XKeel 2, iArchitect 3).
class ProjectsDashboard extends StatelessWidget {
  const ProjectsDashboard({super.key, required this.dash, this.onOpenSub, this.updatedAt});
  final ProjectsDash dash;
  final void Function(int sub)? onOpenSub;
  final DateTime? updatedAt;

  @override
  Widget build(BuildContext context) {
    int of(String c) => dash.byCategory[c] ?? 0;
    return SpaceDashboard(
      key: const Key('projects-dashboard'),
      hero: DashHero(
        main: DashStat(
          label: 'Projects',
          value: dash.total.toDouble(),
          icon: Icons.account_tree_rounded,
          color: C.greenBright,
          sub: '${of('Practice')} in the practice',
          onTap: onOpenSub == null ? null : () => onOpenSub!(navPlaceOf('xkeel')!.$2),
          detail: (_) => DashBreakdown(items: dash.byCategory),
        ),
        second: DashStat(label: 'products', value: of('Product').toDouble(), icon: Icons.inventory_2_rounded, color: C.amber),
      ),
      side: const [
        DashStat(label: 'Diagnostic bookings', value: 0, icon: Icons.event_available_rounded, color: C.cyan, sub: 'booking not live yet'),
        DashStat(label: 'Open leads', value: 0, icon: Icons.person_search_rounded, color: C.violet, sub: 'needs the CRM (tide)'),
      ],
      tri: [
        DashStat(label: 'practice', value: of('Practice').toDouble(), color: C.green),
        DashStat(label: 'corporate', value: of('Corporate').toDouble(), color: C.cyan),
        DashStat(label: 'platforms', value: of('Platform').toDouble(), color: C.violet),
      ],
      blocks: [
        DashBlock(title: 'Portfolio by category', accent: C.greenBright, child: DashBreakdown(items: dash.byCategory)),
        const DashBlock(title: 'iArc funnel, this month', accent: C.cyan, child: Text('Needs the booking metrics', style: T.small)),
        const DashBlock(title: 'Slate rows closed, 4 weeks', accent: C.amber, child: Text('Needs the Slate counts', style: T.small)),
      ],
    );
  }
}

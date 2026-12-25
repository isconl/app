import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../shell.dart' show SecondaryScreen;
import '../widgets/common.dart';
import '../widgets/space_header.dart';
import 'iarchitect.dart';
import 'portfolio.dart';
import 'practice_leads.dart';
import 'projects.dart';

/// BI26092324 (mobile twin of BI26092323's web row): Practice replaces
/// Portfolio as the Projects space's first tab. Documents is
/// [PortfolioView] unchanged (same `/api/portfolio` data/actions); every
/// other tab is an honest placeholder saying plainly it arrives with the
/// sconl-practice engine -- no faked numbers, matching
/// hub/web/static/app.js's renderPractice()/PRACTICE_TABS exactly, tab
/// for tab, so a later full build (BI26092652) lands on the same shape
/// both platforms already show.
/// BI26121108 (Sconl, 11 Dec 2026: "architect, flesh out and build out the full iarchitect space"): Overview is the
/// practice's own dashboard (practices open and next to open, the leads funnel, the practice's slate work and the
/// latest on its record), then Practices (each practice's gate and leaves), Enquiries and Documents. No placeholders.
const practiceTabLabels = ['Overview', 'Practices', 'Enquiries', 'Documents'];

const _pad = EdgeInsets.fromLTRB(14, 6, 14, 96);

/// BI26122543 (Sconl, 24 Dec 2026: "give mast qprow's place and we'll move them into iarc"): QProw's products board,
/// whole, opened from iArc.
void openQProwBoard(BuildContext context) => Navigator.push<void>(
    context, MaterialPageRoute(builder: (_) => const SecondaryScreen(title: 'QProw', child: ProjectsView(cat: 'product'))));

class PracticeView extends StatefulWidget {
  const PracticeView({super.key, this.onOpenSub});

  /// Opens a sibling Projects sub-tab (Docket 0, QProw 2, xKeel 3).
  final void Function(int sub)? onOpenSub;

  /// The search finds a document and opens the Documents tab. Enquiries are fetched live by their own tab, so they are
  /// searched there.
  static List<SpaceHit> hitsFor(BuildContext context) => [
        for (final i in fmt.lm(fmt.m(AppScope.of(context).store.portfolio.value)['items']))
          if (fmt.s(i['title']).isNotEmpty) SpaceHit(title: fmt.s(i['title']), subtitle: fmt.s(i['url']), tab: 3),
      ];

  @override
  State<PracticeView> createState() => _PracticeViewState();
}

class _PracticeViewState extends State<PracticeView> {
  final _tabs = SpaceTabController();

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final board = [
      SpaceSquircle(key: const Key('iarc-qprow'), icon: Icons.rocket_launch_rounded, tip: 'QProw products', onTap: () => openQProwBoard(context)),
    ];
    return SpaceView(
      space: 'practice',
      controller: _tabs,
      searchHint: 'Search documents and enquiries',
      subtitle: "iArc: Sconl's practice, its gates, its enquiries and its documents",
      hits: PracticeView.hitsFor,
      tabs: [
        SpaceTab(practiceTabLabels[0], SingleChildScrollView(padding: _pad, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ArchitectOverview(onOpenTab: _tabs.select),
          const SizedBox(height: 10),
          Panel(
            key: const Key('iarc-qprow-row'),
            onTap: () => openQProwBoard(context),
            child: Row(children: [
              const Icon(Icons.rocket_launch_rounded, color: C.greenBright, size: 20),
              const SizedBox(width: 12),
              Expanded(child: Text('QProw products', style: T.body2)),
              const Icon(Icons.chevron_right_rounded, color: C.text3),
            ]),
          ),
        ])), actions: board),
        SpaceTab(practiceTabLabels[1], const SingleChildScrollView(padding: _pad, child: ArchitectPractices()), actions: board),
        SpaceTab(practiceTabLabels[2], const SingleChildScrollView(padding: _pad, child: PracticeLeads()), actions: board),
        SpaceTab(practiceTabLabels[3], const PortfolioView(), actions: board),
      ],
    );
  }
}

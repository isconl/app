import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../util/fmt.dart' as fmt;
import '../widgets/space_header.dart';
import 'iarchitect.dart';
import 'portfolio.dart';
import 'practice_leads.dart';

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
    return SpaceView(
      space: 'practice',
      controller: _tabs,
      searchHint: 'Search documents and enquiries',
      subtitle: "iArchitect: Sconl's practice, its gates, its enquiries and its documents",
      hits: PracticeView.hitsFor,
      tabs: [
        SpaceTab(practiceTabLabels[0], SingleChildScrollView(padding: _pad, child: ArchitectOverview(onOpenTab: _tabs.select))),
        SpaceTab(practiceTabLabels[1], const SingleChildScrollView(padding: _pad, child: ArchitectPractices())),
        SpaceTab(practiceTabLabels[2], const SingleChildScrollView(padding: _pad, child: PracticeLeads())),
        SpaceTab(practiceTabLabels[3], const PortfolioView()),
      ],
    );
  }
}

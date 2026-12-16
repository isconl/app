/// BI26121226: the current engagement's outreach, as numbers. Wabba first; any engagement key works.
/// The funnel model and where its numbers come from are in lib/services/engagement_funnel.dart.
library;

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../data/store.dart' show Snapshot;
import '../../services/engagement_funnel.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../widgets/common.dart';

class EngagementAnalyticsView extends StatefulWidget {
  const EngagementAnalyticsView({super.key, this.engagement = 'wabba', this.title, this.funnel});
  final String engagement;
  final String? title;

  /// Tests pass a funnel; the app reads hub, then circle.
  final EngagementFunnel? funnel;

  @override
  State<EngagementAnalyticsView> createState() => _EngagementAnalyticsViewState();
}

class _EngagementAnalyticsViewState extends State<EngagementAnalyticsView> {
  Snapshot? _snap;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.funnel != null || _snap != null) return;
    final app = AppScope.of(context);
    final store = app.store;
    _snap = store.detail('engagement-funnel', widget.engagement, '/api/engagement/funnel?engagement=${Uri.encodeQueryComponent(widget.engagement)}');
    _snap!.hydrate().then((_) {
      if (app.sync.online) _snap!.refresh();
    });
  }

  EngagementFunnel _funnel(BuildContext context) {
    if (widget.funnel != null) return widget.funnel!;
    final v = _snap?.value;
    if (v is Map && v['stages'] is Map) return parseFunnel(widget.engagement, v);
    final people = fmt.lm(fmt.m(AppScope.of(context).store.circle.value)['people']);
    return funnelFromCircle(widget.engagement, people);
  }

  @override
  Widget build(BuildContext context) {
    final listen = <Listenable>[?_snap, if (widget.funnel == null) AppScope.of(context).store.circle];
    return ListenableBuilder(
      listenable: Listenable.merge(listen),
      builder: (context, _) {
        final f = _funnel(context);
        final name = widget.title ?? (widget.engagement.toUpperCase());
        return RefreshIndicator(
          onRefresh: () async => _snap?.refresh(),
          child: ListView(
            key: const Key('engagement-analytics'),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 96),
            children: [
              Text('$name outreach', style: T.headline.copyWith(fontSize: 22)),
              const SizedBox(height: 4),
              Text(
                f.fromServer ? 'From the outreach log' : 'Counted from your circle until the outreach log is live',
                key: const Key('engagement-source'),
                style: T.tiny.copyWith(color: C.text3),
              ),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(child: _Big('Reached', '${f.of('reached')}', C.text, key: const Key('eng-reached'))),
                const SizedBox(width: 8),
                Expanded(child: _Big('Response rate', f.responseRate == null ? '-' : '${f.responseRate}%', C.green)),
                const SizedBox(width: 8),
                Expanded(child: _Big('Calls', '${f.of('call')}', C.cyan)),
                const SizedBox(width: 8),
                Expanded(child: _Big('Candidates', '${f.of('candidate')}', C.amber)),
              ]),
              const SizedBox(height: 14),
              Panel(
                key: const Key('engagement-funnel'),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('Funnel', style: T.title),
                  const SizedBox(height: 10),
                  for (var i = 0; i < funnelStages.length; i++) _FunnelBar(funnel: f, index: i),
                ]),
              ),
              const SizedBox(height: 12),
              Panel(
                key: const Key('engagement-responses'),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('Responses by kind', style: T.title),
                  const SizedBox(height: 8),
                  if (f.responses.isEmpty)
                    Text('No responses sorted yet.', style: T.small.copyWith(color: C.text3))
                  else
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final e in f.responses.entries)
                        Chip(
                          label: Text('${e.key} · ${e.value}', style: T.small),
                          backgroundColor: C.surface,
                          side: const BorderSide(color: C.border),
                        ),
                    ]),
                ]),
              ),
              if (f.days.isNotEmpty) ...[
                const SizedBox(height: 12),
                Panel(
                  key: const Key('engagement-trend'),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text('Last ${f.days.length} days', style: T.title),
                    const SizedBox(height: 4),
                    Text('Reached (grey) and responded (green) each day', style: T.tiny.copyWith(color: C.text3)),
                    const SizedBox(height: 10),
                    SizedBox(height: 90, child: _Trend(days: f.days)),
                  ]),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _Big extends StatelessWidget {
  const _Big(this.label, this.value, this.color, {super.key});
  final String label, value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
      decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: T.headline.copyWith(fontSize: 22, color: color))),
        const SizedBox(height: 2),
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text3)),
      ]),
    );
  }
}

class _FunnelBar extends StatelessWidget {
  const _FunnelBar({required this.funnel, required this.index});
  final EngagementFunnel funnel;
  final int index;

  @override
  Widget build(BuildContext context) {
    final (key, label) = funnelStages[index];
    final top = funnel.of('reached');
    final n = funnel.of(key);
    final share = top == 0 ? 0.0 : n / top;
    final conv = funnel.conversion(index);
    return Padding(
      key: Key('funnel-$key'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        SizedBox(width: 112, child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small)),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: share, minHeight: 10, color: Color.lerp(C.green, C.cyan, index / (funnelStages.length - 1)), backgroundColor: C.surface),
          ),
        ),
        SizedBox(width: 44, child: Text('$n', textAlign: TextAlign.right, style: T.small.copyWith(fontWeight: FontWeight.w600))),
        SizedBox(width: 44, child: Text(conv == null ? '' : '$conv%', textAlign: TextAlign.right, style: T.tiny.copyWith(color: C.text3))),
      ]),
    );
  }
}

class _Trend extends StatelessWidget {
  const _Trend({required this.days});
  final List<FunnelDay> days;

  @override
  Widget build(BuildContext context) {
    final most = days.fold<int>(1, (a, d) => d.reached > a ? d.reached : a);
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      for (final d in days)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Stack(alignment: Alignment.bottomCenter, children: [
              FractionallySizedBox(heightFactor: d.reached / most, child: Container(decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(3)))),
              FractionallySizedBox(heightFactor: d.responded / most, child: Container(decoration: BoxDecoration(color: C.green, borderRadius: BorderRadius.circular(3)))),
            ]),
          ),
        ),
    ]);
  }
}

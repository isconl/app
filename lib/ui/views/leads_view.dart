/// BI26121307: the leads of each outreach stream, each with its dossier, kept on the phone for offline.
///
/// Reads hub `GET /api/tide/outreach/day`, which proxies tide's `/v1/outreach/day` (BT26121301):
/// `{"date": "2026-12-15", "streams": [{"id", "label", "sent", "replied", "target",
///   "leads": [{"id", "name", "role", "company", "country", "fit": [..], "whyNow", "angle",
///              "touches": [{"at", "channel", "note"}]}]}]}`.
/// Until tide serves it, the view says so plainly and shows nothing invented.
library;

import 'package:flutter/material.dart';
import 'package:isconl/ui/widgets/centered_card.dart';

import '../../app_scope.dart';
import '../../data/store.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../widgets/common.dart';
import '../widgets/privacy_veil.dart';

class OutreachStream {
  OutreachStream(this.id, this.label, this.sent, this.replied, this.target, this.leads);
  final String id, label;
  final int sent, replied, target;
  final List<Map<String, dynamic>> leads;

  static int _i(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

  static List<OutreachStream> listFrom(dynamic data) => [
        for (final s in fmt.lm(fmt.m(data)['streams']))
          OutreachStream(fmt.s(s['id']), fmt.s(s['label']).isEmpty ? fmt.s(s['id']) : fmt.s(s['label']), _i(s['sent']),
              _i(s['replied']), _i(s['target']), fmt.lm(s['leads'])),
      ];
}

/// Today's outreach in one line, for Today: "12 of 20 sent, 3 replies", or null when there is nothing to say.
String? outreachTodayLine(dynamic data) {
  final streams = OutreachStream.listFrom(data);
  if (streams.isEmpty) return null;
  final sent = streams.fold<int>(0, (a, s) => a + s.sent);
  final target = streams.fold<int>(0, (a, s) => a + s.target);
  final replied = streams.fold<int>(0, (a, s) => a + s.replied);
  return '${target > 0 ? '$sent of $target' : '$sent'} sent, $replied ${replied == 1 ? 'reply' : 'replies'}';
}

Snapshot outreachSnapshot(BuildContext context) => AppScope.of(context).store.of('outreachDay', '/api/tide/outreach/day');

/// The streams and their leads, as a section inside another list (QTide's pane).
class LeadsSection extends StatelessWidget {
  const LeadsSection({super.key, this.snapshot});

  /// Replaced in tests.
  final Snapshot? snapshot;

  @override
  Widget build(BuildContext context) {
    final snap = snapshot ?? outreachSnapshot(context);
    if (!snap.hasData && !snap.loading && !snap.notServed) snap.refresh();
    return ListenableBuilder(
      listenable: snap,
      builder: (context, _) {
        final streams = OutreachStream.listFrom(snap.value);
        if (streams.isEmpty) {
          return Panel(
            key: const Key('leads-empty'),
            child: Text(
              snap.hasData
                  ? 'No outreach streams today.'
                  : 'Leads arrive from tide once its outreach route is live (BT26121301). Nothing is shown until then.',
              style: T.small.copyWith(color: C.text3),
            ),
          );
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final s in streams) ...[
            SectionLabel('${s.label} · ${s.target > 0 ? '${s.sent} of ${s.target}' : '${s.sent}'} sent · ${s.replied} replied'),
            if (s.leads.isEmpty)
              Text('No leads in this stream yet.', style: T.small.copyWith(color: C.text3))
            else
              for (final l in s.leads)
                Padding(
                  padding: const EdgeInsets.only(bottom: Sz.cardGap),
                  child: Panel(
                    key: Key('lead-${fmt.s(l['id'])}'),
                    onTap: () => openLeadDossier(context, l),
                    child: Row(children: [
                      CircleAvatar(
                        radius: 16,
                        backgroundColor: C.cyan.withValues(alpha: 0.14),
                        child: Text(_initials(fmt.s(l['name'])), style: T.tiny.copyWith(color: C.cyan, fontWeight: FontWeight.w700)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(fmt.s(l['name']), style: T.w600(T.body2)),
                          Text(
                            [fmt.s(l['role']), fmt.s(l['company']), fmt.s(l['country'])].where((x) => x.isNotEmpty).join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: T.small.copyWith(color: C.text3),
                          ),
                        ]),
                      ),
                      Text('${fmt.lm(l['touches']).length}', style: T.monoSmall.copyWith(color: C.text3)),
                      const SizedBox(width: 2),
                      const Icon(Icons.forum_outlined, size: 14, color: C.text3),
                    ]),
                  ),
                ),
          ],
        ]);
      },
    );
  }
}

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
}

/// A lead's dossier: who, why they fit, why now, the angle, and every touch so far.
void openLeadDossier(BuildContext context, Map<String, dynamic> l) {
  Widget label(String s) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 4),
        child: Text(s, style: T.monoSmall.copyWith(fontSize: 10, color: C.text3, letterSpacing: 0.8)),
      );
  final fit = [for (final f in (l['fit'] is List ? l['fit'] as List : const [])) '$f'];
  final touches = fmt.lm(l['touches']);
  showCenteredCard<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: C.panel,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
        child: ListView(
          key: const Key('lead-dossier'),
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          children: [
            Text(fmt.s(l['name']), style: T.headline.copyWith(fontSize: 22)),
            Text([fmt.s(l['role']), fmt.s(l['company']), fmt.s(l['country'])].where((x) => x.isNotEmpty).join(' · '),
                style: T.small.copyWith(color: C.text2)),
            if (fit.isNotEmpty) ...[
              label('WHY THEY FIT'),
              for (final f in fit) Text('· $f', style: T.body2.copyWith(height: 1.45)),
            ],
            if (fmt.s(l['whyNow']).isNotEmpty) ...[label('WHY NOW'), VeilText(fmt.s(l['whyNow']), style: T.body2)],
            if (fmt.s(l['angle']).isNotEmpty) ...[label('ANGLE'), VeilText(fmt.s(l['angle']), style: T.body2)],
            label('TOUCHES'),
            if (touches.isEmpty) Text('No touches yet.', style: T.small.copyWith(color: C.text3)),
            for (final t in touches)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 84, child: Text(fmt.s(t['at']).split('T').first, style: T.monoSmall.copyWith(color: C.text3))),
                  Expanded(
                    child: Text(
                      [fmt.s(t['channel']), fmt.s(t['note'])].where((x) => x.isNotEmpty).join(': '),
                      style: T.small.copyWith(color: C.text2),
                    ),
                  ),
                ]),
              ),
          ],
        ),
      ),
    ),
  );
}

/// BI26121307: today's outreach counts on Today, under the revenue actions. Hidden until tide answers.
class OutreachTodayCard extends StatelessWidget {
  const OutreachTodayCard({super.key, this.snapshot});
  final Snapshot? snapshot;

  @override
  Widget build(BuildContext context) {
    final snap = snapshot ?? outreachSnapshot(context);
    if (!snap.hasData && !snap.loading && !snap.notServed) snap.refresh();
    return ListenableBuilder(
      listenable: snap,
      builder: (context, _) {
        final line = outreachTodayLine(snap.value);
        if (line == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: Sz.cardGap),
          child: Panel(
            key: const Key('outreach-today'),
            child: Row(children: [
              const Icon(Icons.waves_rounded, size: 18, color: C.cyan),
              const SizedBox(width: 10),
              Expanded(child: Text('Outreach today', style: T.w600(T.body2))),
              Text(line, style: T.small.copyWith(color: C.text2)),
            ]),
          ),
        );
      },
    );
  }
}

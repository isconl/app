import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../shell.dart' show SecondaryScreen;
import '../widgets/common.dart';
import '../widgets/dashboard/space_dashboard.dart';
import 'buffer.dart';
import 'circle.dart';

/// Social (5 Dec 2026, Sconl: "have the social view designed well and fully built, and fleshed out, and functional,
/// and populated with actual data from the server"). It used to be Buffer alone, and Buffer has no live route on the
/// light fleet, so it showed nothing. Now it is the people side of his life, from circle's own data: who is due a
/// word, who he talked to lately, how his circles and channels stand, the chat imports waiting for a decision, and
/// publishing (Buffer) underneath, saying plainly when it is not connected.
class SocialView extends StatefulWidget {
  const SocialView({super.key, this.compose = false});
  final bool compose;

  @override
  State<SocialView> createState() => _SocialViewState();
}

class _SocialViewState extends State<SocialView> {
  int? _proposals;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadProposals());
  }

  Future<void> _loadProposals() async {
    try {
      final res = await AppScope.of(context).api.getJson('/api/circle/import-chat/proposals');
      final m = fmt.m(res);
      final n = fmt.lm(m['proposals']).length + fmt.lm(m['suggestions']).length;
      if (mounted) setState(() => _proposals = n);
    } catch (_) {
      if (mounted) setState(() => _proposals = null);
    }
  }

  void _open(String title, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SecondaryScreen(title: title, child: page)));

  static DateTime? _when(Object? v) => DateTime.tryParse(fmt.s(v));

  static IconData channelIcon(String c) => switch (c.toLowerCase()) {
        'whatsapp' || 'wa' => Icons.chat_rounded,
        'linkedin' => Icons.work_outline_rounded,
        'email' || 'mail' => Icons.mail_outline_rounded,
        'phone' || 'call' || 'sms' => Icons.call_rounded,
        'teams' => Icons.groups_rounded,
        'telegram' => Icons.send_rounded,
        _ => Icons.forum_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    return SnapshotView(
        snapshot: services.store.circle,
        builder: (context, data) {
          final people = fmt.lm(fmt.m(data)['people']);
          final now = DateTime.now();
          final due = people.where((p) => p['dueIn'] != null && fmt.i(p['dueIn'], 9999) <= 0).toList()
            ..sort((a, b) => fmt.i(a['dueIn']).compareTo(fmt.i(b['dueIn'])));
          final soon = people.where((p) => fmt.i(p['dueIn'], 9999) > 0 && fmt.i(p['dueIn'], 9999) <= 7).length;
          final touched = people.where((p) {
            final t = _when(p['lastTouch']);
            return t != null && now.difference(t).inDays < 7;
          }).toList()
            ..sort((a, b) => (_when(b['lastTouch']) ?? DateTime(2000)).compareTo(_when(a['lastTouch']) ?? DateTime(2000)));
          final byCircle = <String, int>{};
          final byChannel = <String, int>{};
          for (final p in people) {
            final ring = fmt.s(p['CIRCLE']).trim();
            final key = ring.isEmpty || ring == '-' ? 'Unsorted' : ring;
            byCircle[key] = (byCircle[key] ?? 0) + 1;
            final ch = fmt.s(p['CHANNEL']).trim();
            if (ch.isNotEmpty && ch != '-') byChannel[ch] = (byChannel[ch] ?? 0) + 1;
          }
          final rings = byCircle.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
          final channels = byChannel.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

          return Column(
            key: const Key('social-view'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SpaceDashboard(
                hero: DashHero(
                  main: DashStat(
                    label: 'People',
                    value: people.length.toDouble(),
                    icon: Icons.diversity_3_rounded,
                    sub: '${rings.length} circles',
                    onTap: () => _open('Circle', const SingleChildScrollView(padding: EdgeInsets.all(14), child: CircleView())),
                  ),
                  second: DashStat(label: 'due a word', value: due.length.toDouble(), icon: Icons.notifications_active_outlined, color: C.amber),
                ),
                side: [
                  DashStat(label: 'Talked to this week', value: touched.length.toDouble(), icon: Icons.forum_rounded, color: C.cyan),
                  DashStat(
                    label: 'Chat imports waiting',
                    value: (_proposals ?? 0).toDouble(),
                    icon: Icons.move_to_inbox_rounded,
                    color: C.violet,
                    sub: _proposals == null ? 'not read yet' : null,
                  ),
                ],
                tri: [
                  DashStat(label: 'due this week', value: soon.toDouble(), color: C.amber),
                  DashStat(label: 'channels', value: channels.length.toDouble(), color: C.green),
                  DashStat(label: 'circles', value: rings.length.toDouble(), color: C.violet),
                ],
              ),
              const SizedBox(height: 6),
              SectionLabel('Reach out · ${due.length}'),
              if (due.isEmpty)
                const Panel(child: Text('No one is overdue. Everyone has heard from you inside their rhythm.'))
              else
                for (final p in due.take(8)) _personRow(p, overdue: true),
              SectionLabel('Lately · ${touched.length}'),
              if (touched.isEmpty)
                const Panel(child: Text('No touches logged in the last seven days.'))
              else
                for (final p in touched.take(8)) _personRow(p),
              if (rings.isNotEmpty) ...[
                const SectionLabel('Circles'),
                Panel(
                  child: Column(children: [
                    for (final r in rings) _bar(r.key, r.value, people.length, C.violet),
                  ]),
                ),
              ],
              if (channels.isNotEmpty) ...[
                const SectionLabel('Channels'),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final c in channels)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(Sz.rButton), border: Border.all(color: C.border)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(channelIcon(c.key), size: 16, color: C.greenBright),
                        const SizedBox(width: 6),
                        Text(c.key, style: T.small.copyWith(color: C.text)),
                        const SizedBox(width: 6),
                        Text('${c.value}', style: T.small.copyWith(color: C.text3)),
                      ]),
                    ),
                ]),
              ],
              const SectionLabel('Publishing'),
              BufferView(compose: widget.compose),
            ],
          );
        },
    );
  }

  Widget _bar(String label, int n, int total, Color c) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          SizedBox(width: 96, child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small)),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: total == 0 ? 0 : n / total, minHeight: 8, color: c, backgroundColor: C.surface),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(width: 28, child: Text('$n', textAlign: TextAlign.right, style: T.small.copyWith(color: C.text3))),
        ]),
      );

  Widget _personRow(Map<String, dynamic> p, {bool overdue = false}) {
    final name = fmt.s(p['NAME']);
    final role = fmt.s(p['ROLE']);
    final ch = fmt.s(p['CHANNEL']);
    final due = fmt.i(p['dueIn'], 9999);
    final last = fmt.s(p['lastTouch']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: C.panel,
        borderRadius: BorderRadius.circular(Sz.rMd),
        child: InkWell(
          borderRadius: BorderRadius.circular(Sz.rMd),
          onTap: () => _open('Circle', SingleChildScrollView(padding: const EdgeInsets.all(14), child: CircleView(ring: fmt.s(p['CIRCLE'])))),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(Sz.rMd), border: Border.all(color: C.border)),
            child: Row(children: [
              CircleAvatar(
                radius: 17,
                backgroundColor: overdue ? C.amberBg : C.greenBg,
                child: Text(name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase(),
                    style: T.w600(T.small).copyWith(color: overdue ? C.amber : C.greenBright)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.w600(T.body2).copyWith(color: C.text)),
                  Text(
                    [
                      if (role.isNotEmpty && role != '-') role,
                      if (overdue) (due == 0 ? 'due today' : '${-due} days over') else if (last.isNotEmpty) 'touched ${fmt.ago(last)}',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.tiny.copyWith(color: overdue ? C.amber : C.text3),
                  ),
                ]),
              ),
              if (ch.isNotEmpty && ch != '-') Icon(channelIcon(ch), size: 16, color: C.text3),
            ]),
          ),
        ),
      ),
    );
  }
}

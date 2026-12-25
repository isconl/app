import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../shell.dart' show SecondaryScreen;
import '../widgets/common.dart';
import '../widgets/dashboard/space_dashboard.dart';
import 'buffer.dart';
import 'chat_proposals.dart';
import 'circle.dart';

/// Social (5 Dec 2026, Sconl: "have the social view designed well and fully built, and fleshed out, and functional,
/// and populated with actual data from the server"). It used to be Buffer alone, and Buffer has no live route on the
/// light fleet, so it showed nothing. Now it is the people side of his life, from circle's own data: who is due a
/// word, who he talked to lately, how his circles and channels stand, the chat imports waiting for a decision, and
/// publishing (Buffer) underneath, saying plainly when it is not connected.
class SocialView extends StatefulWidget {
  const SocialView({super.key, this.compose = false, this.publishing = true});

  /// Days until this person is due a touch (zero or less is due now); shared with the Systems Today row.
  static int? dueInOf(Map<String, dynamic> p, DateTime now) => _SocialViewState.dueInOf(p, now);
  final bool compose;

  /// Shows the Publishing row (Buffer). iSocial keeps Publishing as its own tab, so its Overview leaves it out.
  final bool publishing;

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

  /// BI26121008: only 26 of 876 people had a circle and none a cadence, so nobody was ever "due" and the tiles read 0.
  /// A person with no CADENCE_DAYS now takes a rhythm from their group (family weekly, close and work fortnightly,
  /// candidates monthly), and is due when their last touch is older than that. The server's own dueIn still wins.
  static int? defaultCadence(Map<String, dynamic> p) {
    final c = fmt.i(p['CADENCE_DAYS'], 0);
    if (c > 0) return c;
    final g = '${fmt.s(p['GROUP'])} ${fmt.s(p['CIRCLE'])}'.toLowerCase();
    if (g.contains('family')) return 7;
    if (g.contains('personal') || g.contains('friend') || g.contains('inner')) return 14;
    if (g.contains('wabba') || g.contains('viva') || g.contains('business') || g.contains('work')) return 14;
    if (g.contains('candidate')) return 30;
    return null;
  }

  static int? dueInOf(Map<String, dynamic> p, DateTime now) {
    if (p['dueIn'] != null) return fmt.i(p['dueIn']);
    final cad = defaultCadence(p);
    final last = _when(p['lastTouch']);
    if (cad == null || last == null) return null;
    return cad - now.difference(last).inDays;
  }

  static bool isSorted(Map<String, dynamic> p) {
    final c = fmt.s(p['CIRCLE']).trim(), g = fmt.s(p['GROUP']).trim();
    return (c.isNotEmpty && c != '-') || (g.isNotEmpty && g != '-');
  }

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
          for (final p in people) {
            p['dueIn'] = dueInOf(p, now);
          }
          final due = people.where((p) => p['dueIn'] != null && fmt.i(p['dueIn'], 9999) <= 0).toList()
            ..sort((a, b) => fmt.i(a['dueIn']).compareTo(fmt.i(b['dueIn'])));
          final soon = people.where((p) => fmt.i(p['dueIn'], 9999) > 0 && fmt.i(p['dueIn'], 9999) <= 7).length;
          final sorted = people.where(isSorted).length;
          final names = {for (final p in people) fmt.s(p['ID']): fmt.s(p['NAME'])};
          void openReview() => _open('From your chats', ChatProposalsView(names: names));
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
                page: 'isocial-dashboard',
                layout: DashLayout.mirror,
                hero: DashHero(
                  main: DashStat(
                    label: 'People',
                    value: people.length.toDouble(),
                    icon: Icons.diversity_3_rounded,
                    sub: '$sorted sorted · ${people.length - sorted} to sort',
                    onTap: () => _open('Circle', const CircleView()),
                  ),
                  second: DashStat(label: 'due a word', value: due.length.toDouble(), icon: Icons.notifications_active_outlined, color: C.amber),
                ),
                side: [
                  DashStat(label: 'Talked to this week', value: touched.length.toDouble(), icon: Icons.forum_rounded, color: C.cyan),
                  DashStat(
                    label: 'From your chats, to review',
                    value: (_proposals ?? 0).toDouble(),
                    icon: Icons.move_to_inbox_rounded,
                    color: C.violet,
                    sub: _proposals == null ? 'could not load' : 'asks, commitments, facts',
                    onTap: openReview,
                  ),
                ],
                tri: [
                  DashStat(label: 'due this week', value: soon.toDouble(), color: C.amber),
                  DashStat(label: 'channels', value: channels.length.toDouble(), color: C.green),
                  DashStat(label: 'circles', value: rings.length.toDouble(), color: C.violet),
                ],
              ),
              const SizedBox(height: 6),
              if ((_proposals ?? 0) > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: Sz.cardGap),
                  child: Panel(
                    child: Row(children: [
                      const Icon(Icons.move_to_inbox_rounded, color: C.violet),
                      const SizedBox(width: 10),
                      Expanded(child: Text('$_proposals things from your chats are waiting: asks, commitments and facts about people.', style: T.body2)),
                      FilledButton.tonal(onPressed: openReview, child: const Text('Review')),
                    ]),
                  ),
                ),
              SectionLabel('Reach out · ${due.length}'),
              if (due.isEmpty)
                Panel(
                  child: Text(sorted < 30
                      ? 'Only $sorted of ${people.length} people are in a circle, so few have a rhythm yet. Sort people into family, friends or work in Circle and their reminders start.'
                      : 'No one is overdue. Everyone has heard from you inside their rhythm.'),
                )
              else
                for (final p in due.take(8)) _personRow(p, overdue: true),
              SectionLabel('Lately · ${touched.length}'),
              if (touched.isEmpty)
                const Panel(child: Text('No touches logged in the last seven days.'))
              else
                for (final p in touched.take(8)) _personRow(p),
              if (people.length > sorted)
                Padding(
                  padding: const EdgeInsets.only(bottom: Sz.cardGap),
                  child: Panel(
                    child: Row(children: [
                      const Icon(Icons.sort_rounded, color: C.amber),
                      const SizedBox(width: 10),
                      Expanded(child: Text('${people.length - sorted} people are not in any circle yet.', style: T.body2)),
                      TextButton(
                        onPressed: () => _open('Circle', const CircleView()),
                        child: const Text('Sort'),
                      ),
                    ]),
                  ),
                ),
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
              // BI26121108: Buffer scrolls on its own, so it opens on its own screen rather than nesting inside this one.
              if (widget.publishing) ...[
                const SectionLabel('Publishing'),
                Panel(
                  key: const Key('social-publishing'),
                  onTap: () => _open('Publishing', BufferView(compose: widget.compose)),
                  child: Row(children: [
                    const Icon(Icons.campaign_rounded, color: C.greenBright),
                    const SizedBox(width: 10),
                    Expanded(child: Text('Scheduled posts and channels on Buffer', style: T.body2)),
                    const Icon(Icons.chevron_right_rounded, color: C.text3),
                  ]),
                ),
              ],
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
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PersonScreen(person: p))),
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

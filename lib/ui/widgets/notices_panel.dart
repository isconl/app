/// BI26121214 (Sconl, 12 Dec 2026: "Notices space has been empty for a long time, build and flesh it out").
///
/// Hub's Notices: everything in iSconl that needs him, in one list, most pressing first. Each line says what and opens
/// where it is dealt with: changes the server refused or still waiting, spaces behind on this phone, an app update,
/// decisions and blockers waiting in xSlate, and the newest unread notifications.
library;

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../services/slate_hub_client.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../shell.dart' show SecondaryScreen, ShellJump;
import '../update_flow.dart';
import '../views/notifications.dart';
import 'common.dart';
import 'sync_sheet.dart';

class Notice {
  const Notice({required this.key, required this.icon, required this.color, required this.title, this.sub = '', this.rank = 5, this.onTap});
  final String key;
  final IconData icon;
  final Color color;
  final String title, sub;

  /// Lower is more pressing.
  final int rank;
  final void Function(BuildContext)? onTap;
}

/// Orders notices most pressing first, then by title. Pure, so it is tested.
List<Notice> orderNotices(List<Notice> all) => [...all]..sort((a, b) {
    final r = a.rank.compareTo(b.rank);
    return r != 0 ? r : a.title.compareTo(b.title);
  });

class NoticesPanel extends StatefulWidget {
  const NoticesPanel({super.key, this.slate});

  /// Tests pass the decisions and blockers counts; the app asks hub's slate view.
  final Future<(int decisions, int blockers)> Function()? slate;

  @override
  State<NoticesPanel> createState() => _NoticesPanelState();
}

class _NoticesPanelState extends State<NoticesPanel> {
  Future<(int, int)>? _slate;
  Future<List<Map<String, dynamic>>>? _history;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = AppScope.of(context);
    _slate ??= (widget.slate ??
            () async {
              final c = HubSlateClient(s.api);
              final d = await c.decisions();
              final b = await c.blockers();
              return (d.length, b.length);
            })()
        .catchError((_) => (0, 0));
    _history ??= s.outbox.history().catchError((_) => <Map<String, dynamic>>[]);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([s.sync, s.outbox, s.updater, s.store.notifications]),
      builder: (context, _) => FutureBuilder<List<Object>>(
        future: Future.wait<Object>([_slate!, _history!]),
        builder: (context, snap) {
          final (decisions, blockers) = snap.data == null ? (0, 0) : snap.data![0] as (int, int);
          final history = snap.data == null ? const <Map<String, dynamic>>[] : snap.data![1] as List<Map<String, dynamic>>;
          final refused = history.where((r) => fmt.s(r['status']) == 'failed').length;
          final waiting = s.outbox.pending;
          final picture = s.sync.picture;
          final unread = [
            for (final n in fmt.lm(fmt.m(s.store.notifications.value)['notifications']))
              if (fmt.s(n['STATUS']).toLowerCase() == 'new') n,
          ];
          final notices = orderNotices([
            if (refused > 0)
              Notice(
                key: 'refused',
                icon: Icons.error_outline_rounded,
                color: C.red,
                title: '${fmt.plural(refused, 'change')} the server refused',
                sub: 'Open sync to see why and send again',
                rank: 0,
                onTap: showSyncSheet,
              ),
            if (s.updater.updateAvailable)
              Notice(
                key: 'update',
                icon: Icons.system_update_rounded,
                color: C.cyan,
                title: 'iSconl v${s.updater.latestVersion} is ready',
                sub: 'Tap to update',
                rank: 1,
                onTap: (ctx) => runUpdateFlow(ctx, s.updater),
              ),
            if (decisions > 0)
              Notice(
                key: 'decisions',
                icon: Icons.how_to_vote_rounded,
                color: C.amber,
                title: '${fmt.plural(decisions, 'decision')} waiting for you',
                sub: 'In xSlate',
                rank: 2,
                onTap: (_) => ShellJump.instance.goSpace('slate', 'Overview'),
              ),
            if (blockers > 0)
              Notice(
                key: 'blockers',
                icon: Icons.front_hand_rounded,
                color: C.amber,
                title: '${fmt.plural(blockers, 'blocker')} need your hands',
                sub: 'In xSlate',
                rank: 2,
                onTap: (_) => ShellJump.instance.goSpace('slate', 'Overview'),
              ),
            if (waiting > 0)
              Notice(
                key: 'waiting',
                icon: Icons.cloud_upload_rounded,
                color: C.amber,
                title: '${fmt.plural(waiting, 'change')} waiting to sync',
                sub: s.sync.online ? 'Going out now' : 'Sends when there is signal',
                rank: 3,
                onTap: showSyncSheet,
              ),
            if (picture.total > 0 && !picture.allFresh && s.sync.online)
              Notice(
                key: 'behind',
                icon: Icons.sync_problem_rounded,
                color: C.text2,
                title: '${picture.total - picture.fresh} of ${picture.total} spaces behind on this phone',
                sub: picture.behind.take(3).map((b) => b.label).join(', '),
                rank: 4,
                onTap: showSyncSheet,
              ),
            for (final n in unread.take(6))
              Notice(
                key: 'n-${fmt.s(n['ID'])}',
                icon: fmt.s(n['SEVERITY']).toLowerCase() == 'high' ? Icons.priority_high_rounded : Icons.notifications_rounded,
                color: fmt.s(n['SEVERITY']).toLowerCase() == 'high' ? C.red : C.green,
                title: fmt.s(n['TITLE']).isEmpty ? 'Notice' : fmt.s(n['TITLE']),
                sub: [fmt.s(n['SOURCE']), fmt.s(n['BODY'])].where((x) => x.isNotEmpty).join(' · '),
                rank: fmt.s(n['SEVERITY']).toLowerCase() == 'high' ? 1 : 5,
                onTap: (ctx) => Navigator.push(
                  ctx,
                  MaterialPageRoute(builder: (_) => const SecondaryScreen(title: 'Notifications', child: NotificationsView())),
                ),
              ),
          ]);
          return ListView(
            key: const Key('notices-panel'),
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 96),
            children: [
              if (notices.isEmpty)
                Panel(
                  child: Row(children: [
                    const Icon(Icons.check_circle_rounded, color: C.green),
                    const SizedBox(width: 12),
                    Expanded(child: Text('Nothing needs you right now.', key: const Key('notices-clear'), style: T.body2)),
                  ]),
                )
              else
                for (final n in notices)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: C.panel,
                      shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: C.border)),
                      child: InkWell(
                        key: Key('notice-${n.key}'),
                        customBorder: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
                        onTap: n.onTap == null ? null : () => n.onTap!(context),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(color: n.color.withValues(alpha: 0.14), shape: BoxShape.circle),
                              child: Icon(n.icon, size: 18, color: n.color),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(n.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.body2.copyWith(color: C.text, fontWeight: FontWeight.w600)),
                                if (n.sub.isNotEmpty)
                                  Text(n.sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text3)),
                              ]),
                            ),
                            if (n.onTap != null) const Icon(Icons.chevron_right_rounded, color: C.text3),
                          ]),
                        ),
                      ),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

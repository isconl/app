/// BI26112941 (Sconl, 29 Nov 2026, iSpark note): the yellow "waiting to sync" strip took space at the top of every
/// view. It now lives on the app bar's cloud as a yellow count, and a tap opens this sheet: where sync stands, when the
/// server last answered, and every change waiting, grouped by the space it came from, with a Sync now button.
library;

import 'package:flutter/material.dart';
import 'package:isconl/ui/widgets/centered_card.dart';

import '../../app_scope.dart';
import '../../data/app_errors.dart';
import '../../data/sync.dart';
import '../../data/sync_state.dart';
import '../../services/restore.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import 'common.dart';

/// Changes waiting or refused, grouped by the view that made them. Pure, so it is tested.
Map<String, List<Map<String, dynamic>>> groupWaiting(List<Map<String, dynamic>> history) {
  final out = <String, List<Map<String, dynamic>>>{};
  for (final r in history) {
    final st = fmt.s(r['status']);
    if (st != 'pending' && st != 'failed') continue;
    final view = fmt.s(r['view']).isEmpty ? 'other' : fmt.s(r['view']);
    out.putIfAbsent(view, () => []).add(r);
  }
  return out;
}

Future<void> showSyncSheet(BuildContext context) {
  final services = AppScope.of(context);
  return showCenteredCard<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: C.bgRaised,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.55,
      minChildSize: 0.3,
      maxChildSize: 0.9,
      builder: (ctx, scroll) => ListenableBuilder(
        listenable: Listenable.merge([services.sync, services.outbox, AppErrors.instance]),
        builder: (ctx, _) {
          final sync = services.sync;
          final pending = services.outbox.pending;
          final (icon, color, headline) = !sync.online
              ? (Icons.cloud_off_rounded, C.text3, 'Offline')
              : sync.serverUnreachable
                  ? (Icons.cloud_queue_rounded, C.amber, 'Server unreachable')
                  : pending > 0
                      ? (Icons.cloud_upload_rounded, C.amber, '$pending waiting to sync')
                      : (Icons.cloud_done_rounded, C.green, 'All synced');
          final at = sync.servedFromCacheAt;
          return ListView(
            key: const Key('sync-sheet'),
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
            children: [
              Row(children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
                  child: Icon(icon, color: color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(headline, style: T.title.copyWith(color: color == C.text3 ? C.text : color)),
                    Text(
                      !sync.online
                          ? 'Reading your local copy. Every change is kept and goes out when a network is back.'
                          : sync.serverUnreachable
                              ? 'Showing what is on this phone${at == null ? '' : ', last updated ${fmt.ago(at.toIso8601String())}'}.'
                              : sync.statusLine,
                      style: T.small.copyWith(color: C.text3),
                    ),
                  ]),
                ),
              ]),
              if (AppErrors.instance.any) ...[
                const SizedBox(height: 14),
                AppErrorsList(
                  errors: AppErrors.instance.open,
                  onSignIn: () {
                    Navigator.of(ctx).pop();
                    services.session.logout();
                  },
                ),
              ],
              const SizedBox(height: 14),
              FilledButton.icon(
                key: const Key('sync-now'),
                onPressed: sync.online ? () => sync.fullSync() : null,
                icon: const Icon(Icons.sync_rounded, size: 18),
                label: const Text('Sync now'),
              ),
              const SizedBox(height: 8),
              // BI26121220: a phone that is behind another can pull every space and the newest backup again.
              OutlinedButton.icon(
                key: const Key('sync-pull-all'),
                onPressed: sync.online && sync.phase == SyncPhase.idle
                    ? () async {
                        final r = RestoreService.of(services);
                        final ok = await r.restore();
                        if (ctx.mounted) {
                          toast(ctx, ok ? 'Everything pulled: ${r.lastSummary?.line ?? 'every space'}' : (r.error ?? 'Pull failed'),
                              error: !ok);
                        }
                      }
                    : null,
                icon: const Icon(Icons.cloud_download_rounded, size: 18),
                label: const Text('Pull everything again'),
              ),
              const SizedBox(height: 18),
              SpacesSyncList(picture: sync.picture),
              const SizedBox(height: 18),
              FutureBuilder<List<Map<String, dynamic>>>(
                future: services.outbox.history(),
                builder: (ctx, snap) {
                  final groups = groupWaiting(snap.data ?? const []);
                  if (snap.connectionState != ConnectionState.done) return const SizedBox(height: 40);
                  if (groups.isEmpty) return Text('Nothing is waiting.', style: T.small.copyWith(color: C.text3));
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (final e in groups.entries) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 6),
                        child: Text('${e.key.toUpperCase()} · ${e.value.length}',
                            style: T.monoSmall.copyWith(fontSize: 10, color: C.text3, letterSpacing: 0.8)),
                      ),
                      for (final r in e.value)
                        Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(10), border: Border.all(color: C.border)),
                          child: Row(children: [
                            Icon(fmt.s(r['status']) == 'failed' ? Icons.error_outline_rounded : Icons.schedule_rounded,
                                size: 16, color: fmt.s(r['status']) == 'failed' ? C.red : C.amber),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(fmt.s(r['label']), style: T.body2),
                                if (fmt.s(r['status']) == 'failed' && fmt.s(r['error']).isNotEmpty)
                                  Text(fmt.s(r['error']), maxLines: 2, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.red)),
                              ]),
                            ),
                            Text(fmt.ago(DateTime.fromMillisecondsSinceEpoch(fmt.i(r['created_at'])).toIso8601String()), style: T.monoSmall),
                          ]),
                        ),
                    ],
                  ]);
                },
              ),
            ],
          );
        },
      ),
    ),
  );
}

/// Every space with where it stands, behind first. BI26121220.
class SpacesSyncList extends StatelessWidget {
  const SpacesSyncList({super.key, required this.picture});
  final SyncPicture picture;

  @override
  Widget build(BuildContext context) {
    return Column(key: const Key('sync-spaces'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('SPACES · ${picture.line.toUpperCase()}', style: T.monoSmall.copyWith(fontSize: 10, color: C.text3, letterSpacing: 0.8)),
      const SizedBox(height: 6),
      for (final sp in picture.spaces)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Icon(
              switch (sp.state) {
                SpaceSync.fresh => Icons.check_circle_rounded,
                SpaceSync.stale => Icons.schedule_rounded,
                SpaceSync.failed => Icons.error_outline_rounded,
                SpaceSync.never => Icons.radio_button_unchecked_rounded,
                SpaceSync.unserved => Icons.do_not_disturb_on_outlined,
              },
              size: 15,
              color: switch (sp.state) {
                SpaceSync.fresh => C.green,
                SpaceSync.stale => C.amber,
                SpaceSync.failed => C.red,
                SpaceSync.never => C.text3,
                SpaceSync.unserved => C.text3,
              },
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(sp.label, style: T.body2)),
            Text(
              sp.state == SpaceSync.unserved
                  ? 'not on this server yet'
                  : sp.state == SpaceSync.failed
                  ? 'failed'
                  : sp.at == null
                      ? 'never pulled'
                      : fmt.ago(sp.at!.toIso8601String()),
              style: T.monoSmall.copyWith(color: sp.state == SpaceSync.failed ? C.red : C.text3),
            ),
          ]),
        ),
    ]);
  }
}

/// BI26121241: the errors that used to be red panels across a view, one line each, with Retry (and Sign in again
/// when the sign-in is gone).
class AppErrorsList extends StatelessWidget {
  const AppErrorsList({super.key, required this.errors, this.onSignIn});
  final List<AppError> errors;
  final VoidCallback? onSignIn;

  @override
  Widget build(BuildContext context) {
    final session = errors.any((e) => e.isSession);
    return Container(
      key: const Key('sync-errors'),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
      decoration: BoxDecoration(
        color: C.redBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: C.red.withValues(alpha: 0.4)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('FAILED · ${errors.length}', style: T.monoSmall.copyWith(fontSize: 10, color: C.red, letterSpacing: 0.8)),
        const SizedBox(height: 4),
        for (final e in errors)
          Row(children: [
            const Icon(Icons.error_outline_rounded, size: 15, color: C.red),
            const SizedBox(width: 8),
            Expanded(child: Text(e.message, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text2))),
            if (e.retry != null) TextButton(onPressed: e.retry, child: const Text('Retry')),
          ]),
        if (session && onSignIn != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('sync-sign-in-again'),
              onPressed: onSignIn,
              icon: const Icon(Icons.login_rounded, size: 16),
              label: const Text('Sign in again'),
            ),
          ),
      ]),
    );
  }
}

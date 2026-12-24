import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../shell.dart' show openNavRoute;
import '../../services/home_focus.dart';
import '../../util/freshness.dart';
import 'as_of_line.dart';
import 'common.dart';
import 'home_sources.dart';

/// BI26092624: the web's checkpoint on the mobile Hub, between the date block and the ring console.
/// The copy (label, heading, subhead, status) comes from `GET /api/checkpoint`; nothing is composed
/// here but the layout. The snapshot is cached, so it shows offline. With no cache and no endpoint
/// the section is not drawn at all.
/// BI26122353: it follows the clock. The card looks again every minute and when the app comes back, asks the server when
/// its copy is ten minutes old, and once the block that copy was written in is over it says what is next from the
/// cached plan and today's revenue actions (lib/services/home_focus.dart), so it never shows a past hour's focus.
class CheckpointCard extends StatefulWidget {
  const CheckpointCard({super.key});

  @override
  State<CheckpointCard> createState() => _CheckpointCardState();
}

class _CheckpointCardState extends State<CheckpointCard> with ClockwiseCard<CheckpointCard> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final store = AppScope.of(context).store;
      store.checkpoint.hydrate().then((_) {
        if (mounted) store.checkpoint.refresh();
      });
      RevenueSources.of(store).hydrate();
    });
  }

  @override
  void onClock() {
    final store = AppScope.of(context).store;
    final now = DateTime.now();
    final over = !checkpointIsCurrent(fmt.m(store.day.value), store.checkpoint.fetchedAt, now);
    store.checkpoint.ensureFresh(maxAge: over ? Duration.zero : const Duration(minutes: 10));
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final snap = store.checkpoint;
    final sources = RevenueSources.of(store);
    return ListenableBuilder(
      listenable: Listenable.merge([snap, store.day, ...sources.all]),
      builder: (context, _) {
        final v = fmt.m(snap.value);
        final now = DateTime.now();
        // A server with no checkpoint and a phone with none kept: the section is not drawn.
        if (fmt.s(v['heading']).isEmpty) return const SizedBox.shrink();
        final cp = resolveCheckpoint(server: v, fetchedAt: snap.fetchedAt ?? now, day: store.day.value, actions: sources.actions(now), now: now);
        if (cp == null) return const SizedBox.shrink();
        final heading = cp.heading, route = cp.route, subhead = cp.subhead, status = cp.status;
        return Padding(
          padding: EdgeInsets.zero, // BI26122359
          child: Panel(
            padding: EdgeInsets.zero,
            // BI26100541: a faint green wash for contrast (about 9% green over the panel).
            color: Color.alphaBlend(C.green.withValues(alpha: 0.09), C.panel),
            onTap: route.isEmpty ? null : () => openNavRoute(context, route),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(key: const Key('checkpoint-edge'), width: 3, color: C.green),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(Sz.pad),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            cp.label,
                            key: const Key('checkpoint-label'),
                            style: T.small.copyWith(letterSpacing: 1.2, color: C.greenBright, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            heading,
                            key: const Key('checkpoint-heading'),
                            style: T.title.copyWith(fontWeight: FontWeight.w600, color: C.text),
                          ),
                          if (subhead.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              subhead,
                              key: const Key('checkpoint-subhead'),
                              style: T.body2.copyWith(fontWeight: FontWeight.w400, color: C.text2),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                          if (status.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(status, key: const Key('checkpoint-status'), style: T.statusMono),
                          ],
                          // BI26101521: when the task it names last changed, if the payload says.
                          // BI26122353: from the phone's own copy of the day once the server's words are for a past block.
                          if (cp.fromPhone)
                            Align(
                              alignment: Alignment.centerRight,
                              child: Text('from today\'s plan on this phone', key: const Key('checkpoint-from-phone'), style: T.tiny.copyWith(color: C.text3)),
                            )
                          else
                            AsOfLine(
                              snapshot: snap,
                              snapshotKey: 'checkpoint',
                              sourceDate: parseSourceDate(v['updated'] ?? v['taskUpdated']),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

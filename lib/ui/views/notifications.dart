import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../services/notify_prefs.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../widgets/common.dart';
import '../widgets/parity3b_widgets.dart';
import '../brand.dart';
import '../widgets/space_header.dart' show SpaceHeaderButtons, SpaceSearchButton, SpaceSquircle, SpaceViewLabel;
import 'notification_settings.dart';

/// BI26112929: the Alerts space, rebuilt. A header says how much needs you and by how much (high, medium, low),
/// with the switches one tap away (the gear). Notices group by day, filter by source, open to their full text on a
/// tap, and swipe (or the check) to mark seen. Server RANK order is kept inside each day.
class NotificationsView extends StatefulWidget {
  const NotificationsView({super.key});

  @override
  State<NotificationsView> createState() => _NotificationsViewState();
}

/// When a notice was raised: an ISO time, or epoch seconds or milliseconds.
DateTime? noticeTime(Object? ts) {
  if (ts is num) return DateTime.fromMillisecondsSinceEpoch(ts > 1e12 ? ts.toInt() : ts.toInt() * 1000);
  final s = '${ts ?? ''}'.trim();
  if (s.isEmpty) return null;
  final n = num.tryParse(s);
  if (n != null) return noticeTime(n);
  return DateTime.tryParse(s)?.toLocal();
}

/// The day heading a notice sits under.
String noticeDayGroup(DateTime? t, DateTime now) {
  if (t == null) return 'Earlier';
  final today = DateTime(now.year, now.month, now.day);
  final d = DateTime(t.year, t.month, t.day);
  final ago = today.difference(d).inDays;
  if (ago <= 0) return 'Today';
  if (ago == 1) return 'Yesterday';
  if (ago < 7) return 'This week';
  return 'Earlier';
}

/// Groups in display order, keeping the incoming (ranked) order inside each.
List<(String, List<Map<String, dynamic>>)> groupNotices(List<Map<String, dynamic>> items, DateTime now) {
  const order = ['Today', 'Yesterday', 'This week', 'Earlier'];
  final by = <String, List<Map<String, dynamic>>>{};
  for (final n in items) {
    by.putIfAbsent(noticeDayGroup(noticeTime(n['TS']), now), () => []).add(n);
  }
  return [for (final g in order) if (by[g] != null) (g, by[g]!)];
}

class _NotificationsViewState extends State<NotificationsView> {
  bool _newOnly = true;
  String? _source;
  final Set<String> _open = {};

  /// BI26121603: the search squircle in the label row opens a filter line over the titles and bodies.
  bool _searching = false;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    return SnapshotView(
      snapshot: services.store.notifications,
      builder: (context, data) {
        final map = fmt.m(data);
        final all = fmt.lm(map['notifications']);
        bool isNew(Map<String, dynamic> n) => fmt.s(n['STATUS']).toLowerCase() == 'new';
        final fresh = all.where(isNew).toList();
        final sources = {for (final n in all) fmt.s(n['SOURCE'])}..remove('');
        final items = all
            .where((n) => !_newOnly || isNew(n))
            .where((n) => _source == null || fmt.s(n['SOURCE']) == _source)
            .where((n) => _query.isEmpty || '${fmt.s(n['TITLE'])} ${fmt.s(n['BODY'])} ${fmt.s(n['SOURCE'])}'.toLowerCase().contains(_query.toLowerCase()))
            .toList();
        final groups = groupNotices(items, DateTime.now());

        Future<void> markSeen(List<String> ids) async {
          final res = await services.mutations.markSeen(ids: ids);
          if (!context.mounted) return;
          if (!res.ok) toast(context, res.error!, error: true);
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // BI26121603 (Sconl, 16 Dec 2026): the label with its actions beside it, on one row. BI26122543 (25 Dec 2026):
            // three at most, so sweep, settings and search; Mark all seen, a fourth whenever something was new, sits
            // with the New and All filters below.
            SpaceViewLabel(
              space: 'Hub',
              destination: 'Alertx',
              // 27 Dec 2026: two buttons, one toggle (new or all) and the search.
              search: SpaceHeaderButtons(brand: Brand.app, actions: [
                SpaceSquircle(
                  key: const Key('notices-toggle'),
                  icon: _newOnly ? Icons.mark_email_unread_rounded : Icons.all_inbox_rounded,
                  tip: _newOnly ? 'New only. Tap for all' : 'All. Tap for new only',
                  onTap: () => setState(() => _newOnly = !_newOnly),
                ),
              ], search: SpaceSearchButton(hint: 'Search alerts', onTap: () => setState(() {
                  _searching = !_searching;
                  if (!_searching) _query = '';
                }))),
            ),
            if (_searching)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextField(
                  key: const Key('notices-search'),
                  autofocus: true,
                  onChanged: (v) => setState(() => _query = v.trim()),
                  decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search_rounded, size: 18), hintText: 'Search alerts'),
                ),
              ),
            _Header(fresh: fresh),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                Pill('New${fresh.isEmpty ? '' : ' ${fresh.length}'}', selected: _newOnly, onTap: () => setState(() => _newOnly = true)),
                const SizedBox(width: 6),
                Pill('All', selected: !_newOnly, onTap: () => setState(() => _newOnly = false)),
                if (fresh.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  TextButton.icon(
                    key: const ValueKey('notices-mark-all'),
                    icon: const Icon(Icons.done_all_rounded, size: 16),
                    label: const Text('Mark all seen'),
                    onPressed: () async {
                      final res = await services.mutations.markSeen(all: true);
                      if (!context.mounted) return;
                      if (!res.ok) toast(context, res.error!, error: true);
                    },
                  ),
                ],
                if (sources.length > 1) ...[
                  Container(width: 1, height: 18, margin: const EdgeInsets.symmetric(horizontal: 8), color: C.border),
                  for (final s in sources.toList()..sort()) ...[
                    Pill(s, selected: _source == s, onTap: () => setState(() => _source = _source == s ? null : s)),
                    const SizedBox(width: 6),
                  ],
                ],
                const SizedBox(width: 8),
                SweepButton(squircle: true, onDone: () async => services.store.notifications.refresh()),
                const SizedBox(width: 6),
                SpaceSquircle(
                  key: const ValueKey('notices-settings'),
                  icon: Icons.tune_rounded,
                  tip: 'Notification settings',
                  onTap: () => openNotificationSettings(context),
                ),
              ]),
            ),
            const SizedBox(height: 8),
            if (items.isEmpty)
              EmptyState(
                _newOnly ? 'Nothing needs you' : 'No notices',
                _newOnly
                    ? 'The agent raises alerts here when something needs attention: overdue work, late income, '
                        'sync failures. Your time blocks and the weather arrive as phone notifications; the gear sets which.'
                    : 'Notices will accumulate as the agent watches your world.',
                icon: Icons.notifications_none_rounded,
              )
            else
              for (final (label, list) in groups) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 10, 2, 6),
                  child: Row(children: [
                    Text(label.toUpperCase(), style: T.monoSmall.copyWith(fontSize: 10, color: C.text3, letterSpacing: 0.8)),
                    const SizedBox(width: 8),
                    Text('${list.length}', style: T.monoSmall.copyWith(fontSize: 10, color: C.text3)),
                    const SizedBox(width: 8),
                    const Expanded(child: Divider(height: 1, color: C.border)),
                  ]),
                ),
                for (final n in list)
                  _NoticeTile(
                    key: ValueKey('notice-${fmt.s(n['ID'])}'),
                    notice: n,
                    open: _open.contains(fmt.s(n['ID'])),
                    onToggle: () => setState(() {
                      final id = fmt.s(n['ID']);
                      _open.contains(id) ? _open.remove(id) : _open.add(id);
                    }),
                    onSeen: isNew(n) ? () => markSeen([fmt.s(n['ID'])]) : null,
                  ),
              ],
          ],
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.fresh});
  final List<Map<String, dynamic>> fresh;

  @override
  Widget build(BuildContext context) {
    int count(String sev) => fresh.where((n) {
          final s = fmt.s(n['SEVERITY']).toLowerCase();
          return switch (sev) {
            'high' => s == 'high' || s == 'critical',
            'medium' => s == 'medium' || s == 'warn',
            _ => !(s == 'high' || s == 'critical' || s == 'medium' || s == 'warn'),
          };
        }).length;
    final high = count('high'), medium = count('medium'), low = count('low');
    final tone = high > 0 ? C.red : (medium > 0 ? C.amber : C.greenBright);
    return Panel(
      child: Row(children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: tone.withValues(alpha: 0.14), shape: BoxShape.circle),
          child: Icon(fresh.isEmpty ? Icons.notifications_none_rounded : Icons.notifications_active_rounded, color: tone),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(fresh.isEmpty ? 'All clear' : '${fresh.length} need${fresh.length == 1 ? 's' : ''} you',
                style: T.title.copyWith(color: fresh.isEmpty ? C.text : tone)),
            const SizedBox(height: 4),
            ListenableBuilder(
              listenable: NotifyPrefs.instance,
              builder: (context, _) => Wrap(spacing: 10, runSpacing: 4, children: [
                if (high > 0) _dot(C.red, '$high high'),
                if (medium > 0) _dot(C.amber, '$medium medium'),
                if (low > 0) _dot(C.cyan, '$low low'),
                Text('${NotifyPrefs.instance.onCount} of ${NotifyKind.values.length} notifications on',
                    style: T.tiny.copyWith(color: C.text3)),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _dot(Color c, String text) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 7, height: 7, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(text, style: T.tiny.copyWith(color: C.text2)),
      ]);
}

IconData _iconFor(Map<String, dynamic> n) {
  final k = '${fmt.s(n['KIND'])} ${fmt.s(n['SOURCE'])}'.toLowerCase();
  if (k.contains('grant')) return Icons.key_rounded;
  if (k.contains('sync') || k.contains('outbox')) return Icons.sync_problem_rounded;
  if (k.contains('income') || k.contains('ledger') || k.contains('pay') || k.contains('mpesa')) return Icons.payments_rounded;
  if (k.contains('overdue') || k.contains('task') || k.contains('slate')) return Icons.task_alt_rounded;
  if (k.contains('weather')) return Icons.cloud_rounded;
  if (k.contains('ops') || k.contains('engine') || k.contains('deploy')) return Icons.dns_rounded;
  if (k.contains('learn') || k.contains('course')) return Icons.school_rounded;
  return Icons.notifications_rounded;
}

class _NoticeTile extends StatelessWidget {
  const _NoticeTile({super.key, required this.notice, required this.open, required this.onToggle, required this.onSeen});
  final Map<String, dynamic> notice;
  final bool open;
  final VoidCallback onToggle;
  final Future<void> Function()? onSeen;

  @override
  Widget build(BuildContext context) {
    final severity = fmt.s(notice['SEVERITY']);
    final isNew = onSeen != null;
    final color = C.forSeverity(severity);
    final body = fmt.s(notice['BODY']);
    final tile = Padding(
      padding: const EdgeInsets.only(bottom: Sz.cardGap),
      child: Panel(
        padding: EdgeInsets.zero,
        onTap: onToggle,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 3, color: isNew ? color : C.border),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(_iconFor(notice), size: 18, color: isNew ? color : C.text3),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(fmt.s(notice['TITLE']).isEmpty ? 'Notice' : fmt.s(notice['TITLE']),
                            style: isNew ? T.w600(T.body2) : T.body2.copyWith(color: C.text2)),
                        if (body.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          AnimatedSize(
                            duration: const Duration(milliseconds: 160),
                            alignment: Alignment.topLeft,
                            child: Text(body,
                                style: T.small.copyWith(color: C.text3),
                                maxLines: open ? null : 2,
                                overflow: open ? TextOverflow.visible : TextOverflow.ellipsis),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                          if (fmt.s(notice['SOURCE']).isNotEmpty)
                            Badge2(fmt.s(notice['SOURCE']), color: C.surface, textColor: C.text3),
                          if (fmt.s(notice['KIND']).isNotEmpty)
                            Badge2(fmt.s(notice['KIND']),
                                color: severity == 'high' ? C.redBg : C.surface,
                                textColor: severity == 'high' ? C.red : C.text3),
                          Text(fmt.ago(notice['TS']), style: T.monoSmall),
                        ]),
                      ]),
                    ),
                    if (isNew)
                      IconButton(
                        tooltip: 'Mark seen',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.check_rounded, size: 18, color: C.text3),
                        onPressed: onSeen,
                      ),
                  ]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!isNew) return tile;
    return Dismissible(
      key: ValueKey('swipe-${fmt.s(notice['ID'])}'),
      direction: DismissDirection.startToEnd,
      background: Container(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 18),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(color: C.greenBg, borderRadius: BorderRadius.circular(10)),
        child: const Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.check_rounded, color: C.greenBright, size: 18),
          SizedBox(width: 6),
          Text('Seen', style: TextStyle(color: C.greenBright, fontWeight: FontWeight.w600)),
        ]),
      ),
      // The optimistic update moves it out of New on its own; the tile itself is never removed by the swipe.
      confirmDismiss: (_) async {
        await onSeen!();
        return false;
      },
      child: tile,
    );
  }
}

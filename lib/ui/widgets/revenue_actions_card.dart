import 'package:flutter/material.dart';
import 'package:slate_ui/slate_ui.dart';

import '../../app_scope.dart';
import '../../data/accounts_data.dart';
import '../../services/circle_depth.dart';
import '../../services/home_focus.dart';
import '../../services/revenue_actions.dart';
import '../../services/slate_hub_client.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../shell.dart' show SecondaryScreen, openNavRoute;
import '../views/accounts_space.dart';
import '../views/engagement_analytics.dart';
import '../views/tide/tide_home.dart' show openTidePerson;
import 'as_of_line.dart';
import 'common.dart';
import 'home_sources.dart';

/// BI26102202: the top of the home. Only the open growth and practice rows, and the days since the last client
/// conversation, so the first shilling stays in view every morning. No new store: slate holds the rows, circle the people.
/// BI26122353 (Sconl, 23 Dec 2026: "I want today's revenue actions updated, and always kept adaptive even offline"): the
/// three come from everything that brings money closer (who tide says is waiting, income that is late, then the open
/// rows), from copies kept on the phone and read against the present day, so the list is right with no connection and
/// says how old it is.
class RevenueActionsCard extends StatefulWidget {
  const RevenueActionsCard({super.key, this.rows, this.clock, this.onOpen, this.spend, this.onOpenAccounts});

  /// Tests supply the rows; the app reads them through hub's slate view.
  final Future<List<RowSummary>> Function()? rows;
  final DateTime Function()? clock;
  final void Function(BuildContext, RowSummary)? onOpen;

  /// BI26102403: money out beside money in. Tests supply it; the app reads it from hub. A failed read hides the line.
  final Future<SpendSummary> Function()? spend;
  final void Function(BuildContext)? onOpenAccounts;

  @override
  State<RevenueActionsCard> createState() => _RevenueActionsCardState();
}

class _RevenueActionsCardState extends State<RevenueActionsCard> with ClockwiseCard<RevenueActionsCard> {
  List<RowSummary>? _given;
  bool _asked = false;
  Future<SpendSummary?>? _spend;

  @override
  void onClock() {
    if (widget.rows == null) RevenueSources.of(AppScope.of(context).store).ensureFresh();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_asked) {
      _asked = true;
      final given = widget.rows;
      if (given != null) {
        given().then((r) {
          if (mounted) setState(() => _given = r);
        });
      } else {
        final sources = RevenueSources.of(AppScope.of(context).store);
        sources.hydrate().then((_) => sources.ensureFresh());
      }
    }
    _spend ??= (widget.spend ?? () => HttpAccountsApi(AppScope.of(context).api).spend())().then<SpendSummary?>((s) => s).catchError((_) => null);
  }

  void _openAccounts(BuildContext context) {
    if (widget.onOpenAccounts != null) return widget.onOpenAccounts!(context);
    Navigator.push(context, MaterialPageRoute(builder: (_) => const SecondaryScreen(title: 'Accounts', child: AccountsSpace(initialTab: 1))));
  }

  DateTime _now() => (widget.clock ?? DateTime.now)();

  void _open(BuildContext context, RowSummary r) {
    if (widget.onOpen != null) return widget.onOpen!(context, r);
    final app = AppScope.of(context);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RowDetailScreen(
          client: HubSlateClient(app.api),
          stepUp: passkeyWriteStepUp(app.api, app.session.passkeys),
          id: r.id,
          project: r.project,
        ),
      ),
    );
  }

  void _act(BuildContext context, RevenueAction a) {
    switch (a.kind) {
      case RevenueKind.row:
        _open(context, a.row!);
      case RevenueKind.person when a.personId.isNotEmpty:
        openTidePerson(context, a.personId);
      case RevenueKind.income:
        openNavRoute(context, 'finance');
      case RevenueKind.person || RevenueKind.followups:
        openNavRoute(context, 'tide');
    }
  }

  static IconData _icon(RevenueKind k) => switch (k) {
        RevenueKind.person => Icons.chat_bubble_outline_rounded,
        RevenueKind.followups => Icons.reply_all_rounded,
        RevenueKind.income => Icons.payments_outlined,
        RevenueKind.row => Icons.view_kanban_outlined,
      };

  Widget _actions(BuildContext context, RevenueSources sources) {
    final own = widget.rows != null;
    if (own && _given == null) return const SizedBox(height: 20);
    final now = _now();
    final list = own ? revenueActions(rows: _given!, now: now) : sources.actions(now);
    if (list.isEmpty) {
      // Never "nothing to do" when the phone simply has not been told yet.
      final known = own || sources.known;
      final loading = !known && sources.all.any((s) => s.loading);
      return Text(
        known ? 'No revenue actions open' : loading ? 'Reading tide and slate' : 'Not on this phone yet. They stay here once it has synced.',
        key: Key(known ? 'revenue-empty' : 'revenue-unsynced'),
        style: T.body2.copyWith(color: C.text3),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (i, a) in list.indexed)
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
          child: Material(
            color: C.surface,
            shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: a.late ? C.amber.withValues(alpha: 0.45) : C.border)),
            child: InkWell(
              key: Key('revenue-row-${a.key}'),
              customBorder: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(12)),
              onTap: () => _act(context, a),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(color: C.green, shape: BoxShape.circle),
                    child: Text('${i + 1}', style: T.tiny.copyWith(color: Colors.black, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(a.title,
                          maxLines: 2, overflow: TextOverflow.ellipsis, style: T.body2.copyWith(color: C.text, fontWeight: FontWeight.w600, height: 1.3)),
                      if (a.line.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(a.line, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: a.late ? C.amber : C.text3)),
                      ],
                    ]),
                  ),
                  const SizedBox(width: 6),
                  Icon(_icon(a.kind), size: 16, color: C.text3),
                ]),
              ),
            ),
          ),
        ),
      if (!own) AsOfText(snapshotKey: 'revenue', fetchedAt: sources.asOf, onTap: sources.refresh, now: widget.clock),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final sources = RevenueSources.of(services.store);
    return ListenableBuilder(
      listenable: Listenable.merge([services.store.circle, ...sources.all]),
      builder: (context, _) {
        final people = fmt.lm(fmt.m(services.store.circle.value)['people']);
        final days = daysSinceClientConversation(people, _now());
        final gap = clientGap(days);
        final color = switch (gap) { ClientGap.red => C.red, ClientGap.amber => C.amber, _ => C.text2 };
        return Panel(
          key: const Key('revenue-actions'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // BI26121213: a calmer, readable card: a heading with the count open, then at most three numbered actions,
              // each its title in full weight with the project under it.
              Row(children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: ShapeDecoration(
                    color: C.green.withValues(alpha: 0.14),
                    shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(9)),
                  ),
                  child: const Icon(Icons.trending_up_rounded, size: 16, color: C.green),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text("Today's revenue actions", style: T.title)),
              ]),
              const SizedBox(height: 10),
              _actions(context, sources),
              FutureBuilder<SpendSummary?>(
                future: _spend,
                builder: (ctx, snap) {
                  final s = snap.data;
                  if (s == null) return const SizedBox.shrink();
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const SizedBox(height: 6),
                    InkWell(
                      key: const Key('spend-line'),
                      onTap: () => _openAccounts(ctx),
                      child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(s.line, style: T.body2.copyWith(color: s.empty ? C.text3 : C.text))),
                    ),
                    if (s.renewals.isNotEmpty)
                      Wrap(spacing: 8, runSpacing: 4, children: [
                        for (final r in s.renewals)
                          ActionChip(
                            key: Key('spend-chip-${r.id}'),
                            label: Text(r.label, style: T.small.copyWith(color: r.soon(_now()) ? C.amber : C.text2)),
                            onPressed: () => _openAccounts(ctx),
                          ),
                      ]),
                  ]);
                },
              ),
              const SizedBox(height: 6),
              Text(gapLine(days), key: const Key('revenue-gap'), style: T.small.copyWith(color: color, fontWeight: gap == ClientGap.red || gap == ClientGap.amber ? FontWeight.w700 : FontWeight.w400)),
              Wrap(spacing: 4, children: [
                TextButton(key: const Key('revenue-log'), onPressed: () => _logDialog(context, people), child: const Text('Log a conversation')),
                // BI26121226: the current engagement's outreach numbers.
                TextButton.icon(
                  key: const Key('revenue-outreach'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const SecondaryScreen(title: 'Wabba outreach', child: EngagementAnalyticsView())),
                  ),
                  icon: const Icon(Icons.insights_rounded, size: 18),
                  label: const Text('Wabba outreach'),
                ),
              ]),
            ],
          ),
        );
      },
    );
  }

  /// One note: who, when, one line. Saved to circle as a touch and the person is tagged client. No phone or email is shown.
  Future<void> _logDialog(BuildContext context, List<Map<String, dynamic>> people) async {
    final names = [for (final p in people) if (fmt.s(p['NAME']).isNotEmpty) p];
    if (names.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Add the person to your circle first.')));
      return;
    }
    Map<String, dynamic> who = names.first;
    DateTime when = _now();
    final line = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Log a conversation'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButton<Map<String, dynamic>>(
                key: const Key('revenue-person'),
                isExpanded: true,
                value: who,
                items: [for (final p in names) DropdownMenuItem(value: p, child: Text(fmt.s(p['NAME']), overflow: TextOverflow.ellipsis))],
                onChanged: (v) => set(() => who = v ?? who),
              ),
              TextButton(
                onPressed: () async {
                  final d = await showDatePicker(context: ctx, initialDate: when, firstDate: DateTime(2020), lastDate: _now());
                  if (d != null) set(() => when = d);
                },
                child: Text('Date: ${when.toIso8601String().substring(0, 10)}'),
              ),
              TextField(key: const Key('revenue-line'), controller: line, maxLength: 140, decoration: const InputDecoration(labelText: 'One line')),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(key: const Key('revenue-save'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    final app = AppScope.of(context);
    final api = HubCircleDepthApi(app.api);
    final id = fmt.s(who['ID']);
    try {
      await api.logSent(id, channel: 'conversation', summary: '${when.toIso8601String().substring(0, 10)} ${line.text.trim()}');
      if (!isClientPerson(who)) await api.addTag(id, 'client');
      await app.store.circle.refresh();
    } catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save: $e')));
    }
  }
}

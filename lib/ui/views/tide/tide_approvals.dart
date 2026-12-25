part of 'tide_home.dart';

// BI26122416 (Sconl, 24 Dec 2026: "as you make the update in the app, have tide's view also updated in the run"): what
// tide gained from 0.1.46 to 0.1.55. Approvals is every waiting draft in one place; the yes itself is given on tide's own
// Approvals page, where he is signed in as a person, because no key the app or an assistant holds may approve a message.

/// Drafts still waiting, then the ones ready to send. Replies lead: somebody is waiting for those.
({List<Map<String, dynamic>> waiting, List<Map<String, dynamic>> ready}) sortDrafts(List<Map<String, dynamic>> drafts) {
  int rank(Map<String, dynamic> d) => switch (fmt.s(d['purpose']).toLowerCase()) {
        final p when p.contains('reply') => 0,
        final p when p.contains('follow') => 1,
        _ => 2,
      };
  final waiting = [for (final d in drafts) if (fmt.s(d['status']) != 'approved') d]
    ..sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      return r != 0 ? r : fmt.s(a['created']).compareTo(fmt.s(b['created']));
    });
  return (waiting: waiting, ready: [for (final d in drafts) if (fmt.s(d['status']) == 'approved') d]);
}

Snapshot _draftsSnap(BuildContext context) => AppScope.of(context).store.of('tideDrafts', '/api/tide/t/list_drafts?status=open');

void openTideApprovals(BuildContext context) => _push(context, 'Approvals', const TideApprovals());

/// Open tide's Approvals page, or say why not when there is no connection.
void _approveOnTide(BuildContext context) {
  final sync = AppScope.of(context).sync;
  if (!sync.online || sync.serverUnreachable) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Approving needs a connection. You can still read the drafts here.')));
    return;
  }
  _openWeb('/approvals');
}

class TideApprovals extends StatefulWidget {
  const TideApprovals({super.key});
  @override
  State<TideApprovals> createState() => _TideApprovalsState();
}

class _TideApprovalsState extends State<TideApprovals> with WidgetsBindingObserver {
  final _open = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from tide's page: the list here follows at once.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) _draftsSnap(context).refresh();
  }

  @override
  Widget build(BuildContext context) {
    final snap = _draftsSnap(context);
    return _SnapBody(
      snap: snap,
      builder: (d) {
        final (:waiting, :ready) = sortDrafts(fmt.lm(d['drafts']));
        final sync = AppScope.of(context).sync;
        final offline = !sync.online || sync.serverUnreachable;
        return ListView(
          key: const Key('tide-approvals'),
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 40),
          children: [
            if (waiting.isNotEmpty)
              FilledButton.icon(
                key: const Key('tide-approve'),
                style: FilledButton.styleFrom(backgroundColor: TideC.accent, foregroundColor: TideC.on),
                onPressed: () => _approveOnTide(context),
                icon: const Icon(Icons.done_all_rounded, size: 18),
                label: const Text('Approve in tide'),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: Text(
                offline
                    ? 'Offline: the list as it was ${snap.fetchedAt == null ? 'last' : fmt.ago(snap.fetchedAt!.toIso8601String())}. Approving needs a connection.'
                    : waiting.isEmpty
                        ? 'Nothing is waiting for your yes.'
                        : 'Tap a message to read it in full. Approve, edit, drop and undo are on tide\'s own page, signed in as you.',
                style: T.small.copyWith(color: offline ? C.amber : C.text3),
              ),
            ),
            if (waiting.isNotEmpty) DashSection('Waiting for you · ${waiting.length}'),
            for (final x in waiting) _card(x),
            if (ready.isNotEmpty) DashSection('Approved, ready to send · ${ready.length}'),
            for (final x in ready) _card(x),
          ],
        );
      },
    );
  }

  Widget _card(Map<String, dynamic> x) {
    final id = fmt.s(x['id']), open = _open.contains(id), ok = fmt.s(x['status']) == 'approved';
    final about = [fmt.s(x['purpose']), fmt.s(x['channel'])].where((s) => s.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Panel(
        key: Key('tide-approval-$id'),
        onTap: () => setState(() => open ? _open.remove(id) : _open.add(id)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            _Avatar(_name(x)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_name(x), maxLines: 1, overflow: TextOverflow.ellipsis, style: T.w600(T.body2)),
                Text(about, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: ok ? TideC.accent2 : C.amber)),
              ]),
            ),
            _CampaignPills([fmt.s(x['campaign'])]),
          ]),
          const SizedBox(height: 8),
          Text(fmt.s(x['text']), maxLines: open ? null : 3, overflow: open ? null : TextOverflow.ellipsis, style: T.small.copyWith(color: C.text)),
          if (open) ...[
            if (fmt.s(x['send_note']).isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 8), child: Text(fmt.s(x['send_note']), style: T.tiny.copyWith(color: C.text3))),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: () => openTideConversation(context, fmt.s(x['contact'])), child: const Text('Open the conversation')),
            ),
          ],
        ]),
      ),
    );
  }
}

/// The two-word campaign label on a person, conversation or draft. Draws nothing for a tag that is no campaign.
class _CampaignPills extends StatelessWidget {
  const _CampaignPills(this.tags);
  final Iterable<String> tags;
  @override
  Widget build(BuildContext context) {
    if (tags.every((t) => t.isEmpty)) return const SizedBox.shrink();
    final snap = AppScope.of(context).store.of('tideCampaigns', '/api/tide/t/campaigns');
    snap.ensureFresh(maxAge: const Duration(hours: 1));
    return ListenableBuilder(
      listenable: snap,
      builder: (context, _) {
        final labels = campaignLabels(fmt.lm(fmt.m(snap.value)['campaigns']), tags);
        if (labels.isEmpty) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsets.only(left: 6),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: TideC.tint(), borderRadius: BorderRadius.circular(99)),
          child: Text(labels.length == 1 ? labels.first : '${labels.first} +${labels.length - 1}',
              style: T.tiny.copyWith(color: TideC.accent, fontWeight: FontWeight.w600)),
        );
      },
    );
  }
}

/// tide's short labels for the campaigns among [tags], in the order given.
List<String> campaignLabels(List<Map<String, dynamic>> campaigns, Iterable<String> tags) {
  final by = {for (final c in campaigns) fmt.s(c['tag']): fmt.s(c['label']).isEmpty ? fmt.s(c['name']) : fmt.s(c['label'])};
  return [for (final t in tags) if (t.isNotEmpty && (by[t] ?? '').isNotEmpty) by[t]!];
}

/// The way in from Overview: how many drafts wait, one tap to read them.
class _ApprovalsCard extends StatelessWidget {
  const _ApprovalsCard();
  @override
  Widget build(BuildContext context) {
    final snap = _draftsSnap(context);
    snap.ensureFresh(maxAge: const Duration(minutes: 5), retryAfter: const Duration(seconds: 30));
    return ListenableBuilder(
      listenable: snap,
      builder: (context, _) {
        if (snap.value == null) return const SizedBox.shrink();
        final (:waiting, :ready) = sortDrafts(fmt.lm(fmt.m(snap.value)['drafts']));
        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Panel(
            key: const Key('tide-approvals-card'),
            onTap: () => openTideApprovals(context),
            child: Row(children: [
              Icon(waiting.isEmpty ? Icons.task_alt_rounded : Icons.rate_review_outlined, color: waiting.isEmpty ? TideC.accent2 : C.amber),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(waiting.isEmpty ? 'Nothing to approve' : '${waiting.length} ${waiting.length == 1 ? 'message' : 'messages'} to approve', style: T.w600(T.body2)),
                  Text('${ready.length} approved and ready to send', style: T.tiny.copyWith(color: C.text3)),
                ]),
              ),
              const Icon(Icons.chevron_right_rounded, color: C.text3),
            ]),
          ),
        );
      },
    );
  }
}

/// Who won the week, by tide's own rule, with the running count beside it.
class _WeeklyWinner extends StatelessWidget {
  const _WeeklyWinner();
  @override
  Widget build(BuildContext context) {
    final snap = AppScope.of(context).store.of('tideWinner', '/api/tide/t/weekly_winner?weeks=4');
    snap.ensureFresh(maxAge: const Duration(minutes: 15), retryAfter: const Duration(seconds: 30));
    return ListenableBuilder(
      listenable: snap,
      builder: (context, _) {
        final d = fmt.m(snap.value);
        final weeks = fmt.lm(d['weeks']);
        if (weeks.isEmpty) return Text('No week has been counted yet.', style: T.small.copyWith(color: C.text3));
        return Column(key: const Key('tide-winner'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, w) in weeks.take(4).indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 74, child: Text(i == 0 ? 'This week' : fmt.shortDate(w['week']), style: T.tiny.copyWith(color: C.text3))),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(fmt.s(w['winner']).isEmpty ? 'No winner yet' : fmt.s(w['winner']),
                        style: T.w600(T.small).copyWith(color: fmt.s(w['winner']).isEmpty ? C.text3 : TideC.accent)),
                    for (final p in fmt.lm(w['people']))
                      Text('${fmt.s(p['who'])}: ${fmt.i(p['joined'])} joined, ${fmt.i(p['interviews'])} interviews, ${fmt.i(p['positive'])} positive',
                          style: T.tiny.copyWith(color: C.text3)),
                  ]),
                ),
              ]),
            ),
          if (fmt.s(d['rule']).isNotEmpty) Text(fmt.s(d['rule']), style: T.tiny.copyWith(color: C.text3)),
        ]);
      },
    );
  }
}

/// One event: hold it firm once they said yes, move it to an open time, or cancel it.
void openTideEvent(BuildContext context, Map<String, dynamic> e, {required VoidCallback onChanged}) {
  final id = fmt.s(e['id']);
  Future<void> send(BuildContext ctx, Map<String, dynamic> change) async {
    if (await _post(context, 'update_event', {'id': id, ...change})) onChanged();
    if (ctx.mounted) Navigator.of(ctx).pop();
  }

  showCenteredCard<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: C.bgRaised,
    builder: (ctx) => _sheet(ctx, fmt.s(e['title']), [
      Text(
        '${_when(fmt.s(e['at']))}${fmt.s(e['status']) == 'tentative' ? '. Held until they say yes.' : ''}',
        style: T.small.copyWith(color: C.text2),
      ),
      if (fmt.s(e['notes']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(fmt.s(e['notes']), style: T.small.copyWith(color: C.text3))),
      const SizedBox(height: 14),
      if (fmt.s(e['status']) == 'tentative')
        FilledButton.icon(
          key: const Key('tide-event-firm'),
          style: FilledButton.styleFrom(backgroundColor: TideC.accent, foregroundColor: TideC.on),
          onPressed: () => send(ctx, {'status': 'firm'}),
          icon: const Icon(Icons.check_rounded, size: 18),
          label: const Text('They said yes'),
        ),
      const SizedBox(height: 10),
      Text('Move it to an open time (Nairobi)', style: T.tiny.copyWith(color: C.text3)),
      const SizedBox(height: 6),
      _FreeTimes(onPick: (at) => send(ctx, {'at': at})),
      const SizedBox(height: 10),
      TextButton.icon(
        key: const Key('tide-event-cancel'),
        onPressed: () => send(ctx, {'status': 'cancelled'}),
        icon: const Icon(Icons.event_busy_rounded, size: 18, color: C.red),
        label: Text('Cancel this event', style: T.small.copyWith(color: C.red)),
      ),
    ]),
  );
}

String _when(String at) => at.length >= 16 ? '${fmt.shortDate(at)}, ${at.substring(11, 16)}' : fmt.shortDate(at);

class _FreeTimes extends StatelessWidget {
  const _FreeTimes({required this.onPick});
  final void Function(String at) onPick;
  @override
  Widget build(BuildContext context) {
    final snap = AppScope.of(context).store.of('tideFree', '/api/tide/t/free_times');
    snap.ensureFresh(maxAge: const Duration(minutes: 2), retryAfter: const Duration(seconds: 20));
    return ListenableBuilder(
      listenable: snap,
      builder: (context, _) {
        final free = [for (final t in fmt.l(fmt.m(snap.value)['free'])) '$t'];
        if (free.isEmpty) {
          return Text(snap.loading ? 'Looking for open times…' : 'No open times to show right now.', style: T.small.copyWith(color: C.text3));
        }
        return Wrap(key: const Key('tide-free-times'), spacing: 6, runSpacing: 6, children: [
          for (final t in free.take(10))
            ActionChip(
              label: Text(_when(t), style: T.tiny.copyWith(color: TideC.accent)),
              side: BorderSide(color: TideC.tint(0.4)),
              backgroundColor: C.panel,
              onPressed: () => onPick(t),
            ),
        ]);
      },
    );
  }
}

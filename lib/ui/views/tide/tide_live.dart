part of 'tide_home.dart';

// BI26122186 step 6 (Sconl, 23 Dec 2026: "ensure that we have tide's ui updated even with the latest improvements we made
// to tide itself"): what tide's web gained up to 0.1.48, on the phone: Needs you, warmth, the funnel, conversations
// with whose move it is, the chat thread with its drafts, activity day by day, campaigns and the calendar. Each reads
// tide's own tool; approving and sending a draft stay on the web, where tide asks a person.

/// tide's warmth levels and colours (tide.css, dark).
(String, Color) warmth(int score) => switch (score) {
      >= 70 => ('warmest', const Color(0xFF22B07D)),
      >= 45 => ('warm', const Color(0xFF8FBF3A)),
      >= 25 => ('cooling', const Color(0xFFD9A521)),
      _ => ('cold', const Color(0xFF7C8AA5)),
    };

class _WarmRing extends StatelessWidget {
  const _WarmRing(this.score);
  final int score;
  @override
  Widget build(BuildContext context) {
    final (level, color) = warmth(score);
    return Semantics(
      label: 'Warmth $score of 100, $level',
      excludeSemantics: true,
      child: SizedBox(
        width: 34,
        height: 34,
        child: Stack(alignment: Alignment.center, children: [
          SizedBox.expand(child: CircularProgressIndicator(value: score / 100, strokeWidth: 3, backgroundColor: C.border, valueColor: AlwaysStoppedAnimation(color))),
          Text('$score', style: T.tiny.copyWith(color: color, fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }
}

/// The warmest people, side by side. Draws nothing until tide answers, so it never leaves a hole.
class TideWarmest extends StatelessWidget {
  const TideWarmest({super.key});
  @override
  Widget build(BuildContext context) {
    final snap = AppScope.of(context).store.of('tideWarmest', '/api/tide/t/warmest?limit=8');
    snap.ensureFresh(maxAge: const Duration(minutes: 5), retryAfter: const Duration(seconds: 30));
    return ListenableBuilder(
      listenable: snap,
      builder: (context, _) {
        final people = fmt.lm(fmt.m(snap.value)['people']);
        if (people.isEmpty) return const SizedBox.shrink();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const DashSection('Warmest right now'),
          SizedBox(
            height: 84,
            child: ListView.separated(
              key: const Key('tide-warmest'),
              scrollDirection: Axis.horizontal,
              itemCount: people.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final p = people[i];
                return SizedBox(
                  width: 224,
                  child: Panel(
                    padding: const EdgeInsets.all(12),
                    onTap: () => openTideConversation(context, fmt.s(p['id'])),
                    child: Row(children: [
                      _WarmRing(fmt.i(p['score'])),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(_name(p), maxLines: 1, overflow: TextOverflow.ellipsis, style: T.w600(T.small)),
                          Text(fmt.l(p['why']).take(3).join(', '), maxLines: 2, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text3)),
                        ]),
                      ),
                    ]),
                  ),
                );
              },
            ),
          ),
        ]);
      },
    );
  }
}

IconData _needIcon(String kind) => switch (kind) {
      'reply' => Icons.reply_rounded,
      'send' => Icons.send_rounded,
      'approve' => Icons.rate_review_outlined,
      'late' => Icons.event_busy_rounded,
      'owed' => Icons.assignment_turned_in_outlined,
      'followup' => Icons.replay_rounded,
      _ => Icons.event_rounded,
    };

/// What needs him most, in tide's own order.
class _NeedsYou extends StatelessWidget {
  const _NeedsYou(this.items);
  final List<Map<String, dynamic>> items;

  static Widget _row(BuildContext context, Map<String, dynamic> n) {
    final hot = const ['reply', 'late'].contains(fmt.s(n['kind']));
    return InkWell(
      borderRadius: BorderRadius.circular(Sz.rSm),
      onTap: fmt.s(n['kind']) == 'approve'
          ? () => openTideApprovals(context)
          : fmt.s(n['contact']).isEmpty ? null : () => openTideConversation(context, fmt.s(n['contact'])),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(_needIcon(fmt.s(n['kind'])), size: 18, color: hot ? C.amber : TideC.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_name(n).isEmpty ? fmt.s(n['detail']) : _name(n), maxLines: 1, overflow: TextOverflow.ellipsis, style: T.w600(T.small)),
              Text(fmt.s(n['what']), maxLines: 2, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text3)),
            ]),
          ),
          const SizedBox(width: 8),
          Text(fmt.shortDate(n['date']), style: T.tiny.copyWith(color: hot ? C.amber : C.text3)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(key: const Key('tide-needs-you'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final n in items.take(5)) _row(context, n),
        if (items.length > 5)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => _push(
                context,
                'Needs you',
                Builder(builder: (ctx) => ListView(padding: const EdgeInsets.fromLTRB(14, 6, 14, 40), children: [for (final n in items) _row(ctx, n)])),
              ),
              child: Text('All ${items.length}'),
            ),
          ),
      ]);
}

/// From sourced to joined: each step's people, and how many of the step before got there.
class _Funnel extends StatelessWidget {
  const _Funnel(this.steps, this.total);
  final List<String> steps;
  final Map<String, dynamic> total;
  @override
  Widget build(BuildContext context) {
    final top = steps.isEmpty ? 0 : fmt.i(total[steps.first]);
    return Column(key: const Key('tide-funnel'), children: [
      for (final (i, s) in steps.indexed)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            SizedBox(width: 82, child: Text(_label(s), style: T.tiny.copyWith(color: C.text2))),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: top == 0 ? 0 : (fmt.i(total[s]) / top).clamp(0.0, 1.0),
                  minHeight: 10,
                  backgroundColor: C.border,
                  valueColor: AlwaysStoppedAnimation(Color.lerp(TideC.accent, TideC.accent2, i / math.max(1, steps.length - 1))!),
                ),
              ),
            ),
            SizedBox(width: 48, child: Text(fmt.thousands(fmt.i(total[s])), textAlign: TextAlign.right, style: T.w600(T.small))),
            SizedBox(
              width: 42,
              child: Text(
                i == 0 || fmt.i(total[steps[i - 1]]) == 0 ? '' : '${(fmt.i(total[s]) * 100 / fmt.i(total[steps[i - 1]])).round()}%',
                textAlign: TextAlign.right,
                style: T.tiny.copyWith(color: C.text3),
              ),
            ),
          ]),
        ),
    ]);
  }
}

// ---------------------------------------------------------------- Activity

/// Conversations (whose move it is) or the days (everything done, newest first).
class TideActivity extends StatefulWidget {
  const TideActivity({super.key});
  @override
  State<TideActivity> createState() => _TideActivityState();
}

class _TideActivityState extends State<TideActivity> {
  bool _days = false;
  String _state = 'all';

  Widget _chip(String key, String label, bool on, VoidCallback tap) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: ChoiceChip(
          key: Key('tide-$key'),
          label: Text(label),
          selected: on,
          selectedColor: TideC.tint(0.22),
          labelStyle: T.tiny.copyWith(color: on ? TideC.accent : C.text2),
          side: BorderSide(color: on ? TideC.tint(0.5) : C.border),
          onSelected: (_) => setState(tap),
        ),
      );

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 0),
          child: Row(children: [
            _chip('view-conversations', 'Conversations', !_days, () => _days = false),
            _chip('view-days', 'Day by day', _days, () => _days = true),
          ]),
        ),
        Expanded(child: _days ? _byDay(context) : _inbox(context)),
      ]);

  Widget _inbox(BuildContext context) => _SnapBody(
        key: const ValueKey('conversations'),
        snap: AppScope.of(context).store.of('tideConversations', '/api/tide/t/list_conversations?mine=false'),
        builder: (d) {
          final counts = fmt.m(d['counts']);
          final rows = [for (final r in fmt.lm(d['conversations'])) if (_state == 'all' || fmt.s(r['state']) == _state) r];
          return ListView(
            key: const Key('tide-activity'),
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 96),
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final (k, l) in const [('all', 'All'), ('yours', 'Your move'), ('draft', 'Drafts'), ('waiting', 'Waiting')])
                    _chip('state-$k', '$l ${fmt.i(counts[k])}', _state == k, () => _state = k),
                ]),
              ),
              const SizedBox(height: 6),
              if (rows.isEmpty) Panel(child: Text('Nothing here right now.', style: T.small.copyWith(color: C.text3))),
              for (final r in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Panel(
                    onTap: () => openTideConversation(context, fmt.s(r['id'])),
                    child: Row(children: [
                      _Avatar(_name(r)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Flexible(child: Text(_name(r), maxLines: 1, overflow: TextOverflow.ellipsis, style: T.w600(T.body2))),
                            _CampaignPills(_tags(r)),
                          ]),
                          Text('${fmt.s(r['direction']) == 'out' ? 'You: ' : ''}${fmt.s(r['summary'])}',
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text3)),
                        ]),
                      ),
                      const SizedBox(width: 8),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(fmt.shortDate(r['at']), style: T.tiny.copyWith(color: C.text3)),
                        Text(
                          switch (fmt.s(r['state'])) { 'yours' => 'your move', 'draft' => 'draft', _ => fmt.i(r['days']) > 0 ? '${fmt.i(r['days'])}d waiting' : 'waiting' },
                          style: T.tiny.copyWith(color: fmt.s(r['state']) == 'yours' ? C.amber : TideC.accent, fontWeight: FontWeight.w600),
                        ),
                      ]),
                    ]),
                  ),
                ),
            ],
          );
        },
      );

  static const _said = {
    'out': 'sent', 'in': 'received', 'call': 'calls', 'added': 'added', 'recorded': 'recorded', 'draft': 'drafted', 'approved': 'approved',
    'clicks': 'link clicks', 'moved': 'moved', 'ticked': 'done', 'workspace': 'workspace',
  };

  Widget _byDay(BuildContext context) => _SnapBody(
        key: const ValueKey('days'),
        snap: AppScope.of(context).store.of('tideActivity', '/api/tide/t/activity?days=14'),
        builder: (d) => ListView(
          key: const Key('tide-days'),
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 96),
          children: [
            for (final day in fmt.lm(d['days'])) ...[
              DashSection(fmt.shortDate(day['day'])),
              Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text([for (final e in fmt.m(day['summary']).entries) '${fmt.i(e.value)} ${_said[e.key] ?? e.key}'].join(' · '), style: T.w600(T.small).copyWith(color: TideC.accent)),
                  for (final it in fmt.lm(day['items']).take(12))
                    InkWell(
                      onTap: fmt.s(it['contact']).isEmpty ? null : () => openTideConversation(context, fmt.s(it['contact'])),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          SizedBox(width: 42, child: Text(fmt.s(it['t']), style: T.tiny.copyWith(color: C.text3))),
                          Expanded(
                            child: Text(
                              [fmt.s(it['name']), _said[fmt.s(it['type'])] ?? fmt.s(it['type']), fmt.s(it['text'])].where((x) => x.isNotEmpty).join(' · '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: T.small.copyWith(color: C.text2),
                            ),
                          ),
                        ]),
                      ),
                    ),
                  if (fmt.l(day['items']).length > 12)
                    Padding(padding: const EdgeInsets.only(top: 8), child: Text('and ${fmt.l(day['items']).length - 12} more', style: T.tiny.copyWith(color: C.text3))),
                ]),
              ),
            ],
          ],
        ),
      );
}

// ---------------------------------------------------------------- One conversation

void openTideConversation(BuildContext context, String id) {
  if (id.isEmpty) return;
  _push(context, 'Conversation', TideConversation(id: id));
}

/// The whole thread as a chat: them on the left, us on the right, calls and notes across, open drafts last.
class TideConversation extends StatelessWidget {
  const TideConversation({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    return _SnapBody(
      snap: AppScope.of(context).store.detail('tideconversation', id, '/api/tide/t/get_conversation?person=${Uri.encodeQueryComponent(id)}'),
      builder: (d) {
        final p = fmt.m(d['person']), deal = fmt.m(d['deal']);
        final lines = [...fmt.lm(d['items']), for (final c in fmt.lm(d['calls'])) {...c, 'kind': 'call', 'direction': '', 'summary': [fmt.s(c['title']), fmt.s(c['summary'])].where((x) => x.isNotEmpty).join('\n')}]
          ..sort((a, b) => fmt.s(b['at']).compareTo(fmt.s(a['at'])));
        final drafts = fmt.lm(d['drafts']);
        final camps = [for (final c in fmt.lm(d['campaigns'])) fmt.s(c['label']).isEmpty ? fmt.s(c['name']) : fmt.s(c['label'])];
        // Newest at the bottom and in view, as a chat opens: the list is reversed.
        return ListView(
          key: const Key('tide-thread'),
          reverse: true,
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
          children: [
            for (final x in drafts.reversed) _DraftBubble(x, id),
            for (final x in lines) _Line(x),
            Panel(
              onTap: () => openTidePerson(context, id),
              child: Row(children: [
                _Avatar(_name(p), radius: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_name(p), style: T.w600(T.body2)),
                    Text([fmt.s(p['position']), fmt.s(p['company'])].where((x) => x.isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text3)),
                    if (camps.isNotEmpty) Text(camps.join(', '), maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: TideC.accent)),
                  ]),
                ),
                if (fmt.s(deal['stage']).isNotEmpty) _StagePill(fmt.s(deal['stage'])),
              ]),
            ),
          ],
        );
      },
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.r);
  final Map<String, dynamic> r;
  @override
  Widget build(BuildContext context) {
    final dir = fmt.s(r['direction']);
    final out = dir == 'out', side = out || dir == 'in';
    return Align(
      alignment: !side ? Alignment.center : (out ? Alignment.centerRight : Alignment.centerLeft),
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * (side ? 0.8 : 0.92)),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: BoxDecoration(
          color: out ? TideC.tint(0.18) : C.panel,
          border: Border.all(color: out ? TideC.tint(0.3) : C.border),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(14),
            topRight: const Radius.circular(14),
            bottomLeft: Radius.circular(dir == 'in' ? 4 : 14),
            bottomRight: Radius.circular(out ? 4 : 14),
          ),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (fmt.s(r['summary']).isNotEmpty) SelectableText(fmt.s(r['summary']), style: T.body2.copyWith(color: C.text)),
          if (fmt.s(r['outcome']).isNotEmpty) Text(fmt.s(r['outcome']), style: T.small.copyWith(color: TideC.accent2)),
          const SizedBox(height: 4),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(_kindIcon(fmt.s(r['kind'])), size: 12, color: C.text3),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                [if (out) fmt.s(r['by_name']), fmt.shortDate(r['at']), if (fmt.s(r['at']).length >= 16) fmt.s(r['at']).substring(11, 16)].where((x) => x.isNotEmpty).join(' · '),
                overflow: TextOverflow.ellipsis,
                style: T.tiny.copyWith(color: C.text3),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}

class _DraftBubble extends StatelessWidget {
  const _DraftBubble(this.r, this.person);
  final Map<String, dynamic> r;
  final String person;
  @override
  Widget build(BuildContext context) {
    final ok = fmt.s(r['status']) == 'approved';
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        key: Key('tide-draft-${fmt.s(r['id'])}'),
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.86),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: ok ? TideC.accent2 : C.amber)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${ok ? 'Approved, ready to send' : 'Draft, waiting for a yes'} · ${fmt.s(r['channel'])}', style: T.tiny.copyWith(color: ok ? TideC.accent2 : C.amber, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          SelectableText(fmt.s(r['text']), style: T.body2.copyWith(color: C.text)),
          Align(alignment: Alignment.centerRight, child: TextButton(onPressed: ok ? () => _openWeb('/contact/$person') : () => openTideApprovals(context), child: Text(ok ? 'Send on the web' : 'See approvals'))),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- Campaigns

class TideCampaigns extends StatelessWidget {
  const TideCampaigns({super.key});
  @override
  Widget build(BuildContext context) => _SnapBody(
        snap: AppScope.of(context).store.of('tideCampaigns', '/api/tide/t/campaigns'),
        builder: (d) {
          final list = fmt.lm(d['campaigns']);
          return ListView(
            key: const Key('tide-campaigns'),
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 40),
            children: [
              if (list.isEmpty) Panel(child: Text('No campaigns yet.', style: T.small.copyWith(color: C.text3))),
              for (final c in list) _card(c),
            ],
          );
        },
      );

  Widget _card(Map<String, dynamic> c) {
    final n = fmt.m(c['counts']);
    final reached = fmt.i(n['contacted']), replied = fmt.i(n['replied']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(
        onTap: () => _openWeb('/campaign/${fmt.s(c['id'])}'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Expanded(child: Text(fmt.s(c['name']), style: T.w600(T.body2))), _CampaignPills([fmt.s(c['tag'])]), const SizedBox(width: 6), _StagePill(fmt.s(c['status']))]),
          if (fmt.s(c['goal']).isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 4), child: Text(fmt.s(c['goal']), maxLines: 3, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text3))),
          const SizedBox(height: 10),
          Row(children: [
            _Figure('${fmt.i(n['people'])}', 'people'),
            _Figure('$reached', 'reached'),
            _Figure('$replied', reached == 0 ? 'replied' : 'replied, ${(replied * 100 / reached).round()}%'),
            _Figure('${fmt.i(n['won'])}', 'joined'),
          ]),
        ]),
      ),
    );
  }
}

/// The next seven days of tide's calendar. An event waiting for a yes says so.
class _CalendarWeek extends StatelessWidget {
  const _CalendarWeek();
  @override
  Widget build(BuildContext context) {
    String day(DateTime t) => t.toIso8601String().substring(0, 10);
    final now = DateTime.now();
    final from = day(now), to = day(now.add(const Duration(days: 7)));
    final snap = AppScope.of(context).store.of('tideCalendar$from', '/api/tide/t/calendar?from=$from&to=$to');
    snap.ensureFresh(maxAge: const Duration(minutes: 5), retryAfter: const Duration(seconds: 30));
    return ListenableBuilder(
      listenable: snap,
      builder: (context, _) {
        // Next steps and follow-ups have their own lists here.
        final items = [for (final i in fmt.lm(fmt.m(snap.value)['items'])) if (!const ['next', 'followup'].contains(fmt.s(i['kind']))) i];
        if (items.isEmpty) return const SizedBox.shrink();
        return Column(key: const Key('tide-calendar'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const DashSection('On the calendar'),
          for (final i in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Panel(
                onTap: i['own'] == true && fmt.s(i['id']).isNotEmpty ? () => openTideEvent(context, i, onChanged: snap.refresh) : () => _openWeb('/calendar'),
                child: Row(children: [
                  Icon(fmt.s(i['kind']) == 'call' ? Icons.call_outlined : Icons.event_rounded, size: 18, color: TideC.accent),
                  const SizedBox(width: 10),
                  Expanded(child: Text(fmt.s(i['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text))),
                  const SizedBox(width: 8),
                  Text(
                    [fmt.shortDate(i['at']), if (fmt.s(i['at']).length >= 16) fmt.s(i['at']).substring(11, 16), if (fmt.s(i['status']) == 'tentative') 'waiting for a yes'].join(' · '),
                    style: T.tiny.copyWith(color: fmt.s(i['status']) == 'tentative' ? C.amber : C.text3),
                  ),
                ]),
              ),
            ),
        ]);
      },
    );
  }
}

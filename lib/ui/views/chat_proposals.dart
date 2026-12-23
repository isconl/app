import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../widgets/common.dart';

/// BI26121008 (Sconl, 10 Dec 2026: "the isocial space ... is just showing empty cards or tiles ... architect and build
/// it with the best user experience and everything wired correctly"). 728 proposals distilled from his imported chats
/// (asks, open items, profile facts, decisions, commitments) sat pending with no screen to review them. This is that
/// screen: grouped by kind, each with its quote and date, approved or rejected one at a time or a whole person at once,
/// through the social engine's `circle.chat.proposals.decide` (`{ids, decision}`).
class ChatProposalsView extends StatefulWidget {
  const ChatProposalsView({super.key, this.names = const {}});

  /// Person id to display name, from circle, so a proposal reads "Joel" rather than an id.
  final Map<String, String> names;

  @override
  State<ChatProposalsView> createState() => _ChatProposalsViewState();
}

const kProposalKinds = <String, (String, IconData)>{
  'asks': ('Asks of you', Icons.help_outline_rounded),
  'commitments': ('Your commitments', Icons.handshake_outlined),
  'openItems': ('Open items', Icons.pending_actions_rounded),
  'decisions': ('Decisions', Icons.gavel_rounded),
  'profileFacts': ('Facts about people', Icons.person_search_rounded),
};

class _ChatProposalsViewState extends State<ChatProposalsView> {
  List<Map<String, dynamic>> _all = [];
  String _kind = 'asks';
  bool _loading = true;
  String? _error;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await AppScope.of(context).api.getJson('/api/circle/import-chat/proposals', cold: true, stored: false);
      final rows = [
        for (final r in fmt.lm(fmt.m(res)['proposals'])) fmt.m(r),
      ].where((r) => fmt.s(r['STATUS']) == 'pending').toList()
        ..sort((a, b) => fmt.s(b['MSG_DATE']).compareTo(fmt.s(a['MSG_DATE'])));
      if (!mounted) return;
      setState(() {
        _all = rows;
        _loading = false;
        if (_count(_kind) == 0) {
          _kind = kProposalKinds.keys.firstWhere((k) => _count(k) > 0, orElse: () => _kind);
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Could not load the proposals. Pull down to try again.';
        });
      }
    }
  }

  int _count(String kind) => _all.where((r) => fmt.s(r['KIND']) == kind).length;

  String _who(Map<String, dynamic> r) {
    final id = fmt.s(r['PERSON_ID']);
    final n = widget.names[id];
    if (n != null && n.isNotEmpty) return n;
    final w = fmt.s(r['WHO']);
    return w.isNotEmpty && w != '-' ? w : 'Someone';
  }

  Future<void> _decide(List<String> ids, String decision) async {
    setState(() => _busy.addAll(ids));
    try {
      await AppScope.of(context).api.postJson('/api/circle/import-chat/proposals/decide', {'ids': ids, 'decision': decision});
      if (!mounted) return;
      setState(() => _all.removeWhere((r) => ids.contains(fmt.s(r['ID']))));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${ids.length == 1 ? 'One' : '${ids.length}'} ${decision == 'approve' ? 'kept' : 'dismissed'}.'),
        duration: const Duration(seconds: 2),
      ));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Not saved. Check the connection and try again.')));
      }
    } finally {
      if (mounted) setState(() => _busy.removeAll(ids));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()));
    if (_error != null) {
      return Panel(child: Column(children: [
        Text(_error!, style: T.body2),
        const SizedBox(height: 8),
        TextButton(onPressed: _load, child: const Text('Try again')),
      ]));
    }
    if (_all.isEmpty) {
      return const Panel(child: Text('Nothing waiting. Every proposal from your chats has been reviewed.'));
    }
    final rows = _all.where((r) => fmt.s(r['KIND']) == _kind).toList();
    final byPerson = <String, List<Map<String, dynamic>>>{};
    for (final r in rows) {
      byPerson.putIfAbsent(fmt.s(r['PERSON_ID']), () => []).add(r);
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        key: const Key('chat-proposals'),
        padding: const EdgeInsets.all(14),
        children: [
          Text('${_all.length} waiting from your chats. Keep what is true and useful; dismiss the rest.',
              style: T.small.copyWith(color: C.text3)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final e in kProposalKinds.entries)
              ChoiceChip(
                avatar: Icon(e.value.$2, size: 16),
                label: Text('${e.value.$1} · ${_count(e.key)}'),
                selected: _kind == e.key,
                onSelected: _count(e.key) == 0 ? null : (_) => setState(() => _kind = e.key),
              ),
          ]),
          const SizedBox(height: 12),
          for (final entry in byPerson.entries) ...[
            Row(children: [
              Expanded(child: SectionLabel('${_who(entry.value.first)} · ${entry.value.length}')),
              TextButton(
                onPressed: () => _decide([for (final r in entry.value) fmt.s(r['ID'])], 'approve'),
                child: const Text('Keep all'),
              ),
            ]),
            for (final r in entry.value) _card(r),
          ],
        ],
      ),
    );
  }

  Widget _card(Map<String, dynamic> r) {
    final id = fmt.s(r['ID']);
    final quote = fmt.s(r['QUOTE']);
    final due = fmt.s(r['DUE']);
    final busy = _busy.contains(id);
    return Padding(
      padding: const EdgeInsets.only(bottom: Sz.cardGap),
      child: Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(fmt.s(r['TEXT']), style: T.body2.copyWith(color: C.text)),
          if (quote.isNotEmpty && quote != '-') ...[
            const SizedBox(height: 6),
            Text('"$quote"', maxLines: 3, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text3, fontStyle: FontStyle.italic)),
          ],
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
              child: Text(
                [
                  if (fmt.s(r['MSG_DATE']).isNotEmpty) fmt.s(r['MSG_DATE']),
                  if (due.isNotEmpty && due != '-') 'due $due',
                ].join(' · '),
                style: T.tiny.copyWith(color: C.text3),
              ),
            ),
            if (busy)
              const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            else ...[
              TextButton(onPressed: () => _decide([id], 'reject'), child: const Text('Dismiss')),
              FilledButton.tonal(onPressed: () => _decide([id], 'approve'), child: const Text('Keep')),
            ],
          ]),
        ]),
      ),
    );
  }
}

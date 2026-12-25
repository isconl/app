/// BI26121522 (Sconl, 15 Dec 2026): the AI service. One provider set here, every AI task on the server runs through it,
/// and every call is counted. Its first task turns a day's notes into a journal entry and ideas for him to keep or leave.
///
/// The server part is sync's `ai.*` capabilities (Rust, fleet-rs), reached through hub: `/api/ai/providers`,
/// `/api/ai/settings`, `/api/ai/usage`, `/api/ai/distil`. Provider keys stay there; the phone only learns whether one is
/// set. A distilled entry is a draft until he saves it, and saving uses the ordinary journal and ideas writes.
library;

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../data/lesson_notes.dart';
import '../../data/note_entries.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../widgets/common.dart';

/// The notes written on [day] across every module and space, oldest first, as the distiller takes them. A padlocked note is
/// never among them (BI26122540). Pure, tested.
List<Map<String, String>> notesOfDay(List<LessonNote> notes, DateTime day) {
  final out = <(DateTime, Map<String, String>)>[];
  for (final n in notes) {
    for (final e in parseNoteEntries(n.text)) {
      final at = e.created?.toLocal();
      if (e.locked || at == null || e.text.trim().isEmpty || at.year != day.year || at.month != day.month || at.day != day.day) continue;
      final hm = '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
      out.add((at, {'id': e.id, 'at': hm, 'text': e.text.trim()}));
    }
  }
  out.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final x in out) x.$2];
}

/// 12345 as "12.3k", for token counts.
String tokenCount(num n) => n < 1000 ? '${n.round()}' : (n < 1000000 ? '${(n / 1000).toStringAsFixed(1)}k' : '${(n / 1000000).toStringAsFixed(1)}M');

class AiServiceScreen extends StatelessWidget {
  const AiServiceScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('AI service')),
        body: const AiServiceView(),
      );
}

class AiServiceView extends StatelessWidget {
  const AiServiceView({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final providers = store.of('aiProviders', '/api/ai/providers');
    final usage = store.of('aiUsage', '/api/ai/usage?days=30');
    return SnapshotView(
      snapshot: providers,
      builder: (context, data) {
        if (!usage.hasData && !usage.loading && !usage.notServed && usage.error == null) usage.refresh();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SectionLabel('Provider'),
          _ProviderCard(data: fmt.m(data), onSaved: providers.refresh),
          const SectionLabel('Notes to journal'),
          _DistilCard(provider: _label(fmt.m(data)), onRun: usage.refresh),
          const SectionLabel('Usage, last 30 days'),
          ListenableBuilder(
            listenable: usage,
            builder: (context, _) => usage.hasData
                ? AiUsageCard(usage: fmt.m(usage.value))
                : Panel(child: Text(usage.loading ? 'Loading…' : 'Usage could not be loaded. Pull down to try again.', style: T.small.copyWith(color: C.text3))),
          ),
        ]);
      },
    );
  }
}

String _label(Map<String, dynamic> data) {
  final id = fmt.s(fmt.m(data['active'])['provider']);
  for (final p in fmt.lm(data['providers'])) {
    if (fmt.s(p['id']) == id) return fmt.s(p['label']);
  }
  return id;
}

class _ProviderCard extends StatefulWidget {
  const _ProviderCard({required this.data, required this.onSaved});
  final Map<String, dynamic> data;
  final Future<bool> Function() onSaved;

  @override
  State<_ProviderCard> createState() => _ProviderCardState();
}

class _ProviderCardState extends State<_ProviderCard> {
  late final Map<String, dynamic> _active = fmt.m(widget.data['active']);
  late String _provider = fmt.s(_active['provider']);
  late final _model = TextEditingController(text: fmt.s(_active['model']));
  late bool _paid = fmt.b(_active['allowPaid']);
  bool _saving = false;

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await AppScope.of(context).api.postJson(
          '/api/ai/settings', {'provider': _provider, 'model': _model.text.trim(), 'allowPaid': _paid},
          queueIfOffline: false);
      await widget.onSaved();
      if (mounted) toast(context, 'Every AI task now uses ${_model.text.trim()}');
    } catch (e) {
      if (mounted) toast(context, 'Not saved: $e', error: true);
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final providers = fmt.lm(widget.data['providers']);
    final chosen = providers.firstWhere((p) => fmt.s(p['id']) == _provider, orElse: () => const {});
    return Panel(
      key: const Key('ai-provider-card'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Segmented(
          options: [for (final p in providers) fmt.s(p['label'])],
          value: fmt.s(chosen['label']),
          onChanged: (v) {
            final p = providers.firstWhere((p) => fmt.s(p['label']) == v);
            setState(() {
              _provider = fmt.s(p['id']);
              _model.text = _provider == fmt.s(_active['provider']) ? fmt.s(_active['model']) : fmt.s(p['defaultModel']);
            });
          },
        ),
        const SizedBox(height: 10),
        Text(fmt.b(chosen['hasKey']) ? 'Key set on the server' : 'No key on the server yet',
            style: T.small.copyWith(color: fmt.b(chosen['hasKey']) ? C.greenBright : C.amber)),
        Text('Free: ${fmt.s(chosen['free'])}', style: T.small.copyWith(color: C.text3)),
        const SizedBox(height: 10),
        TextField(key: const Key('ai-model'), controller: _model, autocorrect: false, decoration: const InputDecoration(labelText: 'Model')),
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile(
            key: const Key('ai-allow-paid'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Allow models that bill'),
            subtitle: const Text('Off: the server refuses anything that is not free'),
            value: _paid,
            onChanged: (v) => setState(() => _paid = v),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(key: const Key('ai-save'), onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save')),
        ),
      ]),
    );
  }
}

class _DistilCard extends StatefulWidget {
  const _DistilCard({required this.provider, required this.onRun});
  final String provider;
  final Future<bool> Function() onRun;

  @override
  State<_DistilCard> createState() => _DistilCardState();
}

class _DistilCardState extends State<_DistilCard> {
  bool _yesterday = false, _running = false, _journalSaved = false;
  Map<String, dynamic>? _draft;
  String? _problem;
  final _body = TextEditingController();
  final _ideasSaved = <int>{};

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final services = AppScope.of(context);
    setState(() {
      _running = true;
      _problem = null;
      _draft = null;
      _journalSaved = false;
      _ideasSaved.clear();
    });
    try {
      final now = DateTime.now();
      final day = DateTime(now.year, now.month, now.day - (_yesterday ? 1 : 0));
      final notes = notesOfDay(await services.lessonNotes.allNotes(), day);
      if (notes.isEmpty) {
        _problem = 'No notes on this phone for ${_yesterday ? 'yesterday' : 'today'}.';
      } else {
        final res = fmt.m(await services.api.postJson('/api/ai/distil', {'date': fmt.isoDate(day), 'notes': notes}, queueIfOffline: false));
        _draft = res;
        final j = fmt.m(res['journal']);
        _body.text = [fmt.s(j['title']), fmt.s(j['body'])].where((x) => x.isNotEmpty).join('\n\n');
        widget.onRun();
      }
    } catch (e) {
      _problem = '$e';
    }
    if (mounted) setState(() => _running = false);
  }

  Future<void> _saveJournal() async {
    final r = await AppScope.of(context).mutations.addJournal(body: _body.text.trim(), tags: 'from-notes');
    if (!mounted) return;
    if (!r.ok) return toast(context, r.error!, error: true);
    setState(() => _journalSaved = true);
    toast(context, r.queued ? 'Saved on the phone, sends when online' : 'Saved to your journal');
  }

  Future<void> _saveIdea(int i, Map<String, dynamic> idea) async {
    final r = await AppScope.of(context).mutations.addIdea(title: fmt.s(idea['title']), body: fmt.s(idea['body']), tags: 'from-notes');
    if (!mounted) return;
    if (!r.ok) return toast(context, r.error!, error: true);
    setState(() => _ideasSaved.add(i));
  }

  @override
  Widget build(BuildContext context) {
    final ideas = fmt.lm(_draft?['ideas']);
    final hasJournal = fmt.s(fmt.m(_draft?['journal'])['body']).isNotEmpty;
    final left = (_draft?['leftOut'] as List?)?.length ?? 0;
    final quiet = T.small.copyWith(color: C.text3);
    return Panel(
      key: const Key('ai-distil-card'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Drafts a journal entry and ideas from a day\'s notes. The notes are sent to ${widget.provider}; nothing is kept until you save it.', style: quiet),
        const SizedBox(height: 10),
        Segmented(options: const ['Today', 'Yesterday'], value: _yesterday ? 'Yesterday' : 'Today', onChanged: (v) => setState(() => _yesterday = v == 'Yesterday')),
        const SizedBox(height: 10),
        FilledButton(key: const Key('ai-distil'), onPressed: _running ? null : _run, child: Text(_running ? 'Reading your notes…' : 'Draft from my notes')),
        if (_problem != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_problem!, style: T.small.copyWith(color: C.amber))),
        if (_draft != null) ...[
          const SizedBox(height: 14),
          if (left > 0) Text('$left long ${left == 1 ? 'note was' : 'notes were'} left out of this draft.', style: T.small.copyWith(color: C.amber)),
          if (!hasJournal) Text('Nothing in these notes reads as a journal entry.', style: quiet),
          if (hasJournal) ...[
            TextField(key: const Key('ai-journal'), controller: _body, enabled: !_journalSaved, maxLines: null, decoration: const InputDecoration(labelText: 'Journal entry')),
            const SizedBox(height: 8),
            OutlinedButton(key: const Key('ai-save-journal'), onPressed: _journalSaved ? null : _saveJournal, child: Text(_journalSaved ? 'In your journal' : 'Save to journal')),
          ],
          for (var i = 0; i < ideas.length; i++)
            Material(type: MaterialType.transparency, child: ListTile(
              key: Key('ai-idea-$i'),
              contentPadding: EdgeInsets.zero,
              title: Text(fmt.s(ideas[i]['title'])),
              subtitle: Text('${fmt.s(ideas[i]['body'])}\n"${fmt.s(ideas[i]['quote'])}"'),
              trailing: TextButton(onPressed: _ideasSaved.contains(i) ? null : () => _saveIdea(i, ideas[i]), child: Text(_ideasSaved.contains(i) ? 'Kept' : 'Keep idea')),
            )),
        ],
      ]),
    );
  }
}

/// What the AI service has spent: today against the daily limit, then by task and by model.
class AiUsageCard extends StatelessWidget {
  const AiUsageCard({super.key, required this.usage});
  final Map<String, dynamic> usage;

  @override
  Widget build(BuildContext context) {
    final total = fmt.m(usage['total']), today = fmt.m(usage['today']);
    final used = fmt.i(today['tokens']), cap = fmt.i(today['cap']), failed = fmt.i(total['failed']);
    final quiet = T.small.copyWith(color: C.text3);
    Widget rows(String head, List<Map<String, dynamic>> list, String name) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SizedBox(height: 12),
          Text(head, style: quiet),
          for (final r in list)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(children: [
                Expanded(child: Text(fmt.s(r[name]), style: T.body2)),
                Text('${fmt.i(r['calls'])} · ${tokenCount(fmt.i(r['tokensIn']) + fmt.i(r['tokensOut']))}', style: T.monoSmall),
              ]),
            ),
        ]);
    return Panel(
      key: const Key('ai-usage-card'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${fmt.i(total['calls'])} calls, ${tokenCount(fmt.i(total['tokensIn']) + fmt.i(total['tokensOut']))} tokens${failed > 0 ? ', $failed failed' : ''}', style: T.title),
        const SizedBox(height: 10),
        LinearProgressIndicator(value: cap == 0 ? 0 : (used / cap).clamp(0, 1).toDouble(), color: C.green, backgroundColor: C.border),
        const SizedBox(height: 6),
        Text('Today: ${tokenCount(used)} of ${tokenCount(cap)} tokens', style: quiet),
        if (usage['persisted'] == false) Text('Counted since the server last started; its store is not connected.', style: T.small.copyWith(color: C.amber)),
        rows('By task (calls, tokens)', fmt.lm(usage['tasks']), 'task'),
        rows('By model', fmt.lm(usage['models']), 'model'),
      ]),
    );
  }
}

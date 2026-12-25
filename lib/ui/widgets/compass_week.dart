import 'package:flutter/material.dart';
import 'package:slate_ui/slate_ui.dart' show RowDetailScreen, RowSummary, SlateClient, TodayData;

import '../../app_scope.dart';
import '../../data/note_entries.dart';
import '../../services/slate_hub_client.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../shell.dart' show SecondaryScreen;
import '../views/slate.dart';
import '../views/slate_decisions.dart';
import 'common.dart';

/// BI26121005 (Sconl, 10 Dec 2026, on Real Talk module 08): Compass carries the weekly shape the module asks for:
/// plan three things on Monday, check them on Friday. The three are sprint goals whose note starts with the ISO week
/// (`week:2026-W50`), so they live in scope's plans with everything else, sync across phones, and need no new route.

/// ISO 8601 week key for [d], e.g. `2026-W50`.
String isoWeekKey(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  final thursday = day.add(Duration(days: 4 - day.weekday));
  final firstThursday = DateTime(thursday.year, 1, 4);
  final week1Monday = firstThursday.subtract(Duration(days: firstThursday.weekday - 1));
  final week = thursday.difference(week1Monday).inDays ~/ 7 + 1;
  return '${thursday.year}-W${week.toString().padLeft(2, '0')}';
}

/// The note prefix that ties a plan to a week.
String weekTag(DateTime d) => 'week:${isoWeekKey(d)}';

/// This week's three, in the order they were added.
List<Map<String, dynamic>> weekThree(List<Map<String, dynamic>> plans, DateTime now) {
  final tag = weekTag(now);
  return plans.where((p) => fmt.s(p['NOTE']).startsWith(tag)).toList()
    ..sort((a, b) => fmt.s(a['CREATED_AT']).compareTo(fmt.s(b['CREATED_AT'])));
}

/// Monday to Thursday is plan time; Friday on is check time.
bool isCheckDay(DateTime now) => now.weekday >= DateTime.friday;

class CompassWeek extends StatefulWidget {
  const CompassWeek({super.key, required this.plans, this.now});
  final List<Map<String, dynamic>> plans;
  final DateTime? now;

  @override
  State<CompassWeek> createState() => _CompassWeekState();
}

class _CompassWeekState extends State<CompassWeek> {
  final _field = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _add(DateTime now) async {
    final title = _field.text.trim();
    if (title.isEmpty || _busy) return;
    setState(() => _busy = true);
    final res = await AppScope.of(context).mutations.addPlan(title: title, horizon: 'sprint', note: '${weekTag(now)} (one of this week\'s three)');
    if (!mounted) return;
    setState(() => _busy = false);
    if (res.ok) {
      _field.clear();
    } else {
      toast(context, res.error ?? 'Could not add', error: true);
    }
  }

  Future<void> _mark(Map<String, dynamic> p, String status) async {
    final res = await AppScope.of(context).mutations.setPlanStatus(fmt.s(p['ID']), status);
    if (!mounted) return;
    if (!res.ok) toast(context, res.error ?? 'Could not save', error: true);
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.now ?? DateTime.now();
    final three = weekThree(widget.plans, now);
    final check = isCheckDay(now);
    final done = three.where((p) => fmt.s(p['STATUS']) == 'achieved').length;
    return Panel(
      key: const Key('compass-week'),
      margin: const EdgeInsets.only(bottom: Sz.cardGap),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('This week · ${isoWeekKey(now)}', style: T.label)),
          Text(check ? 'Friday check · $done of ${three.length} done' : 'Plan Monday, check Friday', style: T.tiny),
        ]),
        const SizedBox(height: 8),
        if (three.isEmpty)
          Text(check ? 'No three were set this week. Set next week\'s on Monday.' : 'Three things that make this week count. Name them now.',
              style: T.small.copyWith(color: C.text2)),
        for (final p in three)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              Icon(
                switch (fmt.s(p['STATUS'])) {
                  'achieved' => Icons.check_circle_rounded,
                  'missed' => Icons.cancel_outlined,
                  _ => Icons.radio_button_unchecked_rounded,
                },
                size: 18,
                color: switch (fmt.s(p['STATUS'])) { 'achieved' => C.green, 'missed' => C.red, _ => C.text3 },
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(fmt.s(p['TITLE']), style: T.body)),
              if (check && fmt.s(p['STATUS']) == 'active') ...[
                TextButton(onPressed: () => _mark(p, 'achieved'), child: const Text('Done')),
                TextButton(onPressed: () => _mark(p, 'missed'), child: const Text('Missed')),
              ],
            ]),
          ),
        if (three.length < 3 && !check)
          Row(children: [
            Expanded(
              child: TextField(
                key: const Key('compass-week-field'),
                controller: _field,
                decoration: InputDecoration(isDense: true, hintText: 'Thing ${three.length + 1} of 3'),
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _add(now),
              ),
            ),
            IconButton(tooltip: 'Add', icon: const Icon(Icons.add_rounded), onPressed: _busy ? null : () => _add(now)),
          ]),
      ]),
    );
  }
}

/// BI26121005: what slate holds for Sconl, on the planning page: decisions and hands steps waiting on him, and the day's
/// pace. Read through hub (the app holds no slate token); a failed read says so in one line.
class CompassSlate extends StatefulWidget {
  const CompassSlate({super.key, this.client});
  final SlateClient? client;

  @override
  State<CompassSlate> createState() => _CompassSlateState();
}

class _CompassSlateState extends State<CompassSlate> {
  Future<(List<RowSummary>, List<RowSummary>, TodayData?)>? _load;

  Future<(List<RowSummary>, List<RowSummary>, TodayData?)> _fetch(SlateClient c) async {
    final results = await Future.wait<Object?>([
      c.decisions().catchError((_) => <RowSummary>[]),
      c.rows(type: 'manual').catchError((_) => <RowSummary>[]),
      c.today().then<TodayData?>((t) => t).catchError((_) => null),
    ]);
    return (results[0] as List<RowSummary>, results[1] as List<RowSummary>, results[2] as TodayData?);
  }

  void _push(String title, Widget child) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => SecondaryScreen(title: title, child: child)));

  @override
  Widget build(BuildContext context) {
    _load ??= _fetch(widget.client ?? HubSlateClient(AppScope.of(context).api));
    return FutureBuilder<(List<RowSummary>, List<RowSummary>, TodayData?)>(
      future: _load,
      builder: (context, snap) {
        final data = snap.data;
        return Panel(
          key: const Key('compass-slate'),
          margin: const EdgeInsets.only(bottom: Sz.cardGap),
          onTap: () {
            SlateView.remembered = SlateTab.asks;
            _push('xSlate', const SlateView());
          },
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Expanded(child: Text('From slate', style: T.label)),
              if (data?.$3 != null) Text('${data!.$3!.closedToday} closed today · ${data.$3!.inFlight} in flight', style: T.tiny),
            ]),
            const SizedBox(height: 6),
            if (data == null)
              Text(snap.hasError ? 'slate could not be read just now.' : 'Reading slate...', style: T.small.copyWith(color: C.text3))
            else ...[
              InkWell(
                onTap: () => _push('Decisions & Risks', const DecisionsView()),
                child: Text('${data.$1.length} waiting on your call', style: T.body.copyWith(fontWeight: FontWeight.w600)),
              ),
              const SizedBox(height: 4),
              Text('${data.$2.length} hands steps', style: T.small.copyWith(color: C.text2)),
              for (final r in data.$2.take(3))
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('· ${r.title}', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small),
                ),
            ],
          ]),
        );
      },
    );
  }
}


/// BI26121010 (Sconl, 10 Dec 2026: Compass "syncing with slate on notes and tasks"): his study notes as planning
/// input. Notes still waiting for a session to act on them, newest first, and the ones already acted on with the slate
/// row each became; a row opens in place (hub reads it by id alone, project `_`). Read from the phone's own notes, so it
/// works offline; the `distilled=` and `row=` stamps arrive from the notes ledger (`_kit/bin/learning/notes.js stamp`).
class NotesDigest {
  const NotesDigest(this.pending, this.filed, this.pendingCount);
  final List<NoteEntry> pending;
  final List<NoteEntry> filed;
  final int pendingCount;
}

/// The newest [take] pending notes and the newest [take] notes that carry a row id, from module note texts.
NotesDigest notesDigest(Iterable<String> texts, {int take = 3}) {
  final all = [for (final t in texts) ...parseNoteEntries(t).where((e) => e.id != 'legacy' && !e.locked && e.text.trim().isNotEmpty)];
  int byNewest(NoteEntry a, NoteEntry b) => (b.created ?? DateTime(0)).compareTo(a.created ?? DateTime(0));
  final pending = all.where((e) => !e.isDistilled).toList()..sort(byNewest);
  final filed = all.where((e) => e.row.isNotEmpty).toList()..sort(byNewest);
  return NotesDigest(pending.take(take).toList(), filed.take(take).toList(), pending.length);
}

class CompassNotes extends StatefulWidget {
  const CompassNotes({super.key, this.texts});

  /// Module note texts, for tests; the phone's own notes otherwise.
  final List<String>? texts;

  @override
  State<CompassNotes> createState() => _CompassNotesState();
}

class _CompassNotesState extends State<CompassNotes> {
  Future<NotesDigest>? _load;

  Future<NotesDigest> _fetch() async {
    final texts = widget.texts ?? [for (final r in await AppScope.of(context).db.allLessonNotes()) fmt.s(r['text'])];
    return notesDigest(texts);
  }

  void _open(String id) {
    final app = AppScope.of(context);
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => RowDetailScreen(client: HubSlateClient(app.api), stepUp: passkeyWriteStepUp(app.api, app.session.passkeys), id: id, project: '_'),
      ),
    );
  }

  String _line(NoteEntry e) {
    final t = e.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.length > 90 ? '${t.substring(0, 89)}…' : t;
  }

  @override
  Widget build(BuildContext context) {
    _load ??= _fetch();
    return FutureBuilder<NotesDigest>(
      future: _load,
      builder: (context, snap) {
        final d = snap.data;
        return Panel(
          key: const Key('compass-notes'),
          margin: const EdgeInsets.only(bottom: Sz.cardGap),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Expanded(child: Text('Notes into plans', style: T.label)),
              if (d != null) Text('${d.pendingCount} waiting to be acted on', key: const Key('compass-notes-count'), style: T.tiny),
            ]),
            const SizedBox(height: 6),
            if (d == null)
              Text('Reading your notes...', style: T.small.copyWith(color: C.text3))
            else ...[
              if (d.pending.isEmpty) Text('Every note has been acted on.', style: T.small.copyWith(color: C.text2)),
              for (final e in d.pending)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('· ${_line(e)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small),
                ),
              if (d.filed.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Became work', style: T.small.copyWith(color: C.text2, fontWeight: FontWeight.w600)),
                for (final e in d.filed)
                  InkWell(
                    key: Key('compass-note-row-${e.row}'),
                    onTap: () => _open(e.row),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(children: [
                        Badge2(e.row, color: C.greenBg, textColor: C.greenBright),
                        const SizedBox(width: 8),
                        Expanded(child: Text(_line(e), maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small)),
                      ]),
                    ),
                  ),
              ],
            ],
          ]),
        );
      },
    );
  }
}

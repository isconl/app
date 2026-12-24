import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../widgets/common.dart';
import '../widgets/dashboard/space_dashboard.dart';
import '../widgets/space_header.dart';
import 'codex_books.dart';
import 'ideas.dart';
import 'journal.dart';
import 'study_notes_view.dart';

/// BI26092651 and BI26100207: Codex, "what you thought, and what you did about it".
/// Journal and Ideas merged into one place, as on the web console on 16 Sep 2026
/// (UI label canon row 5). Both keep their own views and routes; Codex is the
/// tabs over them, with a Scans tab for captured pages.
class CodexView extends StatelessWidget {
  const CodexView({super.key});

  static const tabs = ['Overview', 'Books', 'Journals', 'Ideas', 'Scans'];

  /// BI26101802: the search finds a journal entry or an idea and sends Codex to the tab that holds it.
  static List<SpaceHit> hitsFor(BuildContext context) {
    final store = AppScope.of(context).store;
    return [
      for (final e in fmt.lm(fmt.m(store.journal.value)['entries']))
        SpaceHit(
          title: fmt.s(e['BODY']).split('\n').first,
          subtitle: [fmt.s(e['DATE']), fmt.s(e['AI_NOTE'])].where((x) => x.isNotEmpty).join(' · '),
          tab: 2,
        ),
      for (final i in fmt.lm(fmt.m(store.ideas.value)['ideas']))
        SpaceHit(
          title: fmt.s(i['TITLE']),
          subtitle: [fmt.s(i['BODY']), fmt.s(i['NOTE']), fmt.s(i['TAGS'])].where((x) => x.isNotEmpty).join(' · '),
          tab: 3,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return SpaceView(
      space: 'codex',
      searchHint: 'Search journals and ideas',
      subtitle: 'what you thought, and what you did about it',
      subtitleKey: const ValueKey('codex-subtitle'),
      hits: hitsFor,
      tabs: const [
        // BI26112930: Codex lands on its dashboard.
        SpaceTab('Overview', CodexDashboard()),
        // BI26121330: the autobiography and the memoir, read like modules.
        SpaceTab('Books', CodexBooksView()),
        // BI26120102: study notes live with the journal, each keeping its module and paragraph.
        SpaceTab('Journals', JournalAndNotes()),
        SpaceTab('Ideas', IdeasView()),
        SpaceTab('Scans', CodexScansView()),
      ],
    );
  }
}

/// BI26112930: Codex's dashboard. The square is journal entries, this month beneath; beside it ideas and the ones
/// acted on; the strip is the last 7 days, 30 days and ideas still open; then ideas by stage and entries by month.
class CodexDashboard extends StatelessWidget {
  const CodexDashboard({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    return ListenableBuilder(
      listenable: Listenable.merge([store.journal, store.ideas]),
      builder: (context, _) {
        final entries = fmt.lm(fmt.m(store.journal.value)['entries']);
        final ideas = fmt.lm(fmt.m(store.ideas.value)['ideas']).where((i) => fmt.s(i['STATUS']) != 'dropped').toList();
        final now = DateTime.now();
        String day(Map<String, dynamic> e) => fmt.s(e['DATE']);
        bool within(Map<String, dynamic> e, int days) {
          final d = DateTime.tryParse(day(e));
          return d != null && now.difference(d).inDays < days;
        }

        final month = fmt.isoDate(now).substring(0, 7);
        final byMonth = <String, int>{};
        for (final e in entries) {
          final m = day(e).length >= 7 ? day(e).substring(0, 7) : '';
          if (m.isNotEmpty) byMonth[m] = (byMonth[m] ?? 0) + 1;
        }
        final byStage = <String, int>{};
        for (final i in ideas) {
          final st = fmt.s(i['STAGE']).isEmpty ? 'new' : fmt.s(i['STAGE']);
          byStage[st] = (byStage[st] ?? 0) + 1;
        }
        final acted = byStage.entries.where((e) => e.key.toLowerCase().contains('act')).fold(0, (a, e) => a + e.value);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 96),
          child: SpaceDashboard(
            layout: DashLayout.mirror,
            key: const Key('codex-dashboard'),
            hero: DashHero(
              main: DashStat(label: 'journal entries', value: entries.length.toDouble(), icon: Icons.menu_book_rounded,
                  color: const Color(0xFFBC8CFF), sub: '${byMonth[month] ?? 0} this month', detail: (_) => DashBreakdown(items: byMonth, max: 12)),
              second: DashStat(label: 'this week', value: entries.where((e) => within(e, 7)).length.toDouble(), icon: Icons.edit_note_rounded),
            ),
            side: [
              DashStat(label: 'Ideas', value: ideas.length.toDouble(), icon: Icons.lightbulb_rounded, color: C.amber, detail: (_) => DashBreakdown(items: byStage)),
              DashStat(label: 'acted on', value: acted.toDouble(), icon: Icons.task_alt_rounded, color: C.greenBright),
            ],
            tri: [
              DashStat(label: 'entries, 7 days', value: entries.where((e) => within(e, 7)).length.toDouble(), color: C.text),
              DashStat(label: 'entries, 30 days', value: entries.where((e) => within(e, 30)).length.toDouble(), color: const Color(0xFFBC8CFF)),
              DashStat(label: 'ideas open', value: (ideas.length - acted).toDouble(), color: C.amber),
            ],
            blocks: [
              DashBlock(title: 'Ideas by stage', accent: C.amber, child: DashBreakdown(items: byStage)),
              DashBlock(title: 'Entries by month', accent: const Color(0xFFBC8CFF), child: DashBreakdown(items: byMonth, max: 6)),
            ],
          ),
        );
      },
    );
  }
}

/// Captured pages. Nothing serves them to the phone yet, so this says so rather
/// than calling a route that does not exist and showing an error on every visit.
class CodexScansView extends StatelessWidget {
  const CodexScansView({super.key});

  @override
  Widget build(BuildContext context) {
    return const EmptyState(
      'No scans yet',
      'Pages you capture will list here once the capture step is on the server. '
          'Journals and ideas work now.',
      icon: Icons.document_scanner_outlined,
    );
  }
}

/// What "Make it a task" did, for the caller to tell the user.
enum PromoteOutcome { done, queued, failed }

class PromoteResult {
  const PromoteResult(this.outcome, {this.error, this.stageMoved = false});
  final PromoteOutcome outcome;
  final String? error;

  /// Whether the idea was also moved to the `acted` stage (only when the server offers that stage).
  final bool stageMoved;
}

/// Turns an idea into a task: creates the task through the tasks API (queued when
/// offline, like every write), then moves the idea to `acted` if the server's stage
/// list has it. The idea keeps its own record; nothing is deleted.
Future<PromoteResult> promoteIdeaToTask(AppServices services, Map<String, dynamic> idea, List<String> stages) async {
  final title = fmt.s(idea['TITLE']);
  final id = fmt.s(idea['ID']);
  if (title.isEmpty || id.isEmpty || id == 'QUEUED') {
    return const PromoteResult(PromoteOutcome.failed, error: 'This idea has not synced yet. Try again once it has.');
  }
  final made = await services.mutations.addTask(title: title, status: 'backlog', tag: 'idea');
  if (!made.ok) return PromoteResult(PromoteOutcome.failed, error: made.error);
  var moved = false;
  if (stages.contains('acted')) {
    final res = await services.mutations.updateIdea(id, {'stage': 'acted'});
    moved = res.ok;
  }
  return PromoteResult(made.queued ? PromoteOutcome.queued : PromoteOutcome.done, stageMoved: moved);
}
/// BI26092651: the Codex fields on a journal entry or an idea: who can see it, which practices it belongs to, and its
/// Codex id once it has one. The id is minted by the server the first time the entry leaves private and never changes,
/// so it is shown, never edited. [onSave] sends the change and says whether it was accepted (or queued); a refusal
/// puts the control back where it was.
const codexVisibilities = ['private', 'unlisted', 'public'];

String codexVisibilityOf(Object? v) {
  final s = fmt.s(v).trim().toLowerCase();
  return codexVisibilities.contains(s) ? s : 'private';
}

/// '-' is how an empty cell arrives; it reads as nothing.
String codexCell(Object? v) {
  final s = fmt.s(v).trim();
  return s == '-' ? '' : s;
}

class CodexControls extends StatefulWidget {
  const CodexControls({super.key, required this.row, required this.onSave});

  final Map<String, dynamic> row;
  final Future<bool> Function(Map<String, dynamic> fields) onSave;

  @override
  State<CodexControls> createState() => _CodexControlsState();
}

class _CodexControlsState extends State<CodexControls> {
  late String _visibility = codexVisibilityOf(widget.row['VISIBILITY']);
  late final TextEditingController _practices = TextEditingController(text: codexCell(widget.row['PRACTICES']));
  bool _busy = false;

  @override
  void dispose() {
    _practices.dispose();
    super.dispose();
  }

  Future<void> _setVisibility(String next) async {
    if (_busy || next == _visibility) return;
    final before = _visibility;
    setState(() {
      _visibility = next;
      _busy = true;
    });
    final ok = await widget.onSave({'visibility': next});
    if (!mounted) return;
    setState(() {
      if (!ok) _visibility = before;
      _busy = false;
    });
  }

  Future<void> _savePractices() async {
    if (_busy) return;
    setState(() => _busy = true);
    await widget.onSave({'practices': _practices.text.trim()});
    if (!mounted) return;
    setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final codexId = codexCell(widget.row['CODEX_ID']);
    final queued = fmt.s(widget.row['ID']) == 'QUEUED';
    if (queued) {
      return Text('Visibility and practices can be set once this has synced.', style: T.small.copyWith(color: C.text3));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('VISIBILITY', style: T.label.copyWith(letterSpacing: 0.6)),
        const SizedBox(height: 8),
        Wrap(
          key: const ValueKey('codex-visibility'),
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final v in codexVisibilities)
              Pill(v, selected: v == _visibility, onTap: () => _setVisibility(v)),
          ],
        ),
        const SizedBox(height: 12),
        Field(label: 'Practices', controller: _practices, hint: 'comma,separated'),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            key: const ValueKey('codex-save-practices'),
            onPressed: _busy ? null : _savePractices,
            child: const Text('Save practices'),
          ),
        ),
        if (codexId.isNotEmpty) KvRow('Codex id', codexId, mono: true),
      ],
    );
  }
}

/// BI26120102 (Sconl, 30 Nov 2026: "if I should open my notes journals and ideas space, I should be able to find all
/// these notes, the only variation should be the source or the anchor"). The journal and every study note, side by side.
class JournalAndNotes extends StatefulWidget {
  const JournalAndNotes({super.key});

  @override
  State<JournalAndNotes> createState() => _JournalAndNotesState();
}

class _JournalAndNotesState extends State<JournalAndNotes> {
  bool _notes = false;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: Wrap(spacing: 6, children: [
            Pill('Journal', key: const Key('codex-journal'), selected: !_notes, onTap: () => setState(() => _notes = false)),
            Pill('Study notes', key: const Key('codex-study-notes'), selected: _notes, onTap: () => setState(() => _notes = true)),
          ]),
        ),
        Expanded(child: _notes ? const StudyNotesView() : const JournalView()),
      ]);
}

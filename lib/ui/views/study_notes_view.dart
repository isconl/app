import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, HapticFeedback;

import '../../app_scope.dart';
import '../../data/lesson_notes.dart';
import '../../data/note_entries.dart' show readableNoteText;
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../shell.dart' show SecondaryScreen;
import '../widgets/common.dart';
import '../widgets/lesson_notes_editor.dart';
import 'package:isconl/ui/widgets/centered_card.dart';

/// Opens the notes list as its own screen.
void openStudyNotes(BuildContext context) {
  Navigator.of(context).push(MaterialPageRoute(
    builder: (_) =>
        const SecondaryScreen(title: 'Study notes', child: StudyNotesView()),
  ));
}

/// Every study note in one place (BI26111402): what is on this phone, whether
/// the server has it, and notes written elsewhere. From here a note can be
/// edited, copied or sent to the inbox, where the agent picks ideas up as
/// work; and all of them can be copied or sent at once as one markdown file.
class StudyNotesView extends StatefulWidget {
  const StudyNotesView({super.key});

  @override
  State<StudyNotesView> createState() => _StudyNotesViewState();
}

class _ServerNote {
  _ServerNote(this.course, this.courseTitle, this.file, this.title,
      this.preview, this.updatedAt);
  final String course, courseTitle, file, title, preview, updatedAt;
}

class _StudyNotesViewState extends State<StudyNotesView> {
  List<LessonNote> _local = [];
  List<_ServerNote> _elsewhere = [];
  final Map<String, String> _titles = {};
  bool _loaded = false;
  bool _busy = false;
  String? _expanded;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final services = AppScope.of(context);
    final local = await services.lessonNotes.allNotes();
    final elsewhere = <_ServerNote>[];
    try {
      final res = await services.api.getJson('/api/learning/notes/all');
      final keys = {for (final n in local) '${n.course}/${n.file}'};
      for (final n in fmt.lm(fmt.m(res)['notes'])) {
        final key = '${fmt.s(n['course'])}/${fmt.s(n['file'])}';
        _titles[key] = fmt.s(n['title']);
        if (!keys.contains(key)) {
          elsewhere.add(_ServerNote(
              fmt.s(n['course']),
              fmt.s(n['courseTitle']),
              fmt.s(n['file']),
              fmt.s(n['title']),
              fmt.s(n['preview']),
              fmt.s(n['updatedAt'])));
        }
      }
    } catch (_) {
      // Offline: the phone's own notes still show.
    }
    if (!mounted) return;
    setState(() {
      _local = local;
      _elsewhere = elsewhere;
      _loaded = true;
    });
  }

  Future<void> _syncNow() async {
    setState(() => _busy = true);
    final services = AppScope.of(context);
    final sent = await services.lessonNotes.pushAll();
    await _load();
    if (!mounted) return;
    setState(() => _busy = false);
    final left = services.lessonNotes.waiting;
    toast(
        context,
        left == 0
            ? (sent == 0 ? 'Everything is synced' : 'Sent $sent')
            : 'Sent $sent, $left still waiting for the server',
        error: left > 0);
  }

  Future<void> _copyAll() async {
    final md = await AppScope.of(context).lessonNotes.exportMarkdown();
    await Clipboard.setData(ClipboardData(text: md));
    if (mounted) toast(context, 'All notes copied as markdown');
  }

  Future<void> _toInbox(String title, String body) async {
    HapticFeedback.selectionClick();
    final res = await AppScope.of(context)
        .mutations
        .addInbox(body: body, title: title, sender: 'study-notes');
    if (!mounted) return;
    toast(
        context,
        !res.ok
            ? res.error!
            : res.queued
                ? 'Queued for the inbox'
                : 'In the inbox',
        error: !res.ok);
  }

  Future<void> _sendAll() async {
    final md = await AppScope.of(context).lessonNotes.exportMarkdown();
    final day = DateTime.now().toIso8601String().substring(0, 10);
    await _toInbox('Study notes, $day', md);
  }

  Future<void> _edit(String course, String file, String? title) async {
    await showCenteredCard(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Sz.rXl)),
        side: BorderSide(color: C.border),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
            child: LessonNotes(
                course: course, file: file, title: title, inSheet: true),
          ),
        ),
      ),
    );
    await _load();
  }

  String _ago(DateTime? t) {
    if (t == null) return '';
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    if (d.inDays < 7) return '${d.inDays} d ago';
    return t.toIso8601String().substring(0, 10);
  }

  // BI26112908: the view was clunky (a boxed summary, two big buttons, a pill on every note, outlined buttons on
  // open). Now: one quiet header line with icon actions, a search, notes grouped by course, and light cards with a
  // sync dot and small icon actions.
  String _query = '';

  static String _courseLabel(String slug) {
    final words = slug.split(RegExp(r'[-_]+')).where((w) => w.isNotEmpty).toList();
    return words.map((w) => w[0].toUpperCase() + w.substring(1)).join(' ');
  }

  Widget _dot(bool synced) => Tooltip(
        message: synced ? 'Synced' : 'On this phone, waiting to sync',
        child: Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: synced ? C.green : C.amber, shape: BoxShape.circle),
        ),
      );

  Widget _act(IconData icon, String tip, VoidCallback? onTap, {Key? key}) => IconButton(
        key: key,
        tooltip: tip,
        onPressed: onTap,
        visualDensity: VisualDensity.compact,
        icon: Icon(icon, size: 18, color: onTap == null ? C.text3 : C.text2),
      );

  bool _matches(String title, String text, String course) {
    if (_query.isEmpty) return true;
    final q = _query.toLowerCase();
    return title.toLowerCase().contains(q) || text.toLowerCase().contains(q) || course.toLowerCase().contains(q);
  }

  Widget _card(LessonNote n) {
    final key = '${n.course}/${n.file}';
    final open = _expanded == key;
    final title = (_titles[key] ?? '').isNotEmpty ? _titles[key]! : n.displayTitle;
    final text = readableNoteText(n.text).trim();
    return Padding(
      key: Key('note-$key'),
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: open ? C.surface : C.panel,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() => _expanded = open ? null : key),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: open ? C.borderMid : C.border),
            ),
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(title,
                      style: T.body2.copyWith(color: C.text, fontWeight: FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
                const SizedBox(width: 8),
                Text(_ago(n.updatedAt), style: T.tiny.copyWith(color: C.text3)),
                const SizedBox(width: 8),
                _dot(n.sync == NoteSync.synced),
                const SizedBox(width: 6),
              ]),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Text(text.isEmpty ? 'Empty note' : text,
                    maxLines: open ? null : 2,
                    overflow: open ? null : TextOverflow.ellipsis,
                    style: T.body2.copyWith(color: text.isEmpty ? C.text3 : C.text2, height: 1.5)),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 160),
                child: open
                    ? Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                          _act(Icons.edit_rounded, 'Edit', () => _edit(n.course, n.file, title)),
                          _act(Icons.move_to_inbox_rounded, 'To inbox',
                              () => _toInbox('Study note: $title', '$text\n\n(${n.course}/${n.file})')),
                          _act(Icons.copy_rounded, 'Copy', () async {
                            await Clipboard.setData(ClipboardData(text: text));
                            if (mounted) toast(context, 'Note copied');
                          }),
                        ]),
                      )
                    : const SizedBox(width: double.infinity),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _group(String label, int count) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 14, 2, 8),
        child: Row(children: [
          Expanded(
            child: Text(label.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: T.label.copyWith(color: C.text3, letterSpacing: 0.8)),
          ),
          Text('$count', style: T.tiny.copyWith(color: C.text3)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).lessonNotes;
    if (!_loaded) return const Center(child: MiniSpinner(size: 20));
    final shown = [
      for (final n in _local)
        if (_matches(_titles['${n.course}/${n.file}'] ?? n.displayTitle, readableNoteText(n.text), n.course)) n
    ];
    final byCourse = <String, List<LessonNote>>{};
    for (final n in shown) {
      byCourse.putIfAbsent(n.course, () => []).add(n);
    }
    final elsewhere = [for (final e in _elsewhere) if (_matches(e.title, e.preview, e.courseTitle)) e];
    return RefreshIndicator(
      onRefresh: _syncNow,
      color: C.green,
      backgroundColor: C.surface,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          ListenableBuilder(
            listenable: repo,
            builder: (context, _) => Row(children: [
              _dot(repo.waiting == 0),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  key: const Key('notes-summary'),
                  '${_local.length} ${_local.length == 1 ? 'note' : 'notes'} on this phone'
                  '${repo.waiting == 0 ? ', all synced' : ', ${repo.waiting} waiting to sync'}',
                  style: T.small.copyWith(color: C.text2),
                ),
              ),
              if (_busy)
                const Padding(padding: EdgeInsets.all(10), child: MiniSpinner())
              else
                _act(Icons.sync_rounded, 'Sync now', _syncNow),
              _act(Icons.copy_all_rounded, 'Copy all as markdown', _local.isEmpty ? null : _copyAll),
              _act(Icons.move_to_inbox_rounded, 'All to inbox', _local.isEmpty ? null : _sendAll,
                  key: const Key('notes-send-all')),
            ]),
          ),
          if (_local.length + _elsewhere.length > 3)
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 2),
              child: TextField(
                key: const Key('notes-search'),
                onChanged: (v) => setState(() => _query = v.trim()),
                style: T.body2,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Search notes',
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  filled: true,
                  fillColor: C.panel,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: C.border)),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: C.border)),
                ),
              ),
            ),
          if (_local.isEmpty && _elsewhere.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 24),
              child: EmptyState(
                'No notes yet',
                'Open a module and tap the note button. Notes save as you type.',
                icon: Icons.edit_note_rounded,
              ),
            ),
          if (_query.isNotEmpty && shown.isEmpty && elsewhere.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 20),
              child: Text('No note matches "$_query".', style: T.body2.copyWith(color: C.text3)),
            ),
          for (final e in byCourse.entries) ...[
            _group(_courseLabel(e.key), e.value.length),
            for (final n in e.value) _card(n),
          ],
          if (elsewhere.isNotEmpty) ...[
            _group('Written elsewhere', elsewhere.length),
            for (final s in elsewhere)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: C.panel,
                  borderRadius: BorderRadius.circular(14),
                  child: ListTile(
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14), side: const BorderSide(color: C.border)),
                    title: Text(s.title.isEmpty ? s.file : s.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: T.body2.copyWith(color: C.text, fontWeight: FontWeight.w600)),
                    subtitle: Text('${s.courseTitle} · ${s.preview}',
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text3)),
                    trailing: const Icon(Icons.chevron_right_rounded, color: C.text3),
                    onTap: () => _edit(s.course, s.file, s.title),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../data/lesson_notes.dart';
import '../../data/note_entries.dart';
import '../../theme.dart';
import 'note_card.dart' show showNoteCard;
import 'reader.dart';

/// The end of a module (BI26120903, Sconl 9 Dec 2026): "instead of inviting for more notes to be taken, it should
/// show all notes taken within, or relating to that particular module... designed and rendered well, at the bottom/end
/// of each module".
///
/// Every note written in this module, oldest first, each as a card: when it was written, the paragraph it hangs on
/// and the line it quotes, then the note itself. Tapping a card opens it in the note card, on that page. New notes are
/// still taken with the pen on any paragraph; the small "Add" here opens a whole-module note for anything that is
/// about the module as a whole.
class ModuleNotesSection extends StatefulWidget {
  const ModuleNotesSection({
    super.key,
    required this.course,
    required this.file,
    this.title,
    this.repository,
  });

  final String course;
  final String file;
  final String? title;
  final LessonNotesRepository? repository;

  @override
  State<ModuleNotesSection> createState() => _ModuleNotesSectionState();
}

class _ModuleNotesSectionState extends State<ModuleNotesSection> {
  List<NoteEntry> _entries = const [];
  bool _loaded = false;
  LessonNotesRepository? _repo;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repo = widget.repository ?? AppScope.of(context).lessonNotes;
    if (!identical(repo, _repo)) {
      _repo?.removeListener(_load);
      _repo = repo..addListener(_load);
      _load();
    }
  }

  @override
  void dispose() {
    _repo?.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final repo = _repo;
    if (repo == null) return;
    try {
      final note = await repo.getNote(course: widget.course, file: widget.file);
      if (!mounted) return;
      final all = parseNoteEntries(note?.text ?? '').where((e) => e.text.trim().isNotEmpty).toList();
      setState(() {
        _entries = all;
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  Future<void> _open({NoteEntry? entry}) async {
    await showNoteCard(
      context,
      course: widget.course,
      file: widget.file,
      title: widget.title,
      anchor: entry?.anchor,
      quote: entry?.quote ?? '',
      entryId: entry?.id,
      repository: widget.repository,
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final n = _entries.length;
    return ReadingSection(
      key: const Key('module-notes'),
      label: n == 0 ? 'Your notes' : 'Your notes on this module · $n',
      trailing: TextButton.icon(
        key: const Key('module-notes-add'),
        onPressed: () => _open(),
        icon: const Icon(Icons.edit_note_rounded, size: 18),
        label: const Text('Add'),
        style: TextButton.styleFrom(foregroundColor: C.green, visualDensity: VisualDensity.compact),
      ),
      child: !_loaded
          ? const SizedBox(height: 24)
          : n == 0
              ? Text(
                  'No notes on this module yet. The notes you take on any paragraph gather here.',
                  key: const Key('module-notes-empty'),
                  style: T.body2.copyWith(color: C.text3, height: 1.6),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [for (final e in _entries) _card(e)],
                ),
    );
  }

  Widget _card(NoteEntry e) {
    final meta = [
      if (e.created != null) noteTime(e.created!),
      if (e.anchor != null) 'Paragraph ${(e.anchor! + 1).toString().padLeft(2, '0')}' else 'Whole module',
      if (e.edited != null) 'edited',
    ].join(' · ');
    return Padding(
      key: Key('module-note-${e.id}'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: C.surface,
        borderRadius: BorderRadius.circular(Sz.rMd),
        child: InkWell(
          borderRadius: BorderRadius.circular(Sz.rMd),
          onTap: () => _open(entry: e),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Sz.rMd),
              border: const Border(left: BorderSide(color: C.greenDim, width: 3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const Icon(Icons.sticky_note_2_outlined, size: 14, color: C.text3),
                  const SizedBox(width: 6),
                  Expanded(child: Text(meta, style: T.tiny.copyWith(color: C.text3))),
                  const Icon(Icons.chevron_right_rounded, size: 16, color: C.text3),
                ]),
                if (e.quote.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    '"${e.quote}"',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: T.small.copyWith(color: C.text2, fontStyle: FontStyle.italic, height: 1.5),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  _plain(e.text),
                  style: T.body2.copyWith(color: C.text, height: 1.6),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The note as reading text: markdown marks dropped, lines kept.
  static String _plain(String md) => md
      .replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
      .replaceAll(RegExp(r'\*\*|__|==|~~'), '')
      .replaceAll(RegExp(r'^\s*[-*]\s+', multiLine: true), '• ')
      .trim();
}

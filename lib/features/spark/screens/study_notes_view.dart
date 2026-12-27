import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, HapticFeedback;

import '../../../app_scope.dart';
import '../../../data/lesson_notes.dart';
import '../../../data/note_entries.dart' show parseNoteEntries, NoteEntry, noteLongStamp, noteWordCount;
import '../../../util/equicycle.dart' show EquicycleYears;
import '../../../util/note_groups.dart';
import '../../../ui/note_spot.dart';
import '../../../ui/widgets/privacy_veil.dart';
import '../../../ui/widgets/note_attachments_strip.dart';
import '../../../ui/widgets/note_card.dart' show showNoteCard;
import '../../../ui/widgets/rich_note_controller.dart' show richNoteSpan;
import '../../../theme.dart';
import '../../../util/fmt.dart' as fmt;
import '../../../ui/shell.dart' show SecondaryScreen;
import '../../../ui/widgets/common.dart';
import 'learning.dart' show LessonScreen;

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

/// 5 Dec 2026: one page of a note (a note file holds many), with where it was taken.
class _Page {
  _Page(this.note, this.entry, this.spot);
  final LessonNote note;
  final NoteEntry entry;
  final NoteSpot spot;
  DateTime? get at => entry.edited ?? entry.created ?? note.updatedAt;
}

class _StudyNotesViewState extends State<StudyNotesView> {
  String _space = 'All';
  List<LessonNote> _local = [];
  List<_ServerNote> _elsewhere = [];
  final Map<String, String> _titles = {};
  bool _loaded = false;
  bool _busy = false;
  String? _expanded;

  /// BI26121103: folders (week, cycle, year) Sconl has opened; days are always open.
  final Set<String> _openFolders = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final services = AppScope.of(context);
    // The cycle folders need the Equicycle tables; a cold start straight into notes loads them here.
    EquicycleYears.instance.ensureLoaded(services.api, services.db).then((_) {
      if (mounted) setState(() {});
    });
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
    final spot = course == 'app-notes'
        ? NoteSpot(space: (title ?? '').split(':').first.trim().isEmpty ? 'iSconl' : (title ?? '').split(':').first.trim(),
            title: (title ?? '').contains(':') ? title!.substring(title.indexOf(':') + 1).trim() : '')
        : NoteSpot(space: 'iSpark', title: title ?? '', course: course, file: file);
    await showNoteCard(context, spot: spot);
    await _load();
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

  /// The place a page belongs to, for its heading and for opening it again.
  NoteSpot _spotOf(LessonNote n, NoteEntry e) {
    if (n.course == 'app-notes') {
      final head = (n.title ?? '').trim();
      final i = head.indexOf(':');
      final space = i > 0 ? head.substring(0, i).trim() : (head.isEmpty ? _courseLabel(n.file.replaceAll('.md', '')) : head);
      final title = i > 0 ? head.substring(i + 1).trim() : '';
      return NoteSpot(space: space, title: title, where: e.where);
    }
    final key = '${n.course}/${n.file}';
    final title = (_titles[key] ?? '').isNotEmpty ? _titles[key]! : n.displayTitle;
    return NoteSpot(space: 'iSpark', title: title, course: n.course, file: n.file, anchor: e.anchor, quote: e.quote);
  }

  List<_Page> _pages() {
    final out = <_Page>[];
    for (final n in _local) {
      for (final e in parseNoteEntries(n.text)) {
        if (e.text.trim().isEmpty) continue;
        out.add(_Page(n, e, _spotOf(n, e)));
      }
    }
    out.sort((a, b) => (b.at ?? DateTime(2000)).compareTo(a.at ?? DateTime(2000)));
    return out;
  }

  Future<void> _openPage(_Page p) async {
    await showNoteCard(context, spot: p.spot, entryId: p.entry.id == 'legacy' ? null : p.entry.id);
    await _load();
  }

  Future<void> _openModule(_Page p) => Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => LessonScreen(course: p.spot.course!, file: p.spot.file!, title: p.spot.title, status: 'learning', initialParagraph: p.spot.anchor),
        ),
      );

  /// BI26122540: a padlocked page in the list: the padlock and its date, nothing else. A tap asks for the fingerprint.
  Widget _lockedCard(_Page p, String key) => Padding(
        key: Key('note-$key'),
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: C.panel,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => _openPage(p),
            child: Container(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: C.border)),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Row(children: [
                const Icon(Icons.lock_rounded, size: 16, color: C.amber),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(p.entry.created == null ? 'Private note' : noteLongStamp(p.entry.created!),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: T.body2.copyWith(color: C.text2)),
                ),
              ]),
            ),
          ),
        ),
      );

  Widget _pageCard(_Page p) {
    final key = '${p.note.course}/${p.note.file}#${p.entry.id}';
    if (p.entry.locked) return _lockedCard(p, key);
    final open = _expanded == key;
    final words = noteWordCount(p.entry.text);
    final stamp = [if (p.entry.created != null) noteLongStamp(p.entry.created!), p.spot.place].join(' · ');
    return Padding(
      key: Key('note-$key'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: open ? C.surface : C.panel,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => setState(() => _expanded = open ? null : key),
          onLongPress: () => _openPage(p),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: open ? C.borderMid : C.border),
            ),
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(p.spot.heading,
                      style: T.body2.copyWith(color: C.text, fontWeight: FontWeight.w700, fontSize: 14),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
                const SizedBox(width: 8),
                _dot(p.note.sync == NoteSync.synced),
                const SizedBox(width: 6),
              ]),
              const SizedBox(height: 2),
              Text('$stamp · $words ${words == 1 ? 'word' : 'words'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.tiny.copyWith(color: C.text3, letterSpacing: 0.3, fontFeatures: const [FontFeature.tabularFigures()])),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(right: 6),
                // BI26121503: the note's words veil, its heading and time stay readable.
                child: VeilValue(child: Text.rich(
                  richNoteSpan(p.entry.text.trim(), T.body2.copyWith(color: C.text2, height: 1.55)),
                  maxLines: open ? null : 3,
                  overflow: open ? null : TextOverflow.ellipsis,
                )),
              ),
              // BI26121516: the page's photos and files, as thumbnails and file cards.
              if (p.entry.attachments.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: VeilValue(child: NoteAttachmentStrip(paths: p.entry.attachments, size: open ? 96 : 56)),
                ),
              AnimatedSize(
                duration: const Duration(milliseconds: 160),
                child: open
                    ? Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                          // BI26120102: back to the paragraph the note was taken on.
                          if (p.spot.isModule)
                            _act(Icons.menu_book_rounded, 'Open the module there', () => _openModule(p), key: Key('note-module-$key')),
                          _act(Icons.edit_rounded, 'Open in the note card', () => _openPage(p), key: Key('note-open-$key')),
                          _act(Icons.move_to_inbox_rounded, 'To inbox',
                              () => _toInbox('Note: ${p.spot.heading}', '${p.entry.text.trim()}\n\n($stamp)')),
                          _act(Icons.copy_rounded, 'Copy', () async {
                            await Clipboard.setData(ClipboardData(text: p.entry.text.trim()));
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

  Widget _spaceChips(List<String> spaces, Map<String, int> counts) => SizedBox(
        height: 40,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final sp in ['All', ...spaces])
              Padding(
                padding: const EdgeInsets.only(right: 6, top: 4, bottom: 4),
                child: ChoiceChip(
                  key: Key('notes-space-$sp'),
                  label: Text(sp == 'All' ? 'All · ${counts.values.fold(0, (a, b) => a + b)}' : '$sp · ${counts[sp]}'),
                  selected: _space == sp,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _space = sp),
                ),
              ),
          ],
        ),
      );

  /// BI26121103: a folder of older notes (a week, a cycle, a year): label, span and count, and a chevron that turns.
  Widget _folder(NoteGroup<_Page> g) {
    final open = _openFolders.contains(g.key);
    final icon = switch (g.fold) {
      NoteFold.week => Icons.view_week_rounded,
      NoteFold.cycle => Icons.autorenew_rounded,
      _ => Icons.folder_rounded,
    };
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 6),
      child: Material(
        color: C.panel,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: Key('notes-folder-${g.key}'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() => open ? _openFolders.remove(g.key) : _openFolders.add(g.key)),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: open ? C.borderMid : C.border),
            ),
            child: Row(children: [
              Icon(icon, size: 18, color: C.text3),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(g.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.body2.copyWith(color: C.text, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(g.range, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text3)),
                ]),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(10)),
                child: Text('${g.items.length}', style: T.tiny.copyWith(color: C.text2)),
              ),
              const SizedBox(width: 4),
              AnimatedRotation(
                turns: open ? 0.25 : 0,
                duration: const Duration(milliseconds: 160),
                child: const Icon(Icons.chevron_right_rounded, color: C.text3),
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
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: T.small.copyWith(color: C.text2, fontWeight: FontWeight.w700)),
          ),
          Text('$count', style: T.tiny.copyWith(color: C.text3)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).lessonNotes;
    if (!_loaded) return const Center(child: MiniSpinner(size: 20));
    final all = _pages();
    final counts = <String, int>{};
    for (final p in all) {
      counts[p.spot.space] = (counts[p.spot.space] ?? 0) + 1;
    }
    final spaces = counts.keys.toList()..sort();
    final shown = [
      for (final p in all)
        if ((_space == 'All' || p.spot.space == _space) && !(p.entry.locked && _query.isNotEmpty) && _matches(p.spot.heading, p.entry.text, p.spot.place)) p
    ];
    // BI26121103: the last seven days day by day, open; older notes folded by week, Equicycle cycle and year.
    final groups = groupNotes<_Page>(shown, (p) => p.at, now: DateTime.now(), years: EquicycleYears.instance.years);
    // A search opens every folder that holds a match, so a hit is never hidden.
    final searching = _query.isNotEmpty;
    final elsewhere = [for (final e in _elsewhere) if (_matches(e.title, e.preview, e.courseTitle)) e];
    // BI26121327: his notes are private; they show only while the logo has been held.
    return Veiled(child: RefreshIndicator(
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
                  '${all.length} ${all.length == 1 ? 'note' : 'notes'}'
                  '${repo.waiting == 0 ? ', all synced' : ', ${repo.waiting} sending by itself when online'}',
                  style: T.small.copyWith(color: C.text2),
                ),
              ),
              if (_busy) const Padding(padding: EdgeInsets.all(10), child: MiniSpinner()),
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
                'Tap the logo button, then the pen, on any view. Notes save as you type and sync by themselves.',
                icon: Icons.edit_note_rounded,
              ),
            ),
          if (_query.isNotEmpty && shown.isEmpty && elsewhere.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 20),
              child: Text('No note matches "$_query".', style: T.body2.copyWith(color: C.text3)),
            ),
          if (spaces.length > 1) _spaceChips(spaces, counts),
          for (final g in groups)
            if (g.startsOpen) ...[
              _group(g.label, g.items.length),
              for (final p in g.items) _pageCard(p),
            ] else ...[
              _folder(g),
              if (searching || _openFolders.contains(g.key))
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Column(children: [for (final p in g.items) _pageCard(p)]),
                ),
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
                    subtitle: VeilText('${s.courseTitle} · ${s.preview}',
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text3)),
                    trailing: const Icon(Icons.chevron_right_rounded, color: C.text3),
                    onTap: () => _edit(s.course, s.file, s.title),
                  ),
                ),
              ),
          ],
        ],
      ),
    ));
  }
}

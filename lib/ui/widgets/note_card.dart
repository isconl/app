import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback, SystemChannels;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'dart:io' show File;

import '../../app_scope.dart';
import '../../data/lesson_notes.dart';
import '../../data/mutations.dart' show MutationResult;
import '../../data/note_entries.dart';
import '../../data/note_time.dart';
import '../../data/private_notes.dart';
import '../../services/note_attachments.dart';
import '../../services/here.dart' show NoteLocation;
import '../../theme.dart';
import '../note_spot.dart';
import '../views/study_notes_view.dart';
import 'centered_card.dart';
import 'note_attachments_strip.dart';
import 'rich_note_controller.dart';

/// The note card (BI26112301, rebuilt 5 Dec 2026 from Sconl's note on taking notes from anywhere).
///
///  * opened from the pen on the logo button, on any view, or from a module; it knows where it was opened from
///    ([NoteSpot]) and says so on top: "iSpark: Layers By Permanence", and under it "20261205 · 19:40 · Paragraph 02";
///  * a row of formatting controls (bold, italic, heading, subheading, bullets, highlight) and the word count, live;
///  * one page at a time: Add turns to a fresh page, and the arrows page back through the notes taken in this place;
///  * a pause in typing saves on the phone, a few seconds later it goes to the server, and closing the card loses
///    nothing. The note stays plain markdown, so the web console and the study-notes pull read it as before.
Future<void> showNoteCard(
  BuildContext context, {
  String? course,
  String? file,
  String? title,
  int? anchor,
  String quote = '',
  NoteSpot? spot,
  String? entryId,
  LessonNotesRepository? repository,
}) {
  HapticFeedback.selectionClick();
  final s =
      spot ?? NoteSpot(space: 'iSpark', title: title ?? '', course: course, file: file, anchor: anchor, quote: quote);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close notes',
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (ctx, _, _) => NoteCard(spot: s, entryId: entryId, repository: repository),
    transitionBuilder: (ctx, a, _, child) => FadeTransition(
      opacity: a,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.04),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ),
  );
}

enum NoteCardState { loading, idle, typing, savedLocal, sending, synced, waiting, refused }

class NoteCard extends StatefulWidget {
  NoteCard({
    super.key,
    NoteSpot? spot,
    String? course,
    String? file,
    String? title,
    int? anchor,
    String quote = '',
    this.repository,
    this.now,
    this.entryId,
    this.privateNotes,
  }) : spot =
           spot ??
           NoteSpot(space: 'iSpark', title: title ?? '', course: course, file: file, anchor: anchor, quote: quote);

  final NoteSpot spot;
  final LessonNotesRepository? repository;

  /// For tests; the app's own ([PrivateNotes.instance]) otherwise.
  final PrivateNotes? privateNotes;

  /// Open on this page (from the notes list) instead of the newest one in the place.
  final String? entryId;

  /// For tests: the clock.
  final DateTime Function()? now;

  @override
  State<NoteCard> createState() => _NoteCardState();
}

class _NoteCardState extends State<NoteCard> with WidgetsBindingObserver {
  static const _localDelay = Duration(milliseconds: 700);
  static const _sendDelay = Duration(seconds: 4);

  final _controller = RichNoteController();
  final _focus = FocusNode();

  /// BI26121327: the one text field keeps its state across page turns (the page wrapper is re-keyed for the slide),
  /// so it never detaches from its focus node and the keyboard never drops between "+" and the first letter.
  final _fieldKey = GlobalKey(debugLabel: 'note-field');
  List<NoteEntry> _entries = [];
  final Set<String> _savedBefore = {};
  late NoteSpot _spot = widget.spot;
  String? _currentId;

  /// BI26122351: tags picked before the page has words; they go onto the entry the moment it exists.
  List<String> _pendingTags = const [];
  /// BI26122540: the padlock. The entry of a locked page never holds its words; they are here, only while the page is open
  /// after his fingerprint, and go as soon as he turns the page, closes the card or leaves the app.
  PrivateNote? _secret;
  bool _secretDirty = false;
  bool _pendingLock = false;
  bool _asking = false;
  String? _lockError;
  PrivateNotes? get _private => widget.privateNotes ?? PrivateNotes.instance;

  bool get _onLocked => _current?.locked ?? false;

  /// A locked page still closed: the field and the tools give way to the padlock.
  bool get _shut => _onLocked && _secret?.id != _currentId;

  /// Whether the page's words must stay off screenshots and recent apps.
  void _guardScreen() => unawaited(_private?.hideScreen(_pendingLock || (_onLocked && !_shut)) ?? Future<void>.value());

  String _wordsOf(NoteEntry? e) => e == null ? '' : (e.locked ? (_secret?.id == e.id ? _secret!.text : '') : e.text);

  String _savedText = '';
  String _lastText = '';
  NoteCardState _state = NoteCardState.loading;
  String? _error;
  Timer? _localTimer, _sendTimer;
  LessonNotesRepository? _repoRef;

  /// Bumped on every page turn, so the page switcher animates.
  int _pageKey = 0;
  bool _forward = true;

  String get _course => _spot.storeCourse;
  String get _file => _spot.storeFile;
  String? get _title => _spot.isModule ? _spot.title : _spot.heading;

  DateTime _now() => (widget.now ?? DateTime.now)();
  LessonNotesRepository _repo() => _repoRef ??= widget.repository ?? AppScope.of(context).lessonNotes;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // BI26120611: a precise fix for the note's metadata, read in the background while the card is open.
    unawaited(NoteLocation.instance.refresh());
    _controller.addListener(_onChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _repo();
  }

  /// He left the app: whatever private page is open is kept and shut. (Asking for the phone's PIN also leaves the app for a
  /// moment, but then the page is still shut.)
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.paused && state != AppLifecycleState.hidden) return;
    if (_secret == null && !_pendingLock) return;
    _localTimer?.cancel();
    _sendTimer?.cancel();
    _applyField();
    unawaited(_persist(send: true).catchError((_) => MutationResult.queued()));
    if (_onLocked) setState(_shutSecret);
  }

  void _shutSecret() {
    _secret = null;
    _secretDirty = false;
    _lockError = null;
    if (_onLocked) {
      _setField('');
      _focus.unfocus();
    }
    _guardScreen();
  }

  /// Everything unsaved, words first: a private page is kept (and read back) before the module's text, which only carries
  /// its stub, is written over what was there.
  /// One at a time: a second save must not write the stub while the first is still finding out whether the words are safe.
  Future<void> _saving = Future.value();
  String? _keptId;
  int _keptAt = 0;

  Future<MutationResult> _persist({bool send = false}) {
    final repo = _repo(), private = _private, secret = _secretDirty ? _secret : null;
    final text = serializeNoteEntries(_entries), course = _course, file = _file, anchor = _spot.anchor, title = _title;
    final run = _saving.then((_) async {
      if (secret != null && private != null && !(_keptId == secret.id && _keptAt == secret.at)) {
        try {
          await private.save(secret);
        } catch (_) {
          if (mounted) setState(() => _lockError = 'This phone could not keep the private note. Keep this page open and try the sync button.');
          rethrow;
        }
        _keptId = secret.id;
        _keptAt = secret.at;
        if (_secret?.id == secret.id && _secret?.at == secret.at) _secretDirty = false;
        if (send) unawaited(private.pushAll());
      }
      if (send) return repo.saveNote(course: course, file: file, text: text, anchor: anchor, title: title);
      await repo.saveDraft(course: course, file: file, text: text, anchor: anchor, title: title);
      return MutationResult.queued();
    });
    _saving = run.then((_) {}, onError: (_) {});
    return run;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _localTimer?.cancel();
    _sendTimer?.cancel();
    final repo = _repoRef;
    if (repo != null && _state != NoteCardState.loading) {
      _applyField();
      final text = serializeNoteEntries(_entries);
      if (text != _savedText || _secretDirty) {
        unawaited(_persist(send: true).catchError((_) => MutationResult.queued()));
      } else if (_state == NoteCardState.savedLocal) {
        unawaited(repo.pushOne(course: _course, file: _file).catchError((_) => MutationResult.queued()));
      }
    }
    if (_secret != null || _pendingLock) unawaited(_private?.hideScreen(false) ?? Future<void>.value());
    NoteTime.instance.pause();
    _controller.removeListener(_onChanged);
    _controller.dispose();
    _refocus?.cancel();
    _focus.dispose();
    super.dispose();
  }

  /// BI26121405 (Sconl, 14 Dec 2026: opening the note card "takes about a second"): the card opens on the phone's
  /// copy, with the field focused and the keyboard up at once; the server's copy is read after, in the background, and
  /// taken in only if nothing has been typed yet.
  Future<void> _load() async {
    LessonNote? note;
    try {
      note = await _repo().getLocalNote(course: _course, file: _file);
    } catch (_) {
      note = null; // no phone copy to read: the server's follows below
    }
    if (!mounted) return;
    _show(note?.text ?? '');
    unawaited(_refreshFromServer());
  }

  Future<void> _refreshFromServer() async {
    try {
      final note = await _repo().getNote(course: _course, file: _file);
      if (!mounted) return;
      final text = note?.text ?? '';
      // Typing has started, or nothing changed: the phone's copy stands, the next save carries it.
      if (text == _savedText || _state == NoteCardState.typing || _state == NoteCardState.savedLocal) return;
      if (_controller.text != _wordsOf(_current)) return;
      _show(text, focus: false);
    } catch (_) {}
  }

  void _show(String saved, {bool focus = true}) {
    {
      _savedText = saved;
      _entries = parseNoteEntries(_savedText);
      _savedBefore.addAll(_entries.map((e) => e.id));
      final asked = _entries.where((e) => e.id == widget.entryId).toList();
      if (asked.isNotEmpty) {
        final e = asked.first;
        _pinnedId = e.id;
        if (!e.locked) _spot = _spot.isModule ? _spot.copyWith(anchor: e.anchor, quote: e.quote) : _spot.copyWith(where: e.where);
      }
      final mine = _entriesHere();
      // The pen opens on something he can write in: a locked page is only shown when he asked for it or turns to it.
      final keep = _secret != null ? mine.where((e) => e.id == _secret!.id).firstOrNull : null;
      final pick = asked.isNotEmpty ? asked.first : keep ?? (mine.isEmpty || mine.last.locked ? null : mine.last);
      _currentId = pick?.id;
      _setField(_wordsOf(pick));
      setState(() => _state = _savedText.isEmpty ? NoteCardState.idle : NoteCardState.synced);
      if (_shut) {
        if (focus) unawaited(_openSecret());
      } else if (focus) {
        _focusField();
      }
    }
  }

  void _setField(String text) {
    _lastText = text;
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  bool _sameWhere(NoteEntry e) => _spot.isModule ? e.anchor == _spot.anchor : e.locked || e.where == _spot.place;

  /// An entry opened on purpose (from All notes or by id); it shows even when it is from another day.
  String? _pinnedId;

  bool _writtenToday(NoteEntry e) {
    final t = e.created?.toLocal();
    if (t == null) return false;
    final n = _now().toLocal();
    return t.year == n.year && t.month == n.month && t.day == n.day;
  }

  /// The pages of the place the card is on. In a module, every page on that paragraph (a note written before anchors
  /// shows everywhere). Anywhere else in the app, only today's pages (BI26120902, Sconl 9 Dec 2026: "every day, notes to
  /// refresh ... once synced or distilled, they should be moved to all notes, not to be met in a new note taking
  /// instance"): earlier days stay in All notes, one tap away. BI26120910: a page a session has distilled (its marker
  /// carries distilled=, stamped by the notes tooling) leaves the card everywhere, a module included; All notes keeps it.
  List<NoteEntry> _entriesHere() => _entries.where((e) {
    if (e.id == _pinnedId || e.id == _currentId) return true;
    if (e.isDistilled) return false;
    if (_spot.isModule) return _sameWhere(e) || e.id == 'legacy';
    return _sameWhere(e) && _writtenToday(e);
  }).toList();

  /// Puts what is in the field into the page being edited, starting one if there is none yet.
  void _applyField() {
    final text = _controller.text;
    final i = _entries.indexWhere((e) => e.id == _currentId);
    if (i < 0) {
      if (text.trim().isEmpty) return;
      final now = _now();
      if (_pendingLock) {
        final id = newNoteId(now);
        _secret = PrivateNote(id: id, at: now.millisecondsSinceEpoch, text: text, course: _course, file: _file, quote: _spot.quote, where: _spot.isModule ? '' : _spot.place, tags: _pendingTags);
        _secretDirty = true;
        _pendingTags = const [];
        _pendingLock = false;
        _entries = [..._entries, NoteEntry(id: id, text: privateNoteStub, anchor: _spot.anchor, created: now, locked: true)];
        _currentId = id;
        NoteTime.instance.rename(NoteTime.pendingId, id);
        return;
      }
      final e = NoteEntry(
        id: newNoteId(now),
        text: text,
        anchor: _spot.anchor,
        quote: _spot.quote,
        created: now,
        where: _spot.isModule ? '' : _spot.place,
        lat: NoteLocation.instance.current?.lat,
        lon: NoteLocation.instance.current?.lon,
        tags: _pendingTags,
      );
      _pendingTags = const [];
      _entries = [..._entries, e];
      _currentId = e.id;
      NoteTime.instance.rename(NoteTime.pendingId, e.id);
      return;
    }
    final old = _entries[i];
    if (old.locked) {
      final s = _secret;
      if (s == null || s.id != old.id || s.text == text) return;
      final now = _now();
      _secret = s.copyWith(text: text, at: now.millisecondsSinceEpoch > s.at ? now.millisecondsSinceEpoch : s.at + 1);
      _secretDirty = true;
      return;
    }
    if (old.text == text) return;
    final edited = _savedBefore.contains(old.id) ? _now() : old.edited;
    _entries = [..._entries]..[i] = old.copyWith(text: text, edited: edited);
  }

  /// Enter after a bullet carries the bullet on; Enter on an empty bullet ends the list.
  void _continueBullets() {
    final t = _controller.text;
    final sel = _controller.selection;
    if (!sel.isValid || !sel.isCollapsed) return;
    final p = sel.start - 1;
    if (t.length != _lastText.length + 1 || p < 0 || p >= t.length || t[p] != '\n') return;
    if (t.substring(0, p) + t.substring(p + 1) != _lastText) return;
    final lineStart = p == 0 ? 0 : t.lastIndexOf('\n', p - 1) + 1;
    final line = t.substring(lineStart, p);
    final m = RegExp(r'^(\s*[-•] )').firstMatch(line);
    if (m == null) return;
    if (line.trim() == '-' || line.trim() == '•') {
      final next = t.substring(0, lineStart) + t.substring(p + 1);
      _lastText = next;
      _controller.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: lineStart),
      );
      return;
    }
    final next = t.substring(0, p + 1) + m.group(1)! + t.substring(p + 1);
    _lastText = next;
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: p + 1 + m.group(1)!.length),
    );
  }

  void _onChanged() {
    if (_state == NoteCardState.loading) return;
    if (_controller.text == _lastText) return;
    _continueBullets();
    _lastText = _controller.text;
    // BI26121520: active writing time per page, for the notes analytics (a page not yet made times under a pending
    // key, renamed when _applyField gives it its id).
    NoteTime.instance.tick(_currentId ?? NoteTime.pendingId, _now(), db: widget.repository == null ? AppScope.maybeOf(context)?.db : null);
    setState(() => _state = NoteCardState.typing);
    _localTimer?.cancel();
    _sendTimer?.cancel();
    _localTimer = Timer(_localDelay, _saveLocal);
  }

  Future<void> _saveLocal() async {
    if (!mounted) return;
    _applyField();
    try {
      await _persist();
    } catch (_) {
      return;
    }
    if (!mounted) return;
    setState(() => _state = NoteCardState.savedLocal);
    _sendTimer?.cancel();
    _sendTimer = Timer(_sendDelay, _send);
  }

  Future<void> _send() async {
    if (!mounted) return;
    _localTimer?.cancel();
    _sendTimer?.cancel();
    _applyField();
    final text = serializeNoteEntries(_entries);
    setState(() => _state = NoteCardState.sending);
    final MutationResult res;
    try {
      res = await _persist(send: true);
    } catch (_) {
      if (mounted) setState(() => _state = NoteCardState.refused);
      return;
    }
    if (!mounted) return;
    _savedText = text;
    setState(() {
      if (!res.ok) {
        _state = NoteCardState.refused;
        _error = res.error;
      } else {
        _state = res.queued ? NoteCardState.waiting : NoteCardState.synced;
        _error = null;
      }
    });
  }

  /// Add: a fresh page, not another box under the last one.
  /// BI26121516: a photo from the camera or any file, attached to the page being written (one is started if none).
  Future<void> _attach({required bool camera}) async {
    if (_shut) return _openSecret();
    _startPrivatePage(camera ? 'Photo' : 'File');
    final page = _currentId;
    HapticFeedback.selectionClick();
    Uint8List? bytes;
    String name = 'file';
    try {
      if (camera) {
        final x = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 2048, imageQuality: 82);
        if (x == null) return;
        bytes = await x.readAsBytes();
        name = 'photo_${DateTime.now().millisecondsSinceEpoch}.jpg';
      } else {
        final r = await FilePicker.platform.pickFiles(withData: true);
        final f = r?.files.singleOrNull;
        if (f == null || f.bytes == null) return;
        bytes = f.bytes;
        name = f.name;
      }
    } catch (_) {
      return;
    }
    if (bytes == null || !mounted) return;
    final path = await NoteAttachments.instance.add(bytes, name, at: _now());
    if (!mounted) return;
    await _addFile(page, path, camera ? 'Photo' : name);
  }

  /// Puts a file on the page it was picked for. Picking one leaves the app, which shuts a private page, so the file goes to
  /// that page's own copy even though its words are no longer on screen.
  Future<void> _addFile(String? page, String path, String caption) async {
    if (page != null && _entries.any((e) => e.id == page && e.locked) && _secret?.id != page) {
      final private = _private;
      final n = await private?.open(page);
      if (private == null || n == null) return;
      await private.save(n.copyWith(attachments: [...n.attachments, path], at: _now().millisecondsSinceEpoch > n.at ? _now().millisecondsSinceEpoch : n.at + 1));
      unawaited(private.pushAll());
      return;
    }
    if (!mounted) return;
    setState(() {
      _applyField();
      var i = _entries.indexWhere((e) => e.id == _currentId);
      if (i < 0) {
        // A page needs words to be kept; a bare attachment gets a short caption he can type over.
        if (_controller.text.trim().isEmpty) _setField(caption);
        _applyField();
        i = _entries.indexWhere((e) => e.id == _currentId);
      }
      if (i >= 0) {
        final e = _entries[i];
        if (e.locked) {
          _changeSecret((s) => s.copyWith(attachments: [...s.attachments, path]));
        } else {
          _entries = [..._entries]..[i] = e.copyWith(attachments: [...e.attachments, path]);
        }
      }
    });
    await _saveLocal();
  }

  /// A fresh page with the padlock on becomes a page before the camera or a file picker takes over, so what comes back
  /// lands on it and not on an open one.
  void _startPrivatePage(String caption) {
    if (!_pendingLock) return;
    if (_controller.text.trim().isEmpty) _setField(caption);
    _applyField();
  }

  void _changeSecret(PrivateNote Function(PrivateNote) f) {
    final s = _secret;
    if (s == null) return;
    final now = _now().millisecondsSinceEpoch;
    _secret = f(s).copyWith(at: now > s.at ? now : s.at + 1);
    _secretDirty = true;
  }

  /// BI26121602 (Sconl, 16 Dec 2026: "one more button, for audio notes, placed beside the attachment button"): records
  /// a voice note on the phone (AAC, mono), then keeps and sends it like any attachment, through hold.
  Future<void> _recordVoice() async {
    if (_shut) return _openSecret();
    _startPrivatePage('Voice note');
    final page = _currentId;
    HapticFeedback.selectionClick();
    final rec = AudioRecorder();
    try {
      if (!await rec.hasPermission()) {
        if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('The microphone is off for iSconl. Turn it on in Android settings.')));
        return;
      }
      final dir = await getTemporaryDirectory();
      final name = 'voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      final file = '${dir.path}/$name';
      await rec.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, sampleRate: 44100, numChannels: 1), path: file);
      if (!mounted) return;
      final keep = await showCenteredCard<bool>(context: context, builder: (ctx) => const _VoiceRecorderCard());
      final out = await rec.stop();
      if (keep != true || out == null) {
        try { await File(out ?? file).delete(); } catch (_) {}
        return;
      }
      final bytes = await File(out).readAsBytes();
      if (!mounted || bytes.isEmpty) return;
      final path = await NoteAttachments.instance.add(bytes, name, at: _now());
      if (!mounted) return;
      await _addFile(page, path, 'Voice note');
      try { await File(out).delete(); } catch (_) {}
    } catch (_) {
      try { await rec.stop(); } catch (_) {}
    } finally {
      await rec.dispose();
    }
  }

  /// BI26122351 (Sconl, 23 Dec 2026): the tags offered on the row above the formatting buttons, more than one allowed.
  static const noteTags = [('slate', 'Slate'), ('ideas', 'Ideas'), ('journals', 'Journals')];

  List<String> get _currentTags {
    final i = _entries.indexWhere((e) => e.id == _currentId);
    if (i < 0) return _pendingTags;
    return _entries[i].locked ? (_secret?.id == _currentId ? _secret!.tags : const []) : _entries[i].tags;
  }

  void _toggleTag(String tag) {
    if (_shut) return;
    HapticFeedback.selectionClick();
    final cur = _currentTags;
    final next = cur.contains(tag) ? [for (final t in cur) if (t != tag) t] : [...cur, tag];
    final i = _entries.indexWhere((e) => e.id == _currentId);
    setState(() {
      if (i < 0) {
        _pendingTags = next;
      } else if (_entries[i].locked) {
        _changeSecret((s) => s.copyWith(tags: next));
      } else {
        _entries = [..._entries]..[i] = _entries[i].copyWith(tags: next);
      }
    });
    if (i >= 0) _saveLocal();
  }

  /// The padlock, first on the tag row. On a fresh page it is a choice for what he is about to write; on a written one it
  /// locks the note, and on a locked one it asks for his fingerprint and then opens it, for good if it was already open.
  Future<void> _toggleLock() async {
    HapticFeedback.selectionClick();
    final private = _private;
    if (private == null) return;
    if (_shut) return _openSecret();
    final cur = _current;
    if (cur != null && cur.locked) {
      final s = _secret!;
      _applyField();
      final words = _secret!.text;
      setState(() {
        final i = _entries.indexWhere((e) => e.id == cur.id);
        _entries = [..._entries]..[i] = NoteEntry(
            id: cur.id, text: words, anchor: cur.anchor, created: cur.created, edited: cur.edited, distilled: cur.distilled, row: cur.row,
            quote: s.quote, where: s.where, tags: s.tags, attachments: s.attachments, released: true);
        _secret = null;
        _secretDirty = false;
      });
      _guardScreen();
      try {
        await _persist();
      } catch (_) {
        return; // the private copy stays until its words are safely back in the note
      }
      await private.forget(cur.id);
      if (mounted) await _send();
      return;
    }
    if (cur == null) {
      setState(() => _pendingLock = !_pendingLock);
      _guardScreen();
      return;
    }
    _applyField();
    final old = _current!;
    final id = old.id == 'legacy' ? newNoteId(_now()) : old.id;
    setState(() {
      _secret = PrivateNote(id: id, at: _now().millisecondsSinceEpoch, text: old.text, course: _course, file: _file, quote: old.quote, where: old.where, tags: old.tags, attachments: old.attachments);
      _secretDirty = true;
      final i = _entries.indexWhere((e) => e.id == old.id);
      _entries = [..._entries]..[i] = old.toLocked(id: id);
      _currentId = id;
      if (_pinnedId == old.id) _pinnedId = id;
    });
    _guardScreen();
    if (widget.repository == null) await AppScope.maybeOf(context)?.db.eraseOverwritten();
    await _saveLocal();
  }

  /// His fingerprint (or the phone's PIN), then the words. A refusal shows nothing but the padlock.
  Future<void> _openSecret() async {
    final private = _private, id = _currentId;
    if (private == null || id == null || _asking) return;
    _asking = true;
    try {
      final got = await private.unlock();
      if (!mounted || _currentId != id) return;
      if (got != UnlockResult.ok) {
        setState(() => _lockError = got == UnlockResult.noScreenLock ? 'Set a fingerprint or a PIN on this phone to open private notes.' : null);
        return;
      }
      PrivateNote? n;
      try {
        n = await private.open(id);
      } catch (_) {}
      if (!mounted || _currentId != id) return;
      if (n == null) {
        setState(() => _lockError = 'These words are not on this phone yet. Try again with a connection.');
        return;
      }
      setState(() {
        _secret = n;
        _secretDirty = false;
        _lockError = null;
        _setField(n!.text);
      });
      _guardScreen();
    } finally {
      _asking = false;
    }
  }

  Widget _lockChip() {
    final on = _pendingLock || _onLocked;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Tooltip(
        message: _shut ? 'Open with your fingerprint' : (on ? 'Unlock this note' : 'Lock this note'),
        child: FilterChip(
          key: const Key('note-lock'),
          labelPadding: const EdgeInsets.symmetric(horizontal: 2),
          label: Icon(on ? Icons.lock_rounded : Icons.lock_open_rounded, size: 15, color: on ? C.amber : C.text3),
          selected: on,
          showCheckmark: false,
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          selectedColor: C.surface,
          side: BorderSide(color: on ? C.amber : C.border),
          onSelected: (_) => _toggleLock(),
        ),
      ),
    );
  }

  /// A locked page, shut: the padlock, and one button.
  Widget _shutPage() => Center(
        key: const Key('note-shut'),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.lock_rounded, size: 34, color: C.amber),
            const SizedBox(height: 10),
            Text('Private note', style: T.body.copyWith(color: C.text, fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const Key('note-open-private'),
              style: FilledButton.styleFrom(backgroundColor: C.green, foregroundColor: C.textInverse),
              onPressed: _openSecret,
              icon: const Icon(Icons.fingerprint_rounded, size: 20),
              label: const Text('Open'),
            ),
            if (_lockError != null) ...[
              const SizedBox(height: 12),
              Text(_lockError!, textAlign: TextAlign.center, style: T.small.copyWith(color: C.text2)),
            ],
          ]),
        ),
      );

  // Scrolls sideways on a narrow phone rather than spilling over.
  Widget _tagRow() => SingleChildScrollView(
        key: const Key('note-tags'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
        child: Row(children: [
          _lockChip(),
          if (!_shut) for (final (tag, label) in noteTags) ...[
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FilterChip(
                key: Key('note-tag-$tag'),
                label: Text(label, style: T.tiny),
                selected: _currentTags.contains(tag),
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                selectedColor: C.greenBg,
                side: BorderSide(color: _currentTags.contains(tag) ? C.green : C.border),
                onSelected: (_) => _toggleTag(tag),
              ),
            ),
          ],
        ]),
      );

  void _removeAttachment(String path) {
    final i = _entries.indexWhere((e) => e.id == _currentId);
    if (i < 0) return;
    setState(() {
      final e = _entries[i];
      if (e.locked) return _changeSecret((s) => s.copyWith(attachments: [for (final a in s.attachments) if (a != path) a]));
      _entries = [..._entries]..[i] = e.copyWith(attachments: [for (final a in e.attachments) if (a != path) a]);
    });
    _saveLocal();
  }

  /// Before the card goes to another page: what is typed is kept, and a private page is saved and shut.
  void _leavePage() {
    _applyField();
    if (_secret == null) return;
    if (_secretDirty) unawaited(_persist(send: true).catchError((_) => MutationResult.queued()));
    _secret = null;
    _lockError = null;
  }

  void _newNote() {
    HapticFeedback.selectionClick();
    _leavePage();
    setState(() {
      _currentId = null;
      _pendingLock = false;
      _forward = true;
      _pageKey++;
      _setField('');
    });
    _guardScreen();
    _focusField();
  }

  /// BI26121215 (Sconl, 12 Dec 2026): "when I click add ... I need the keyboard displayed automatically". The new page
  /// is a new field, so focus waits for it to be on screen, then the keyboard is asked for outright: a node that
  /// already had focus does not raise it again on Android.
  ///
  /// BI26121237 (Sconl, 12 Dec 2026): "I do not want to have to tap on the text box to start typing, once keyboard is
  /// launched, I need to just start typing". The keyboard used to be raised even when the field had not taken focus
  /// yet (still loading, or the page mid-swap), so it typed into nothing. Now the field itself holds focus first (it
  /// autofocuses whenever it is built) and the keyboard is only asked for once it does.
  void _focusField() {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      for (var i = 0; i < 20; i++) {
        if (!mounted) return;
        if (_focus.context != null) _focus.requestFocus();
        if (_focus.hasFocus) break;
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
      _showKeyboard();
      // BI26121327 (Sconl, 13 Dec 2026, third time asked): ask again once the page slide (260 ms) has settled, in
      // case anything in the turn took focus away; a field that still has it just keeps its keyboard.
      _refocus?.cancel();
      _refocus = Timer(const Duration(milliseconds: 320), () {
        if (!mounted) return;
        if (!_focus.hasFocus && _focus.context != null) _focus.requestFocus();
        _showKeyboard();
      });
    });
  }

  Timer? _refocus;

  void _showKeyboard() {
    if (mounted && _focus.hasFocus) {
      SystemChannels.textInput.invokeMethod<void>('TextInput.show').catchError((_) {});
    }
  }

  void _turn(int delta) {
    _leavePage();
    final pages = _entriesHere();
    final i = pages.indexWhere((e) => e.id == _currentId);
    final at = i < 0 ? pages.length : i;
    final next = (at + delta).clamp(0, pages.length - 1);
    if (pages.isEmpty || next == at) return;
    HapticFeedback.selectionClick();
    setState(() {
      _forward = delta > 0;
      _pageKey++;
      _currentId = pages[next].id;
      _pendingLock = false;
      _setField(_wordsOf(pages[next]));
    });
    _guardScreen();
  }

  void _goTo(NoteEntry e) {
    _leavePage();
    setState(() {
      _pinnedId = e.id;
      if (!e.locked) _spot = _spot.isModule ? _spot.copyWith(anchor: e.anchor, quote: e.quote) : _spot.copyWith(where: e.where);
      _currentId = e.id;
      _pageKey++;
      _pendingLock = false;
      _setField(_wordsOf(e));
    });
    _guardScreen();
    if (_shut) unawaited(_openSecret());
  }

  ({IconData icon, String tip, Color color}) get _syncLook => switch (_state) {
    NoteCardState.synced => (icon: Icons.cloud_done_outlined, tip: 'Synced', color: C.greenBright),
    NoteCardState.sending => (icon: Icons.cloud_upload_outlined, tip: 'Sending', color: C.text2),
    NoteCardState.waiting => (
      icon: Icons.cloud_off_outlined,
      tip: 'On this phone, sends by itself when online',
      color: C.text2,
    ),
    NoteCardState.refused => (
      icon: Icons.error_outline,
      tip: 'The server refused it; tap to try again',
      color: Colors.orangeAccent,
    ),
    NoteCardState.savedLocal ||
    NoteCardState.typing => (icon: Icons.sync, tip: 'Saved on this phone; sending shortly', color: C.text2),
    _ => (icon: Icons.sync, tip: 'Sync', color: C.text3),
  };

  NoteEntry? get _current {
    for (final e in _entries) {
      if (e.id == _currentId) return e;
    }
    return null;
  }

  /// The top of the card: "iSpark: Layers By Permanence", then "Saturday, December 5 2026 · 19:40 · Paragraph 02",
  /// and the sync state.
  Widget _bar() {
    final sync = _syncLook;
    final when = _current?.created ?? _now();
    final stamp = _shut ? noteLongStamp(when) : '${noteLongStamp(when)} · ${_spot.place}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 6, 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // BI26121602 (Sconl, 16 Dec 2026): the page chevrons sit up here, beside the heading.
                Row(children: [
                  Flexible(
                    child: Text(
                      _spot.heading,
                      key: const Key('note-heading'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.body.copyWith(color: C.text, fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: -0.1),
                    ),
                  ),
                  const SizedBox(width: 4),
                  _pager(),
                ]),
                const SizedBox(height: 3),
                Text(
                  stamp,
                  key: const Key('note-stamp'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.tiny.copyWith(
                    color: C.text3,
                    letterSpacing: 0.4,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: const Key('note-sync'),
            tooltip: sync.tip,
            icon: Icon(sync.icon),
            color: sync.color,
            onPressed: _send,
          ),
        ],
      ),
    );
  }

  /// The formatting row, where the date line used to sit, with the word count at its end.
  Widget _tools() {
    Widget tool(String key, String tip, Widget glyph, VoidCallback on) => Tooltip(
      message: tip,
      child: InkWell(
        key: Key('note-tool-$key'),
        borderRadius: BorderRadius.circular(Sz.rButton - 4),
        onTap: () {
          HapticFeedback.selectionClick();
          on();
          _focus.requestFocus();
        },
        child: SizedBox(width: 38, height: 34, child: Center(child: glyph)),
      ),
    );
    TextStyle g([FontWeight w = FontWeight.w600]) => T.body.copyWith(color: C.text2, fontSize: 15, fontWeight: w);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 2, 12, 8),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(Sz.rButton),
        border: Border.all(color: C.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  tool('bold', 'Bold', Text('B', style: g(FontWeight.w800)), () => _controller.toggleInline('**')),
                  tool(
                    'italic',
                    'Italic',
                    Text('I', style: g(FontWeight.w500).copyWith(fontStyle: FontStyle.italic)),
                    () => _controller.toggleInline('*'),
                  ),
                  tool(
                    'h1',
                    'Heading',
                    Text('H1', style: g(FontWeight.w700).copyWith(fontSize: 13)),
                    () => _controller.toggleLine('# '),
                  ),
                  tool(
                    'h2',
                    'Subheading',
                    Text('H2', style: g().copyWith(fontSize: 12)),
                    () => _controller.toggleLine('## '),
                  ),
                  tool(
                    'bullets',
                    'Bullet points',
                    const Icon(Icons.format_list_bulleted_rounded, size: 18, color: C.text2),
                    () => _controller.toggleLine('- '),
                  ),
                  tool(
                    'highlight',
                    'Highlight',
                    const Icon(Icons.border_color_rounded, size: 16, color: C.amber),
                    () => _controller.toggleInline('=='),
                  ),
                ],
              ),
            ),
          ),
          Container(width: 1, height: 18, color: C.border),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: ListenableBuilder(
              listenable: _controller,
              builder: (_, _) {
                final words = noteWordCount(_controller.text);
                return Text(
                  '$words ${words == 1 ? 'word' : 'words'}',
                  key: const Key('note-words'),
                  style: T.tiny.copyWith(color: C.text3, fontFeatures: const [FontFeature.tabularFigures()]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// BI26121405 (Sconl, 14 Dec 2026: save and close "lags or hangs for a moment"): the card closes at once. The note
  /// is written on the phone and sent in the background as the card goes (see dispose); a refusal shows in the sync
  /// sheet and on the note's own sync mark, never by holding the card open.
  Future<void> _saveAndClose() async {
    HapticFeedback.lightImpact();
    _localTimer?.cancel();
    _sendTimer?.cancel();
    _applyField();
    final text = serializeNoteEntries(_entries);
    if (text != _savedText || _secretDirty) {
      _savedText = text;
      // Written on the phone first inside saveNote, then sent; nothing here waits for either.
      unawaited(
        _persist(send: true).catchError((_) => MutationResult.queued()),
      );
    }
    await Navigator.of(context).maybePop();
  }

  /// BI26121103: with several pages, a slim centred strip above the actions ("‹ 2 of 3 ›"), so the action row keeps
  /// one size whether a note has one page or many. It used to sit inside the action row, and the row then shrank to
  /// fit, making every button and icon smaller.
  Widget _pager() {
    final pages = _entriesHere();
    final i = pages.indexWhere((e) => e.id == _currentId);
    final total = i < 0 ? pages.length + 1 : pages.length;
    final at = i < 0 ? total : i + 1;
    if (total <= 1) return const SizedBox.shrink();
    // BI26121516: minimal, so the photo and file buttons fit on the same row.
    Widget turn(String key, String tip, IconData icon, VoidCallback? on) => IconButton(
      key: Key(key),
      tooltip: tip,
      iconSize: 18,
      constraints: const BoxConstraints.tightFor(width: 24, height: 32),
      padding: EdgeInsets.zero,
      icon: Icon(icon),
      color: C.text3,
      onPressed: on,
    );
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          turn('note-prev', 'Earlier page', Icons.chevron_left_rounded, at > 1 ? () => _turn(-1) : null),
          SizedBox(
            width: 30,
            child: Text(
              '$at/$total',
              key: const Key('note-page'),
              textAlign: TextAlign.center,
              style: T.small.copyWith(color: C.text2, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
          turn('note-next', 'Later page', Icons.chevron_right_rounded, at < total && i >= 0 ? () => _turn(1) : null),
        ],
      ),
    );
  }

  /// The bottom of the card, within thumb reach, in one row (BI26121215): Add (a plus) and All notes on the left, the
  /// "‹ 2 of 3 ›" pager in the middle when there are several pages, and Save & close as a squircle check on the right.
  Widget _actions() {
    Widget squircle({
      required Key key,
      required String tip,
      required IconData icon,
      required VoidCallback onTap,
      bool primary = false,
      Color? tint,
    }) => Expanded(child: Tooltip(
      message: tip,
      child: Material(
        color: primary ? C.greenBright : C.surface,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(14),
          side: primary ? BorderSide.none : const BorderSide(color: C.border),
        ),
        child: InkWell(
          key: key,
          customBorder: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
          onTap: onTap,
          // BI26121516 (Sconl, 15 Dec 2026): the squircles stay grey, Save stays green; the icons inside carry colour.
          // BI26122011 (Sconl, 20 Dec 2026): the buttons share the row evenly, no gap left between voice and save.
          child: SizedBox(height: 44, child: Icon(icon, size: 21, color: primary ? Colors.black : (tint ?? C.text2))),
        ),
      ),
    ));
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: Row(
        children: [
          squircle(key: const Key('note-new'), tip: 'Add a page', icon: Icons.add_rounded, onTap: _newNote, tint: C.greenBright),
          const SizedBox(width: 6),
          Expanded(child: PopupMenuButton<Object>(
            key: const Key('note-all'),
            tooltip: 'All notes',
            color: C.panel,
            onSelected: (v) {
              if (v == 'all') {
                Navigator.of(context).pop();
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const StudyNotesView()));
              } else if (v is NoteEntry) {
                _goTo(v);
              }
            },
            itemBuilder: (_) {
              final kept = _entries.where((e) => e.id != 'legacy' && e.text.trim().isNotEmpty).toList().reversed;
              return [
                for (final e in kept.take(12))
                  PopupMenuItem<Object>(
                    value: e,
                    child: Text(
                      [
                        if (e.created != null) noteTime(e.created!),
                        if (e.locked) 'Private note' else if (e.anchor != null) '¶ ${e.anchor! + 1}' else if (e.where.isNotEmpty) e.where,
                        if (!e.locked) e.text.split('\n').first,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.small,
                    ),
                  ),
                if (kept.isNotEmpty) const PopupMenuDivider(),
                PopupMenuItem<Object>(
                  value: 'all',
                  child: Text('All my notes', style: T.small),
                ),
              ];
            },
            child: Container(
              height: 44,
              decoration: ShapeDecoration(
                color: C.surface,
                shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: C.border),
                ),
              ),
              child: const Icon(Icons.notes_rounded, size: 20, color: C.cyan),
            ),
          )),
          const SizedBox(width: 6),
          squircle(key: const Key('note-camera'), tip: 'Take a photo', icon: Icons.photo_camera_outlined, onTap: () => _attach(camera: true), tint: C.amber),
          const SizedBox(width: 6),
          squircle(key: const Key('note-attach'), tip: 'Attach a file', icon: Icons.attach_file_rounded, onTap: () => _attach(camera: false), tint: C.violet),
          const SizedBox(width: 6),
          squircle(key: const Key('note-voice'), tip: 'Record a voice note', icon: Icons.mic_none_rounded, onTap: _recordVoice, tint: C.cyan),
          const SizedBox(width: 6),
          squircle(
            key: const Key('note-save'),
            tip: 'Save and close',
            icon: Icons.check_rounded,
            onTap: _saveAndClose,
            primary: true,
          ),
        ],
      ),
    );
  }

  void _focusAtEnd() {
    _controller.selection = TextSelection.collapsed(offset: _controller.text.length);
    _focus.requestFocus();
    SystemChannels.textInput.invokeMethod<void>('TextInput.show');
  }

  Widget _page() {
    final cur = _current;
    if (_shut) return _shutPage();
    final files = cur == null ? const <String>[] : cur.locked ? _secret!.attachments : cur.attachments;
    return KeyedSubtree(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 6, 18, 12),
        children: [
          if (cur?.edited != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('edited ${noteTime(cur!.edited!)}', style: T.tiny.copyWith(color: C.text3)),
            ),
          if (files.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: NoteAttachmentStrip(paths: files, onRemove: _removeAttachment),
            ),
          KeyedSubtree(
            key: _fieldKey,
            child: TextField(
              key: const Key('note-field'),
              controller: _controller,
              focusNode: _focus,
              autofocus: true,
              minLines: 6,
              maxLines: null,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
              style: T.body.copyWith(fontSize: 15, height: 1.6, color: C.text),
              decoration: InputDecoration(
                hintText: _currentId == null ? 'A fresh page. What is on your mind?' : null,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isDense: true,
              ),
            ),
          ),
          if (_lockError != null) Text(_lockError!, style: T.tiny.copyWith(color: Colors.orangeAccent)),
          if (_error != null) Text(_error!, style: T.tiny.copyWith(color: Colors.orangeAccent)),
          // BI26121601 (Sconl, 16 Dec 2026): a tap anywhere below the text opens the keyboard at the end of the note,
          // not only a tap on the first lines.
          GestureDetector(
            key: const Key('note-tap-area'),
            behavior: HitTestBehavior.opaque,
            onTap: _focusAtEnd,
            child: const SizedBox(height: 320),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final inset = mq.viewInsets.bottom;
    // Reaches almost to the top edge, its lower edge riding just above the keyboard.
    final h = (mq.size.height - inset - mq.padding.top - mq.padding.bottom - 40).clamp(240.0, 820.0);
    return SafeArea(
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 120),
        padding: EdgeInsets.fromLTRB(12, 12, 12, inset + 12),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 560, maxHeight: h),
            child: Material(
              key: const Key('note-card'),
              color: C.panel,
              elevation: 12,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Sz.rXl),
                side: const BorderSide(color: C.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                height: h,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _bar(),
                    _tagRow(),
                    if (!_shut) _tools(),
                    const Divider(height: 1, color: C.border),
                    Expanded(
                      child: _state == NoteCardState.loading
                          ? const Center(child: CircularProgressIndicator())
                          // A page turn slides the new page in from the side it comes from. One text field
                          // throughout, so the keyboard and the cursor never drop.
                          : TweenAnimationBuilder<double>(
                              key: ValueKey(_pageKey),
                              tween: Tween(begin: 0, end: 1),
                              duration: Duration(milliseconds: _pageKey == 0 ? 0 : 260),
                              curve: Curves.easeOutCubic,
                              builder: (context, v, child) => Opacity(
                                opacity: v,
                                child: FractionalTranslation(
                                  translation: Offset((1 - v) * (_forward ? 0.14 : -0.14), 0),
                                  child: child,
                                ),
                              ),
                              child: _page(),
                            ),
                    ),
                    const Divider(height: 1, color: C.border),
                    _actions(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The recording card: a pulsing dot and a running clock, Cancel and Keep. Pops true to keep the recording.
class _VoiceRecorderCard extends StatefulWidget {
  const _VoiceRecorderCard();

  @override
  State<_VoiceRecorderCard> createState() => _VoiceRecorderCardState();
}

class _VoiceRecorderCardState extends State<_VoiceRecorderCard> {
  final _start = DateTime.now();
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(milliseconds: 500), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = DateTime.now().difference(_start);
    final clock = '${e.inMinutes}:${(e.inSeconds % 60).toString().padLeft(2, '0')}';
    return Padding(
      key: const Key('note-voice-card'),
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AnimatedOpacity(
          opacity: e.inMilliseconds ~/ 500 % 2 == 0 ? 1 : 0.35,
          duration: const Duration(milliseconds: 400),
          child: Container(width: 14, height: 14, decoration: const BoxDecoration(color: Colors.redAccent, shape: BoxShape.circle)),
        ),
        const SizedBox(height: 12),
        Text(clock, style: T.headline.copyWith(fontSize: 34, fontFeatures: const [FontFeature.tabularFigures()])),
        const SizedBox(height: 4),
        Text('Recording a voice note', style: T.small.copyWith(color: C.text3)),
        const SizedBox(height: 18),
        Row(children: [
          Expanded(child: TextButton(key: const Key('note-voice-cancel'), onPressed: () => Navigator.pop(context, false), child: const Text('Cancel'))),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton(
              key: const Key('note-voice-keep'),
              style: FilledButton.styleFrom(backgroundColor: C.green, foregroundColor: C.textInverse),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Keep'),
            ),
          ),
        ]),
      ]),
    );
  }
}

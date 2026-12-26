/// BI26122541: one deck document on the phone. Read is the clean reading view, PDF is the real pages, Comments and
/// Versions sit beside them. Share, print and copy link are one tap away; who can open a document changes only after a
/// plain warning, and never as a side effect of anything else.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../api/client.dart';
import '../../app_scope.dart';
import '../../data/deck_docs.dart';
import '../../data/deck_files_native.dart' if (dart.library.js_interop) '../../data/deck_files_web.dart';
import '../../data/store.dart';
import '../../services/platform.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../brand.dart';
import '../widgets/centered_card.dart';
import '../widgets/common.dart';
import '../widgets/pdf_pages.dart';
import '../widgets/reader.dart';
import 'deck_live.dart';
import 'read_later.dart';

/// Where a document's PDF comes from: the phone's own copy when it is the present revision, deck otherwise.
class DeckPdfSource extends PdfDraw {
  DeckPdfSource(this.api);
  final ApiClient api;

  Future<({String path, bool old})> open(String id, int rev) async {
    final kept = await DeckFiles.kept(id);
    if (kept != null && kept.rev >= rev) return (path: kept.path, old: false);
    try {
      final r = await api.getBytes('/api/deck/app/doc/${Uri.encodeComponent(id)}/pdf');
      return (path: await DeckFiles.keep(id, rev, r.bytes), old: false);
    } catch (_) {
      // No connection, or a page deck cannot draw today: the last copy still reads, and says it is older.
      if (kept != null) return (path: kept.path, old: true);
      rethrow;
    }
  }

  @visibleForTesting
  static DeckPdfSource Function(ApiClient)? forTesting;
  static DeckPdfSource of(ApiClient api) => forTesting?.call(api) ?? DeckPdfSource(api);
}

String deckFileName(String title) {
  final n = title.replaceAll(RegExp(r'[^A-Za-z0-9 ._-]+'), '').trim().replaceAll(RegExp(r'\s+'), '_');
  return '${n.isEmpty ? 'document' : (n.length > 80 ? n.substring(0, 80) : n)}.pdf';
}

/// A failure in words he can act on.
String deckSays(Object e) => switch (e) {
      OfflineException() => 'No connection. This needs deck; try again when you are back online.',
      ApiException(:final message) when message.isNotEmpty && !message.startsWith('HTTP') => message,
      _ => 'Deck could not do that just now.',
    };

Future<void> openDeckDoc(BuildContext context, String id, String title, {bool pdf = false}) =>
    Navigator.push<void>(context, MaterialPageRoute(builder: (_) => DeckDocScreen(id: id, title: title, pdf: pdf)));

const _noTaker = 'No app on this phone took the file.';

/// Hands the document's PDF, under its readable name, to [use]; [nothing] is said when no app took it.
Future<void> _useDeckPdf(BuildContext context, DeckDoc doc, Future<bool> Function(String path, String name) use, String nothing) async {
  if (kIsWeb) return openDeckWeb();
  try {
    final f = await DeckPdfSource.of(AppScope.of(context).api).open(doc.id, doc.rev);
    final name = deckFileName(doc.title);
    final ok = await use(await DeckFiles.forSharing(f.path, name), name);
    if (!context.mounted) return;
    if (!ok) {
      toast(context, nothing, error: true);
    } else if (f.old) {
      toast(context, 'This is the copy kept on the phone. Deck has a newer one.');
    }
  } catch (e) {
    if (context.mounted) toast(context, deckSays(e), error: true);
  }
}

/// Shares a document as a PDF. Who can open it on deck does not change.
Future<void> shareDeckPdf(BuildContext context, DeckDoc doc) =>
    _useDeckPdf(context, doc, (p, _) => PlatformBridge.instance.shareFile(p, title: doc.title), _noTaker);

class DeckDocScreen extends StatefulWidget {
  const DeckDocScreen({super.key, required this.id, required this.title, this.pdf = false});
  final String id, title;
  final bool pdf;

  @override
  State<DeckDocScreen> createState() => _DeckDocScreenState();
}

class _DeckDocScreenState extends State<DeckDocScreen> {
  late int _tab = widget.pdf ? 1 : 0;
  bool _busy = false;
  bool _started = false;

  Snapshot get _snap => AppScope.of(context).store.deckDoc(widget.id);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final services = AppScope.of(context);
    _snap.hydrate().then((_) => _snap.refresh());
    services.store.deckLibrary.hydrate();
    unawaited(() async {
      final before = (await services.db.getSnapshot(deckRecentKey))?.$1;
      await services.db.putSnapshot(deckRecentKey, deckRecentWith([for (final x in before is List ? before : const []) '$x'], widget.id));
    }());
  }

  DeckDoc get _doc {
    final m = fmt.m(_snap.value);
    if (m['document'] is Map) return DeckDoc.from(m['document']);
    return DeckLibrary.parse(AppScope.of(context).store.deckLibrary.value).byId(widget.id) ?? DeckDoc(id: widget.id, title: widget.title);
  }

  /// One change on deck. [offline] allows it to wait on the phone when there is no connection.
  Future<bool> _act(String action, Map<String, dynamic> body, {String? done, bool offline = false}) async {
    if (_busy) return false;
    final services = AppScope.of(context);
    setState(() => _busy = true);
    try {
      final r = fmt.m(await services.api.postJson('/api/deck/app/doc/${Uri.encodeComponent(widget.id)}/$action', body, queueIfOffline: offline));
      final waiting = r['queued'] == true;
      if (!waiting) {
        await _snap.refresh();
        unawaited(services.store.deckLibrary.refresh());
      }
      if (mounted) {
        final warning = fmt.s(r['warning']);
        toast(context, waiting ? 'Saved on the phone. It goes to deck when you are back online.' : (warning.isNotEmpty ? warning : done ?? 'Done'));
      }
      return true;
    } catch (e) {
      if (mounted) toast(context, deckSays(e), error: true);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _withPdf(Future<bool> Function(String path, String name) use, String nothing) async {
    if (_busy) return;
    setState(() => _busy = true);
    await _useDeckPdf(context, _doc, use, nothing);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _share() => _withPdf((p, _) => PlatformBridge.instance.shareFile(p, title: _doc.title), _noTaker);
  Future<void> _print() => _withPdf((p, n) => PlatformBridge.instance.printPdf(p, n), 'This phone has no print service switched on.');

  Future<void> _copyLink() async {
    final d = _doc;
    if (d.link.isEmpty) return _access();
    await Clipboard.setData(ClipboardData(text: d.link));
    if (mounted) toast(context, 'Link copied. ${d.whoCanOpen}.');
  }

  /// Who can open it. Opening it up says plainly what that means and needs its own tap.
  Future<void> _access() async {
    final d = _doc;
    final want = await showCenteredCard<String>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(key: const Key('deck-access'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Who can open this', style: T.w600(T.body)),
          const SizedBox(height: 6),
          Text(d.whoCanOpen, style: T.body2),
          const SizedBox(height: 12),
          if (d.private) ...[
            Text('Opening it makes a link. Anyone who gets that link can read this document without signing in, including people it is passed on to.', style: T.small.copyWith(color: C.amber)),
            const SizedBox(height: 14),
            FilledButton(key: const Key('deck-open-link'), onPressed: () => Navigator.pop(ctx, 'unlisted'), child: const Text('Open it to anyone with the link')),
          ] else ...[
            Text('Making it private stops every link to it at once.', style: T.small.copyWith(color: C.text2)),
            const SizedBox(height: 14),
            FilledButton(key: const Key('deck-make-private'), onPressed: () => Navigator.pop(ctx, 'private'), child: const Text('Make it private')),
          ],
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Leave it as it is')),
        ]),
      ),
    );
    if (want == null || !mounted) return;
    final ok = await _act('share', {'visibility': want}, done: want == 'private' ? 'Only you can open it now.' : 'Anyone with the link can open it now.');
    if (ok && want == 'unlisted' && mounted && _doc.link.isNotEmpty) {
      await Clipboard.setData(ClipboardData(text: _doc.link));
      if (mounted) toast(context, 'Open to anyone with the link. The link is copied.');
    }
  }

  Future<String?> _ask(String title, String start, String action) => askDeckText(context, title: title, start: start, action: action);

  Future<void> _menu(String what) async {
    final d = _doc;
    switch (what) {
      case 'access':
        await _access();
      case 'title':
        final t = await _ask('Rename', d.title, 'Rename');
        if (t != null && t.trim().isNotEmpty && t.trim() != d.title) await _act('title', {'title': t.trim(), 'rev': d.rev}, done: 'Renamed. Its link stays the same.');
      case 'folder':
        final t = await _ask('Folder', d.folder, 'File it');
        if (t != null && t.trim() != d.folder) await _act('folder', {'folder': t.trim()}, done: t.trim().isEmpty ? 'Out of its folder' : 'Filed in ${t.trim()}', offline: true);
      case 'duplicate':
        await _act('duplicate', {}, done: 'Copied. The copy is private and at the top of Documents.');
      case 'archive':
        if (await _act(d.archived ? 'unarchive' : 'archive', {}, done: d.archived ? 'Back in Documents' : 'Archived. It is under Status, Archived.')) {
          if (mounted) unawaited(AppScope.of(context).store.deckArchive.refresh());
        }
      case 'edit':
        await _edit();
      case 'web':
        openDeckWeb(Uri.tryParse(d.webUrl)?.path.replaceFirst('/', '') ?? '');
    }
  }

  Future<void> _edit() async {
    final m = fmt.m(_snap.value);
    if (m['editable'] != true) return toast(context, 'This kind of document is edited on the web.', error: true);
    final d = _doc;
    final text = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => DeckEditScreen(title: d.title, text: fmt.s(m['source']))));
    if (text == null || !mounted || text == fmt.s(m['source'])) return;
    // Kept on the phone first, so nothing he wrote is lost if deck refuses or the line drops.
    await _snap.patchLocal((v) => {...fmt.m(v), 'source': text, 'content': text});
    if (!mounted) return;
    final ok = await _act('text', {'text': text, 'rev': d.rev}, done: 'Saved', offline: true);
    if (!ok && mounted) {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) toast(context, 'Not saved on deck. Your text is copied, so you can paste it back.', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final snap = _snap;
    return ListenableBuilder(
      listenable: Listenable.merge([snap, AppScope.of(context).store.deckLibrary]),
      builder: (context, _) {
        final m = fmt.m(snap.value);
        final d = _doc;
        final comments = fmt.lm(m['comments']);
        final open = comments.where((c) => c['done'] != true).length;
        return Scaffold(
          backgroundColor: C.bg,
          appBar: AppBar(
            title: Text(d.title, overflow: TextOverflow.ellipsis),
            actions: [
              IconButton(key: const Key('deck-share'), tooltip: 'Share the PDF', icon: const Icon(Icons.ios_share_rounded), onPressed: _busy ? null : _share),
              IconButton(key: const Key('deck-print'), tooltip: 'Print', icon: const Icon(Icons.print_rounded), onPressed: _busy ? null : _print),
              PopupMenuButton<String>(
                key: const Key('deck-more'),
                onSelected: _menu,
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('Edit the text')),
                  PopupMenuItem(value: 'access', child: Text(d.private ? 'Open it by link' : 'Who can open it')),
                  const PopupMenuItem(value: 'title', child: Text('Rename')),
                  const PopupMenuItem(value: 'folder', child: Text('Folder')),
                  const PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
                  PopupMenuItem(value: 'archive', child: Text(d.archived ? 'Bring back from the archive' : 'Archive')),
                  const PopupMenuItem(value: 'web', child: Text('Open on the web')),
                ],
              ),
            ],
          ),
          body: Column(children: [
            if (_busy) const LinearProgressIndicator(minHeight: 2),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 6, 2),
              child: Row(children: [
                Icon(d.private ? Icons.lock_rounded : Icons.link_rounded, size: 15, color: d.private ? C.text3 : C.amber),
                const SizedBox(width: 6),
                Expanded(
                  child: Text([if (d.place.isNotEmpty) d.place, d.whoCanOpen, if (d.version.isNotEmpty) d.version].join(' · '),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text2)),
                ),
                ReadLaterButton(source: 'deck', ref: 'draft:${d.id}', title: d.title),
                IconButton(
                  key: const Key('deck-copy-link'),
                  tooltip: d.private ? 'Private: open it by link first' : 'Copy the link',
                  icon: Icon(Icons.content_copy_rounded, size: 18, color: d.private ? C.text3 : C.text),
                  onPressed: _busy ? null : _copyLink,
                ),
              ]),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
              child: Row(children: [
                for (final (i, l) in ['Read', 'PDF', open == 0 ? 'Comments' : 'Comments $open', 'Versions'].indexed)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Pill(l, key: Key('deck-view-$i'), selected: _tab == i, stateColor: Brand.deck.hi, onTap: () => setState(() => _tab = i)),
                  ),
              ]),
            ),
            Expanded(
              child: switch (_tab) {
                1 => DeckPdfView(key: ValueKey('pdf-${d.id}-${d.rev}'), id: d.id, rev: d.rev),
                2 => _Comments(comments: comments, loaded: snap.hasData, onAdd: (t) => _act('comment', {'text': t}, done: 'Comment added', offline: true), onDone: (id, done) => _act(done ? 'comment-done' : 'comment-open', {'comment': id}, done: done ? 'Resolved' : 'Open again', offline: true)),
                3 => _Versions(rows: fmt.lm(m['versions']), loaded: snap.hasData),
                _ => _read(snap, m),
              },
            ),
          ]),
        );
      },
    );
  }

  Widget _read(Snapshot snap, Map<String, dynamic> m) {
    if (!snap.hasData) {
      if (snap.error == null) return const Center(child: MiniSpinner());
      return DeckProblem(
          snap.error == 'offline' ? 'This document has not been opened on this phone yet, and there is no connection.' : deckSays(ApiException(0, snap.error!)),
          onRetry: () => snap.refresh());
    }
    final text = fmt.s(m['content']);
    if (text.trim().isEmpty) {
      return EmptyState('Nothing to read here', fmt.s(m['contentError']).isEmpty ? 'This document has no text yet. The PDF view shows its pages.' : fmt.s(m['contentError']), icon: Icons.description_rounded);
    }
    return RefreshIndicator(
      onRefresh: () => snap.refresh(),
      child: ListView(key: const Key('deck-read'), padding: const EdgeInsets.only(bottom: 72), children: [ReadingSurface(children: [ReadingBody(text)])]),
    );
  }
}

/// A failure where he is looking: what happened in words, and the one next step.
class DeckProblem extends StatelessWidget {
  const DeckProblem(this.message, {super.key, required this.onRetry, this.web = false});
  final String message;
  final VoidCallback onRetry;
  final bool web;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        key: const Key('deck-problem'),
        child: Column(children: [
          EmptyState('Not this time', message, icon: Icons.cloud_off_rounded),
          FilledButton(key: const Key('deck-retry'), onPressed: onRetry, child: const Text('Try again')),
          if (web) TextButton(key: const Key('deck-pdf-web'), onPressed: () => openDeckWeb(), child: const Text('Open on the web')),
        ]),
      );
}

/// A short text asked for in a card: a new name, a folder.
Future<String?> askDeckText(BuildContext context, {required String title, String start = '', required String action, int lines = 1}) {
  final c = TextEditingController(text: start);
  return showCenteredCard<String>(
    context: context,
    builder: (ctx) => Padding(
      padding: const EdgeInsets.all(20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: T.w600(T.body)),
        const SizedBox(height: 12),
        TextField(key: const Key('deck-ask'), controller: c, autofocus: true, minLines: lines, maxLines: lines == 1 ? 1 : 8),
        const SizedBox(height: 14),
        FilledButton(key: const Key('deck-ask-ok'), onPressed: () => Navigator.pop(ctx, c.text), child: Text(action)),
      ]),
    ),
  );
}

/// The document's text, as deck stores it. Leaving with changes asks first.
class DeckEditScreen extends StatefulWidget {
  const DeckEditScreen({super.key, required this.title, required this.text});
  final String title, text;
  @override
  State<DeckEditScreen> createState() => _DeckEditScreenState();
}

class _DeckEditScreenState extends State<DeckEditScreen> {
  late final _c = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _leave() async {
    if (_c.text == widget.text) return Navigator.pop(context);
    final go = await showCenteredCard<bool>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Leave without saving?', style: T.w600(T.body)),
          const SizedBox(height: 14),
          FilledButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep writing')),
          TextButton(key: const Key('deck-edit-discard'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Leave and lose the changes')),
        ]),
      ),
    );
    if (go == true && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (did, _) {
          if (!did) _leave();
        },
        child: Scaffold(
          backgroundColor: C.bg,
          appBar: AppBar(
            title: Text(widget.title, overflow: TextOverflow.ellipsis),
            actions: [TextButton(key: const Key('deck-edit-save'), onPressed: () => Navigator.pop(context, _c.text), child: const Text('Save'))],
          ),
          body: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              key: const Key('deck-edit-field'),
              controller: _c,
              expands: true,
              maxLines: null,
              minLines: null,
              textAlignVertical: TextAlignVertical.top,
              keyboardType: TextInputType.multiline,
              style: T.body,
              decoration: const InputDecoration(border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none),
            ),
          ),
        ),
      );
}

class _Comments extends StatelessWidget {
  const _Comments({required this.comments, required this.loaded, required this.onAdd, required this.onDone});
  final List<Map<String, dynamic>> comments;
  final bool loaded;
  final Future<bool> Function(String text) onAdd;
  final Future<bool> Function(String id, bool done) onDone;

  @override
  Widget build(BuildContext context) {
    final sorted = [...comments]..sort((a, b) => (a['done'] == true ? 1 : 0) - (b['done'] == true ? 1 : 0));
    return ListView(key: const Key('deck-comments'), padding: const EdgeInsets.fromLTRB(14, 4, 14, 72), children: [
      OutlinedButton.icon(
        key: const Key('deck-comment-add'),
        icon: const Icon(Icons.add_comment_rounded, size: 18),
        label: const Text('Add a comment'),
        onPressed: () async {
          final t = await askDeckText(context, title: 'Comment', action: 'Add', lines: 3);
          if (t != null && t.trim().isNotEmpty) await onAdd(t.trim());
        },
      ),
      const SizedBox(height: 10),
      if (sorted.isEmpty) EmptyState(loaded ? 'No comments' : 'Not loaded yet', 'Your own notes on this document. Readers never see them.', icon: Icons.chat_bubble_outline_rounded),
      for (final c in sorted)
        Padding(
          padding: const EdgeInsets.only(bottom: Sz.cardGap),
          child: Panel(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(fmt.s(c['text']), style: T.body2.copyWith(color: c['done'] == true ? C.text3 : C.text)),
                  if (fmt.s(c['at']).isNotEmpty) Text(fmt.ago(fmt.s(c['at'])), style: T.monoSmall.copyWith(color: C.text3)),
                ]),
              ),
              IconButton(
                key: Key('deck-comment-${fmt.s(c['id'])}'),
                tooltip: c['done'] == true ? 'Open again' : 'Resolve',
                icon: Icon(c['done'] == true ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: c['done'] == true ? C.green : C.text3),
                onPressed: () => onDone(fmt.s(c['id']), c['done'] != true),
              ),
            ]),
          ),
        ),
    ]);
  }
}

class _Versions extends StatelessWidget {
  const _Versions({required this.rows, required this.loaded});
  final List<Map<String, dynamic>> rows;
  final bool loaded;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return EmptyState(loaded ? 'No versions yet' : 'Not loaded yet', 'Each save on deck appears here.', icon: Icons.history_rounded);
    final newest = [...rows]..sort((a, b) => fmt.i(b['rev']).compareTo(fmt.i(a['rev'])));
    return ListView(key: const Key('deck-versions'), padding: const EdgeInsets.fromLTRB(14, 4, 14, 72), children: [
      for (final (i, v) in newest.indexed)
        DeckRow(title: fmt.s(v['version']).isEmpty ? 'Save ${fmt.i(v['rev'])}' : fmt.s(v['version']), line: i == 0 ? 'the one you are reading' : 'save ${fmt.i(v['rev'])}', icon: Icons.history_rounded, trailing: fmt.s(v['at']).isEmpty ? '' : fmt.ago(fmt.s(v['at']))),
    ]);
  }
}

/// The real pages, drawn a few at a time as he reaches them, with the page number and a strip of small pages to jump by.
/// A tap on a page opens it full screen to zoom.
class DeckPdfView extends StatefulWidget {
  const DeckPdfView({super.key, required this.id, required this.rev});
  final String id;
  final int rev;
  @override
  State<DeckPdfView> createState() => _DeckPdfViewState();
}

class _DeckPdfViewState extends State<DeckPdfView> {
  String? _path, _error;
  bool _old = false;
  DeckPdfSource? _source;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _open() : null);
  }

  Future<void> _open() async {
    setState(() => _error = null);
    final source = _source = DeckPdfSource.of(AppScope.of(context).api);
    try {
      final f = await source.open(widget.id, widget.rev);
      if (!mounted) return;
      setState(() {
        _path = f.path;
        _old = f.old;
      });
    } catch (e) {
      if (mounted) setState(() => _error = deckSays(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return DeckProblem(_error!, onRetry: _open, web: true);
    if (_path == null) {
      return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [const MiniSpinner(), const SizedBox(height: 10), Text('Drawing the pages', style: T.small.copyWith(color: C.text2))]));
    }
    return Column(children: [
      if (_old) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('The copy kept on this phone. Deck has a newer one.', style: T.tiny.copyWith(color: C.amber))),
      Expanded(
        child: PdfPages(
          path: _path!,
          draw: _source!,
          name: 'deck',
          accent: Brand.deck.hi,
          failed: (retry) => DeckProblem(kIsWeb ? 'Pages are drawn in the phone app. Open this on the web instead.' : 'This PDF could not be drawn on the phone.', onRetry: retry, web: true),
        ),
      ),
    ]);
  }
}

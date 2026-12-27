/// BI26102007: Read later, the screens. A bookmark button on a module, a slate doc and a deck draft or board saves it;
/// the Campus tab shows what is waiting for the evening; the full list marks items read with a swipe and opens each one
/// (a module at the place it was left, a slate doc or a deck item in the reader, a web page in the browser).
library;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_scope.dart';
import '../../data/read_later.dart';
import '../../data/store.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../widgets/common.dart';
import '../widgets/reader.dart';
import 'channel_subs.dart' show DeckBoardScreen, DeckDraftScreen;
import '../../features/spark/screens/learning.dart' show LessonScreen;

/// Shown when the server does not serve /api/read-later yet (hub answered 404).
const readLaterNotServed = EmptyState('Read later is not on the server yet',
    'Saving works on this phone and waits to sync; the list fills in once the server serves it.',
    icon: Icons.cloud_off_rounded, key: Key('read-later-not-served'));

const _emptyList = EmptyState('Nothing saved to read',
    'Tap the bookmark on a module, a slate doc or a deck draft to keep it here for the evening.',
    icon: Icons.bookmark_border_rounded, key: Key('read-later-empty'));

IconData readLaterIcon(String source) => switch (source) {
      'module' => Icons.school_rounded,
      'slate' => Icons.task_alt_rounded,
      'deck' => Icons.dashboard_customize_rounded,
      _ => Icons.public_rounded,
    };

String readLaterSourceLabel(String source) => switch (source) {
      'module' => 'Module',
      'slate' => 'Slate doc',
      'deck' => 'Deck',
      _ => 'Web',
    };

/// The bookmark button: filled when the item is in the list, and a tap saves it. Saved items are marked read from the
/// list, not here, so a stray tap never loses one.
class ReadLaterButton extends StatefulWidget {
  const ReadLaterButton({super.key, required this.source, required this.ref, required this.title, this.place = ''});
  final String source, ref, title, place;

  @override
  State<ReadLaterButton> createState() => _ReadLaterButtonState();
}

class _ReadLaterButtonState extends State<ReadLaterButton> {
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // The phone's copy is enough to show whether this one is saved; the Campus card and the list refresh it.
    AppScope.of(context).mutations.readLater.hydrate();
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final snap = services.mutations.readLater;
    return ListenableBuilder(
      listenable: snap,
      builder: (context, _) {
        final saved = readLaterFind(snap.value, widget.source, widget.ref);
        return IconButton(
          key: const Key('read-later-save'),
          tooltip: saved == null ? 'Read later' : (saved.read ? 'Read, saved again to read later' : 'Saved to read later'),
          icon: Icon(saved == null || saved.read ? Icons.bookmark_border_rounded : Icons.bookmark_rounded),
          onPressed: () async {
            if (saved != null && !saved.read) {
              toast(context, 'Already in Read later');
              return;
            }
            final r = await services.mutations.saveReadLater(source: widget.source, ref: widget.ref, title: widget.title, place: widget.place);
            if (!context.mounted) return;
            toast(context, r.ok ? (r.queued ? 'Saved to read later, it syncs when you are back online' : 'Saved to read later') : r.error!, error: !r.ok);
          },
        );
      },
    );
  }
}

/// Open a saved item where it lives. Modules go through [onOpenModule], which knows the course list.
Future<void> openReadLaterItem(BuildContext context, ReadLaterItem item, {void Function(String course, String file)? onOpenModule}) async {
  switch (item.source) {
    case 'module':
      if (item.course.isEmpty) return;
      if (onOpenModule != null) {
        onOpenModule(item.course, item.file);
      } else {
        // Opened from the notification, without the course list: the module still opens, at its saved place.
        await Navigator.push<void>(
            context, MaterialPageRoute(builder: (_) => LessonScreen(course: item.course, file: item.file, title: item.title, status: 'started')));
      }
    case 'slate':
      await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => SlateDocScreen(docKey: item.ref, title: item.title)));
    case 'deck':
      await Navigator.push<void>(
          context,
          MaterialPageRoute(
              builder: (_) => item.deckKind == 'board' ? DeckBoardScreen(id: item.deckId, title: item.title) : DeckDraftScreen(id: item.deckId, title: item.title)));
    default:
      final uri = Uri.tryParse(item.ref);
      if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item, required this.onOpen, this.dense = false});
  final ReadLaterItem item;
  final VoidCallback onOpen;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final sub = [
      readLaterSourceLabel(item.source),
      if (item.place.isNotEmpty) item.place,
      if (item.queued) 'waiting to sync' else if (item.read) 'read' else if (item.savedAt.length >= 10) 'saved ${item.savedAt.substring(0, 10)}',
    ].join(' · ');
    return ListTile(
      key: ValueKey('read-later-${item.id}'),
      dense: dense,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Icon(readLaterIcon(item.source), size: 20, color: item.read ? C.text3 : C.green),
      title: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: item.read ? T.body2.copyWith(color: C.text3) : T.w600(T.body2)),
      subtitle: Text(sub, style: T.tiny.copyWith(color: item.queued ? C.amber : C.text3)),
      onTap: onOpen,
    );
  }
}

/// The Campus card: how many things wait, and the first three. Hidden when nothing is saved.
class ReadLaterCard extends StatefulWidget {
  const ReadLaterCard({super.key, this.onOpenModule});
  final void Function(String course, String file)? onOpenModule;

  @override
  State<ReadLaterCard> createState() => _ReadLaterCardState();
}

class _ReadLaterCardState extends State<ReadLaterCard> {
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final snap = AppScope.of(context).mutations.readLater;
    snap.hydrate().then((_) {
      if (mounted && !snap.notServed) snap.refresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    final snap = AppScope.of(context).mutations.readLater;
    return ListenableBuilder(
      listenable: snap,
      builder: (context, _) {
        final unread = readLaterItems(snap.value).where((i) => !i.read).toList();
        if (unread.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: Sz.cardGap),
          child: Panel(
            key: const Key('read-later-card'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Icon(Icons.bookmark_rounded, size: 18, color: C.green),
                const SizedBox(width: 8),
                Expanded(child: Text('Read later', style: T.label)),
                Text('${unread.length} waiting', style: T.tiny.copyWith(color: C.text3)),
              ]),
              const SizedBox(height: 4),
              for (final i in unread.take(3))
                _ItemRow(item: i, dense: true, onOpen: () => openReadLaterItem(context, i, onOpenModule: widget.onOpenModule)),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const Key('read-later-all'),
                  onPressed: () => Navigator.push<void>(context, MaterialPageRoute(builder: (_) => ReadLaterScreen(onOpenModule: widget.onOpenModule))),
                  child: Text(unread.length > 3 ? 'All ${unread.length}' : 'Open the list'),
                ),
              ),
            ]),
          ),
        );
      },
    );
  }
}

/// The whole list: unread first. Swipe right to mark read, left to mark unread again.
class ReadLaterScreen extends StatelessWidget {
  const ReadLaterScreen({super.key, this.onOpenModule});
  final void Function(String course, String file)? onOpenModule;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final Snapshot snap = services.mutations.readLater;
    return Scaffold(
      backgroundColor: C.bg,
      appBar: AppBar(title: const Text('Read later')),
      body: ListenableBuilder(
        listenable: snap,
        builder: (context, _) => SnapshotView(
          snapshot: snap,
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 56),
          empty: snap.notServed ? readLaterNotServed : _emptyList,
          builder: (context, data) {
            final items = readLaterItems(data);
            if (items.isEmpty) return _emptyList;
            final unread = items.where((i) => !i.read).toList();
            final read = items.where((i) => i.read).toList();
            Widget row(ReadLaterItem i) => Dismissible(
                  key: ValueKey('dismiss-${i.id}-${i.read}'),
                  direction: i.queued ? DismissDirection.none : (i.read ? DismissDirection.endToStart : DismissDirection.startToEnd),
                  background: Container(alignment: Alignment.centerLeft, padding: const EdgeInsets.only(left: 16), color: C.green.withValues(alpha: 0.15), child: const Icon(Icons.done_rounded, color: C.green)),
                  secondaryBackground: Container(alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 16), color: C.amber.withValues(alpha: 0.15), child: const Icon(Icons.undo_rounded, color: C.amber)),
                  confirmDismiss: (_) async {
                    final r = await services.mutations.markReadLater(id: i.id, read: !i.read);
                    if (context.mounted && !r.ok) toast(context, r.error!, error: true);
                    return false; // the list redraws from the patched snapshot
                  },
                  child: _ItemRow(item: i, onOpen: () => openReadLaterItem(context, i, onOpenModule: onOpenModule)),
                );
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SectionLabel('To read (${unread.length})'),
              if (unread.isEmpty) Padding(padding: const EdgeInsets.all(8), child: Text('All read.', style: T.small.copyWith(color: C.text3))),
              for (final i in unread) row(i),
              if (read.isNotEmpty) ...[
                const SizedBox(height: 12),
                SectionLabel('Read (${read.length})'),
                for (final i in read) row(i),
              ],
            ]);
          },
        ),
      ),
    );
  }
}

/// A slate doc, read only, with the Read later button. Reads hub's slate proxy and keeps the copy on the phone.
class SlateDocScreen extends StatelessWidget {
  const SlateDocScreen({super.key, required this.docKey, required this.title});
  final String docKey, title;

  @override
  Widget build(BuildContext context) {
    final t = readLaterCacheTarget('slate', docKey)!;
    final snap = AppScope.of(context).store.detail(t.kind, t.id, t.path);
    return Scaffold(
      backgroundColor: C.bg,
      appBar: AppBar(
        title: Text(title, overflow: TextOverflow.ellipsis),
        actions: [ReadLaterButton(source: 'slate', ref: docKey, title: title)],
      ),
      body: SnapshotView(
        snapshot: snap,
        padding: const EdgeInsets.fromLTRB(0, 0, 0, 56),
        builder: (context, data) => ReadingSurface(children: [ReadingBody(fmt.s(fmt.m(data)['text']))]),
      ),
    );
  }
}

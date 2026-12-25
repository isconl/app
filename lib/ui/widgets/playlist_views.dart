/// BI26112902: the playlists card. Lists every playlist (play, shuffle, keep on phone, rename, duplicate, delete,
/// reorder), and opens one to reorder or remove its tracks and play from any of them. Centred cards throughout
/// (BI26112905).
library;

import 'package:flutter/material.dart';

import '../../console/console_player.dart';
import '../../console/console_services.dart';
import '../../app_scope.dart';
import '../../console/playlists.dart';
import '../../data/store.dart' show Snapshot;
import '../../theme.dart';
import 'centered_card.dart';
import 'common.dart' show Field, toast;

Future<void> showPlaylistsCard(BuildContext context, ConsoleServices services) {
  final store = services.playlists;
  if (store == null) return Future.value();
  store.load();
  return showCenteredCard<void>(context: context, builder: (_) => _PlaylistsCard(services: services, store: store));
}

/// Asks for a name; null when cancelled.
Future<String?> askPlaylistName(BuildContext context, {String title = 'New playlist', String initial = ''}) {
  final c = TextEditingController(text: initial);
  return showCenteredCard<String>(
    context: context,
    builder: (ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: T.title),
        const SizedBox(height: 12),
        Field(
          label: 'Name',
          controller: c,
          autofocus: true,
          onSubmitted: (v) => Navigator.pop(ctx, v.trim().isEmpty ? null : v.trim()),
        ),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          const SizedBox(width: 8),
          FilledButton(
            key: const ValueKey('playlist-name-save'),
            onPressed: () => Navigator.pop(ctx, c.text.trim().isEmpty ? null : c.text.trim()),
            child: const Text('Save'),
          ),
        ]),
      ]),
    ),
  );
}

/// Picks a playlist (or makes a new one) and adds [t] to it.
Future<void> pickPlaylistAndAdd(BuildContext context, PlaylistStore store, ConsoleTrack t) async {
  await store.load();
  if (!context.mounted) return;
  final picked = await showCenteredCard<String>(
    context: context,
    builder: (ctx) => ListenableBuilder(
      listenable: store,
      builder: (ctx, _) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(8, 16, 8, 16), children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text('Add "${t.title}" to', style: T.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
        const SizedBox(height: 8),
        ListTile(
          key: const ValueKey('playlist-pick-new'),
          leading: const Icon(Icons.add_rounded, color: C.greenBright),
          title: const Text('New playlist'),
          onTap: () => Navigator.pop(ctx, ''),
        ),
        for (final p in store.playlists)
          ListTile(
            key: ValueKey('playlist-pick-${p.id}'),
            leading: const Icon(Icons.queue_music_rounded),
            title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(_count(p.tracks.length), style: T.tiny),
            trailing: p.tracks.any((x) => x.id == t.id) ? const Icon(Icons.check_rounded, color: C.green) : null,
            onTap: () => Navigator.pop(ctx, p.id),
          ),
      ]),
    ),
  );
  if (picked == null || !context.mounted) return;
  var id = picked;
  var name = '';
  if (id.isEmpty) {
    final n = await askPlaylistName(context);
    if (n == null) return;
    final p = await store.create(n);
    id = p.id;
    name = p.name;
  } else {
    name = store.byId(id)?.name ?? '';
  }
  final added = await store.add(id, t);
  if (context.mounted) toast(context, added ? 'Added to $name' : 'Already in $name');
}

/// Brings hold's playlists into [store]. Null when there is no server to ask.
Future<Snapshot?> pullHoldPlaylists(BuildContext context, PlaylistStore store) async {
  final Snapshot snap;
  try {
    snap = AppScope.of(context).store.of('mediaPlaylists', '/api/media/playlists');
  } catch (_) {
    return null;
  }
  await store.load();
  await snap.refresh();
  if (snap.hasData) await store.syncHold(holdPlaylistsFrom(snap.value));
  return snap;
}

/// BI26121512: one hold playlist as its own page in the player's library: play it, shuffle it, keep it on the phone, or
/// start from any track.
class HoldPlaylistPage extends StatelessWidget {
  const HoldPlaylistPage({super.key, required this.playlist, required this.services});
  final Playlist playlist;
  final ConsoleServices services;

  @override
  Widget build(BuildContext context) {
    final p = playlist, lib = services.library, player = services.player;
    return ListenableBuilder(
      listenable: Listenable.merge([player, ?lib?.cached, ?lib?.fetching]),
      builder: (context, _) {
        final kept = p.tracks.where((t) => lib?.isCachedUri(t.uri) ?? false).length;
        final now = player.queue.isEmpty ? null : player.queue[player.index.clamp(0, player.queue.length - 1)].id;
        return Column(key: ValueKey('hold-page-${p.id}'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(children: [
              FilledButton.icon(
                key: const ValueKey('hold-play-all'),
                onPressed: p.tracks.isEmpty ? null : () => playPlaylist(player, p),
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('Play all'),
              ),
              const SizedBox(width: 8),
              IconButton(
                key: const ValueKey('hold-shuffle'),
                tooltip: 'Shuffle',
                onPressed: p.tracks.isEmpty ? null : () => playPlaylist(player, p, shuffle: true),
                icon: const Icon(Icons.shuffle_rounded),
              ),
              const Spacer(),
              Text('Keep on phone', style: T.tiny.copyWith(color: C.text2)),
              Switch(
                key: const ValueKey('hold-keep'),
                value: p.keepOffline,
                onChanged: (v) => services.playlists?.setKeepOffline(p.id, v),
              ),
            ]),
          ),
          Text(p.keepOffline ? '$kept of ${_count(p.tracks.length)} on the phone' : _count(p.tracks.length), style: T.tiny.copyWith(color: C.text3)),
          for (final (i, t) in p.tracks.indexed)
            ListTile(
              key: ValueKey('hold-track-$i'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(t.id == now ? Icons.graphic_eq_rounded : Icons.music_note_rounded, size: 18, color: t.id == now ? C.greenBright : C.text3),
              title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: (lib?.isCachedUri(t.uri) ?? false) ? const Icon(Icons.offline_pin_rounded, size: 14, color: C.green) : null,
              onTap: () => playPlaylist(player, p, start: i),
              onLongPress: () => player.playNext(t),
            ),
        ]);
      },
    );
  }
}

String _count(int n) => n == 1 ? '1 track' : '$n tracks';

class _PlaylistsCard extends StatefulWidget {
  const _PlaylistsCard({required this.services, required this.store});
  final ConsoleServices services;
  final PlaylistStore store;

  @override
  State<_PlaylistsCard> createState() => _PlaylistsCardState();
}

class _PlaylistsCardState extends State<_PlaylistsCard> {
  String _filter = '';
  String? _open;

  PlaylistStore get store => widget.store;
  ConsolePlayer get player => widget.services.player;

  /// BI26121512: hold's playlists; null while unknown, false when hub does not serve them yet.
  bool? _holdServed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _pullHold());
  }

  Future<void> _pullHold() async {
    if (!mounted) return;
    final snap = await pullHoldPlaylists(context, store);
    if (snap != null && mounted) setState(() => _holdServed = snap.hasData && !snap.notServed);
  }

  Future<void> _play(Playlist p, {int start = 0, bool shuffle = false}) async {
    if (p.tracks.isEmpty) {
      toast(context, '${p.name} is empty');
      return;
    }
    await playPlaylist(player, p, start: start, shuffle: shuffle);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _menu(Playlist p, String action) async {
    switch (action) {
      case 'rename':
        final n = await askPlaylistName(context, title: 'Rename', initial: p.name);
        if (n != null) await store.rename(p.id, n);
      case 'duplicate':
        await store.duplicate(p.id);
      case 'queue':
        for (final t in p.tracks) {
          await player.addToQueue(t);
        }
        if (mounted) toast(context, 'Added ${_count(p.tracks.length)} to the queue');
      case 'offline':
        await store.setKeepOffline(p.id, !p.keepOffline);
        if (mounted) toast(context, p.keepOffline ? '${p.name} will be kept on the phone' : '${p.name} can be cleared from the phone');
      case 'delete':
        final ok = await showCenteredCard<bool>(
          context: context,
          builder: (ctx) => Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Delete ${p.name}?', style: T.title),
              const SizedBox(height: 6),
              Text('The files stay in hold; only the list goes.', style: T.body2),
              const SizedBox(height: 12),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: C.red),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Delete'),
                ),
              ]),
            ]),
          ),
        );
        if (ok == true) {
          await store.delete(p.id);
          if (_open == p.id) setState(() => _open = null);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        store,
        player,
        if (widget.services.library != null) widget.services.library!.cached,
        if (widget.services.library != null) widget.services.library!.fetching,
      ]),
      builder: (context, _) {
        final open = _open == null ? null : store.byId(_open!);
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: open == null ? _list(context) : _detail(context, open),
        );
      },
    );
  }

  Widget _header(BuildContext context, {required Widget title, List<Widget> actions = const [], VoidCallback? onBack}) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 4),
        child: Row(children: [
          if (onBack != null)
            IconButton(icon: const Icon(Icons.arrow_back_rounded), tooltip: 'All playlists', onPressed: onBack)
          else
            const SizedBox(width: 12),
          Expanded(child: title),
          ...actions,
          IconButton(icon: const Icon(Icons.close_rounded), tooltip: 'Close', onPressed: () => Navigator.of(context).pop()),
        ]),
      );

  Widget _list(BuildContext context) {
    final f = _filter.toLowerCase();
    final shown = [for (final p in store.playlists) if (f.isEmpty || p.name.toLowerCase().contains(f)) p];
    return Column(key: const ValueKey('playlists-list'), mainAxisSize: MainAxisSize.min, children: [
      _header(context, title: Text('Playlists', style: T.title), actions: [
        IconButton(
          key: const ValueKey('playlist-new'),
          tooltip: 'New playlist',
          icon: const Icon(Icons.add_rounded, color: C.greenBright),
          onPressed: () async {
            final n = await askPlaylistName(context);
            if (n != null) {
              final p = await store.create(n);
              setState(() => _open = p.id);
            }
          },
        ),
      ]),
      if (store.playlists.length > 5)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search_rounded, size: 18), hintText: 'Find a playlist'),
            onChanged: (v) => setState(() => _filter = v.trim()),
          ),
        ),
      if (_holdServed == false)
        Padding(
          key: const ValueKey('hold-playlists-not-served'),
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text("hold's playlists are not served yet; your own playlists work as before.", style: T.tiny.copyWith(color: C.text3)),
        ),
      if (widget.services.library != null)
        ValueListenableBuilder<bool>(
          valueListenable: widget.services.library!.keepCapReached,
          builder: (context, reached, _) => reached
              ? Padding(
                  key: const ValueKey('keep-cap-reached'),
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text('The offline limit is reached; raise it in Settings to keep more on the phone.',
                      style: T.tiny.copyWith(color: C.amber)),
                )
              : const SizedBox.shrink(),
        ),
      if (store.playlists.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Text(
            'No playlists yet. Make one with +, or open the queue and save it as a playlist. Tracks from the library '
            'and the queue add with the playlist button beside each one.',
            style: T.body2,
          ),
        ),
      Flexible(
        child: ReorderableListView(
          shrinkWrap: true,
          buildDefaultDragHandles: _filter.isEmpty,
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
          onReorderItem: store.move,
          children: [for (final p in shown) _playlistTile(context, p)],
        ),
      ),
    ]);
  }

  Widget _playlistTile(BuildContext context, Playlist p) {
    final lib = widget.services.library;
    final paths = {for (final t in p.tracks) if (LibraryPlayback.pathOf(t.uri) case final String s) s};
    final offlineDone = lib == null ? 0 : paths.where(lib.cached.value.contains).length;
    final fetching = lib != null && paths.any(lib.fetching.value.contains);
    final playingThis = player.source == p.name && player.hasTrack;
    return ListTile(
      key: ValueKey('playlist-${p.id}'),
      contentPadding: const EdgeInsets.only(left: 12, right: 4),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(color: playingThis ? C.greenBg : C.surface, borderRadius: BorderRadius.circular(10)),
        child: Icon(playingThis ? Icons.graphic_eq_rounded : Icons.queue_music_rounded,
            color: playingThis ? C.greenBright : C.text2, size: 20),
      ),
      title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.w500(T.body2)),
      subtitle: Text(
        [
          if (p.fromHold) 'from hold',
          _count(p.tracks.length),
          if (p.keepOffline) fetching ? 'saving to phone $offlineDone/${paths.length}' : 'on phone $offlineDone/${paths.length}',
        ].join(' · '),
        style: T.tiny.copyWith(color: p.keepOffline ? C.green : C.text3),
      ),
      onTap: () => setState(() => _open = p.id),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          key: ValueKey('playlist-play-${p.id}'),
          tooltip: 'Play',
          icon: const Icon(Icons.play_circle_fill_rounded, color: C.greenBright, size: 28),
          onPressed: () => _play(p),
        ),
        PopupMenuButton<String>(
          tooltip: 'More',
          onSelected: (a) => _menu(p, a),
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'queue', child: Text('Add to the queue')),
            PopupMenuItem(value: 'offline', child: Text(p.keepOffline ? 'Stop keeping on phone' : 'Keep on phone')),
            if (!p.fromHold) const PopupMenuItem(value: 'rename', child: Text('Rename')),
            const PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
            if (!p.fromHold) const PopupMenuItem(value: 'delete', child: Text('Delete')),
          ],
        ),
      ]),
    );
  }

  Widget _detail(BuildContext context, Playlist p) {
    final lib = widget.services.library;
    return Column(key: ValueKey('playlist-detail-${p.id}'), mainAxisSize: MainAxisSize.min, children: [
      _header(
        context,
        onBack: () => setState(() => _open = null),
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(p.name, style: T.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(_count(p.tracks.length), style: T.tiny.copyWith(color: C.text3)),
        ]),
        actions: [
          IconButton(
            tooltip: 'Rename',
            icon: const Icon(Icons.edit_rounded, size: 20),
            onPressed: () => _menu(p, 'rename'),
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
        child: Row(children: [
          Expanded(
            child: FilledButton.icon(
              key: ValueKey('playlist-detail-play-${p.id}'),
              onPressed: p.tracks.isEmpty ? null : () => _play(p),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Play'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: p.tracks.length < 2 ? null : () => _play(p, shuffle: true),
              icon: const Icon(Icons.shuffle_rounded),
              label: const Text('Shuffle'),
            ),
          ),
        ]),
      ),
      SwitchListTile(
        dense: true,
        key: ValueKey('playlist-offline-${p.id}'),
        title: const Text('Keep on phone'),
        subtitle: Text('Downloads every hold file in this list and never clears it to make room.', style: T.tiny),
        value: p.keepOffline,
        onChanged: (v) => store.setKeepOffline(p.id, v),
      ),
      if (p.tracks.isEmpty)
        Padding(
          padding: const EdgeInsets.all(20),
          child: Text('Empty. Add tracks from the queue or the library with the playlist button.', style: T.body2),
        ),
      Flexible(
        child: ReorderableListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          onReorderItem: (a, b) => store.reorder(p.id, a, b),
          children: [
            for (var i = 0; i < p.tracks.length; i++)
              ListTile(
                key: ValueKey('pl-${p.id}-${p.tracks[i].id}'),
                dense: true,
                leading: Text('${i + 1}', style: T.monoSmall.copyWith(color: C.text3)),
                title: Text(p.tracks[i].title, maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () => _play(p, start: i),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (lib?.isCachedUri(p.tracks[i].uri) ?? false)
                    const Icon(Icons.offline_pin_rounded, size: 16, color: C.green),
                  IconButton(
                    icon: const Icon(Icons.queue_rounded, size: 18),
                    tooltip: 'Play next',
                    onPressed: () => player.playNext(p.tracks[i]),
                  ),
                  IconButton(
                    icon: const Icon(Icons.remove_circle_outline_rounded, size: 18),
                    tooltip: 'Remove from the playlist',
                    onPressed: () => store.removeAt(p.id, i),
                  ),
                ]),
              ),
          ],
        ),
      ),
    ]);
  }
}

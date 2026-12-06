/// BI26112902: playlists for the Console player.
///
/// Sconl, 29 Nov 2026: "powerful playlist creation and management and selection features, and to be able to play
/// the next media in the queue." A playlist is a named, ordered list of tracks. Playing one replaces the queue with
/// it; a playlist marked "Keep on phone" has every hold file in it downloaded into the app's private cache and never
/// evicted (BI26112901). Stored on the phone with the player's own key/value store, so it works offline.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'console_mode.dart';
import 'console_player.dart';

class Playlist {
  Playlist({required this.id, required this.name, List<ConsoleTrack>? tracks, this.keepOffline = false, int? updatedMs})
      : tracks = tracks ?? [],
        updatedMs = updatedMs ?? DateTime.now().millisecondsSinceEpoch;

  final String id;
  String name;
  final List<ConsoleTrack> tracks;
  bool keepOffline;
  int updatedMs;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'keepOffline': keepOffline,
        'updatedMs': updatedMs,
        'tracks': [for (final t in tracks) t.toJson()],
      };

  static Playlist? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], name = j['name'];
    if (id is! String || name is! String) return null;
    return Playlist(
      id: id,
      name: name,
      keepOffline: j['keepOffline'] == true,
      updatedMs: j['updatedMs'] is int ? j['updatedMs'] as int : null,
      tracks: [
        for (final t in (j['tracks'] is List ? j['tracks'] as List : const []))
          if (ConsoleTrack.fromJson(t) case final ConsoleTrack ct) ct,
      ],
    );
  }
}

class PlaylistStore extends ChangeNotifier {
  PlaylistStore(this._store, {String Function()? newId}) : _newId = newId ?? _defaultId;

  final ConsoleKeyValue _store;
  final String Function() _newId;
  static const _key = 'console.playlists';

  final List<Playlist> playlists = [];
  bool _loaded = false;

  /// Called whenever the set of tracks to keep on the phone may have changed.
  void Function(Set<String> trackUris)? onKeepOfflineChanged;

  static String _defaultId() => 'pl-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final raw = await _store.read(_key);
    if (raw == null) return;
    try {
      final j = jsonDecode(raw);
      if (j is! List) return;
      playlists
        ..clear()
        ..addAll([for (final p in j) if (Playlist.fromJson(p) case final Playlist pl) pl]);
      notifyListeners();
      _announceOffline();
    } on FormatException {
      // A damaged list is not worth failing the player over.
    }
  }

  Playlist? byId(String id) {
    for (final p in playlists) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Every track uri in a "Keep on phone" playlist.
  Set<String> get keepOfflineUris => {
        for (final p in playlists)
          if (p.keepOffline) for (final t in p.tracks) t.uri,
      };

  /// BI26120614: one playlist per music folder, id `folder:<path>`, kept on the phone so it plays offline. Its tracks
  /// follow the folder; its name is set once and Sconl may rename it. Playlists he made himself are never touched.
  Future<int> syncFolders(Map<String, List<ConsoleTrack>> byFolder) async {
    var changed = 0;
    for (final e in byFolder.entries) {
      final id = 'folder:${e.key}';
      final p = byId(id);
      if (p == null) {
        playlists.add(Playlist(id: id, name: folderName(e.key), tracks: [...e.value], keepOffline: true));
        changed++;
      } else if (p.tracks.map((t) => t.id).join('|') != e.value.map((t) => t.id).join('|')) {
        p.tracks
          ..clear()
          ..addAll(e.value);
        p.updatedMs = DateTime.now().millisecondsSinceEpoch;
        changed++;
      }
    }
    if (changed > 0) await _changed(null);
    return changed;
  }

  /// The display name for a folder playlist (set by the library layer).
  static String Function(String folder) folderName = (f) => f.split('/').last;

  Future<Playlist> create(String name, {List<ConsoleTrack> tracks = const []}) async {
    final p = Playlist(id: _newId(), name: _clean(name), tracks: [...tracks]);
    playlists.insert(0, p);
    await _changed(p);
    return p;
  }

  Future<void> rename(String id, String name) async {
    final p = byId(id);
    if (p == null) return;
    p.name = _clean(name);
    await _changed(p);
  }

  Future<void> delete(String id) async {
    playlists.removeWhere((p) => p.id == id);
    await _changed(null);
  }

  Future<void> duplicate(String id) async {
    final p = byId(id);
    if (p == null) return;
    await create('${p.name} copy', tracks: p.tracks);
  }

  /// Adds [t] at the end; a track already in the playlist is left where it is. Returns false when it was there.
  Future<bool> add(String id, ConsoleTrack t) async {
    final p = byId(id);
    if (p == null || p.tracks.any((x) => x.id == t.id)) return false;
    p.tracks.add(ConsoleTrack(id: t.id, title: t.title, uri: t.uri, isFile: t.isFile));
    await _changed(p);
    return true;
  }

  Future<void> removeAt(String id, int i) async {
    final p = byId(id);
    if (p == null || i < 0 || i >= p.tracks.length) return;
    p.tracks.removeAt(i);
    await _changed(p);
  }

  /// [to] is the final index, as `ReorderableListView.onReorderItem` reports it.
  Future<void> reorder(String id, int from, int to) async {
    final p = byId(id);
    if (p == null || from < 0 || from >= p.tracks.length) return;
    final t = p.tracks.removeAt(from);
    p.tracks.insert(to.clamp(0, p.tracks.length), t);
    await _changed(p);
  }

  Future<void> setKeepOffline(String id, bool keep) async {
    final p = byId(id);
    if (p == null) return;
    p.keepOffline = keep;
    await _changed(p);
  }

  /// Moves a playlist in the list (most used first, or however Sconl orders them).
  Future<void> move(int from, int to) async {
    if (from < 0 || from >= playlists.length) return;
    final p = playlists.removeAt(from);
    playlists.insert(to.clamp(0, playlists.length), p);
    await _changed(null);
  }

  static String _clean(String name) {
    final n = name.trim();
    return n.isEmpty ? 'Untitled playlist' : n;
  }

  Future<void> _changed(Playlist? p) async {
    if (p != null) p.updatedMs = DateTime.now().millisecondsSinceEpoch;
    notifyListeners();
    await _store.write(_key, jsonEncode([for (final p in playlists) p.toJson()]));
    _announceOffline();
  }

  void _announceOffline() => onKeepOfflineChanged?.call(keepOfflineUris);
}

/// Plays [p] from [start]: the queue becomes the playlist.
Future<void> playPlaylist(ConsolePlayer player, Playlist p, {int start = 0, bool shuffle = false}) async {
  if (p.tracks.isEmpty) return;
  await player.replaceQueue(p.tracks, start: start, shuffle: shuffle, source: p.name);
}

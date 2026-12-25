/// BI26092648: the Console card's player, recorder and mode, built once per app.
///
/// They have to outlive the card: the card leaves the tree when the Command tab
/// does, and playback or a recording must carry on. So they hang off the app's
/// services rather than the widget, and are created on first use, which keeps a
/// plain launch (and every test that never opens Player or Recorder) off the
/// audio and microphone plugins.
library;

import '../data/analytics.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueNotifier, visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../api/client.dart' show ApiException;
import '../app_scope.dart';
import '../data/audio_library.dart';
import '../data/db.dart';
import 'audio_backends.dart';
import 'console_mode.dart';
import 'console_player.dart';
import 'console_recorder.dart';
import 'playlists.dart';

/// The snapshot table as a small key/value store.
class SnapshotKeyValue implements ConsoleKeyValue {
  SnapshotKeyValue(this._db);
  final AppDb _db;

  @override
  Future<String?> read(String key) async {
    final s = await _db.getSnapshot(key);
    final v = s?.$1;
    return v is String ? v : null;
  }

  @override
  Future<void> write(String key, String value) => _db.putSnapshot(key, value);
}

class ConsoleServices {
  ConsoleServices._(this.mode, this.player, this.recorder, this.store);

  @visibleForTesting
  factory ConsoleServices.forTesting({
    required ConsoleModeController mode,
    required ConsolePlayer player,
    required ConsoleRecorder recorder,
    required ConsoleKeyValue store,
    PlaylistStore? playlists,
  }) {
    final s = ConsoleServices._(mode, player, recorder, store);
    _playlistsOf[s] = playlists;
    return s;
  }

  final ConsoleModeController mode;
  final ConsolePlayer player;
  final ConsoleRecorder recorder;
  final ConsoleKeyValue store;

  /// BI26112902: saved playlists, built with the services.
  PlaylistStore? get playlists => _playlistsOf[this];
  static final Expando<PlaylistStore> _playlistsOf = Expando<PlaylistStore>('PlaylistStore');

  /// The library source and its offline cache, set when built by [of].
  LibraryPlayback? get library => _libraryOf[this];
  static final Expando<LibraryPlayback> _libraryOf = Expando<LibraryPlayback>('LibraryPlayback');

  static final Expando<ConsoleServices> _byApp = Expando<ConsoleServices>('ConsoleServices');

  static ConsoleServices of(AppServices services) {
    final existing = _byApp[services];
    if (existing != null) return existing;
    final store = SnapshotKeyValue(services.db);
    final player = ConsolePlayer(JustAudioBackend.new, store, fadeIn: const Duration(seconds: 3));
    final library = LibraryPlayback(SplitLibrarySource(music: HoldLibrarySource(services.api), other: MediaEngineSource(services.api)), store);
    player.resolver = library.resolve;
    // BI26112929: the quick-settings media tile follows the player.
    player.addListener(() => MediaTileReporter.instance.report(player));
    // BI26112930: listening time, by the second, and each track started.
    var wasPlaying = false;
    String? lastTrack;
    player.addListener(() {
      if (player.playing && !wasPlaying) Analytics.instance.start('listen');
      if (!player.playing && wasPlaying) Analytics.instance.stop('listen');
      wasPlaying = player.playing;
      final id = player.current?.id;
      if (player.playing && id != null && id != lastTrack) {
        lastTrack = id;
        Analytics.instance.count('listen.track');
        if (player.muted) Analytics.instance.count('listen.muted');
      }
    });
    final recorder = ConsoleRecorder(
      makeBackend: RecordBackend.new,
      newFilePath: (id) async {
        final dir = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'recordings'));
        if (!await dir.exists()) await dir.create(recursive: true);
        return p.join(dir.path, '$id.m4a');
      },
      readBytes: (path) async => Uint8List.fromList(await File(path).readAsBytes()),
      deleteFile: (path) async {
        final f = File(path);
        if (await f.exists()) await f.delete();
      },
      enqueue: services.outbox.enqueue,
      store: store,
    );
    final created = ConsoleServices._(ConsoleModeController(store), player, recorder, store);
    _byApp[services] = created;
    _libraryOf[created] = library;
    final playlists = PlaylistStore(store)..onKeepOfflineChanged = (uris) => library.keepOffline(uris);
    _playlistsOf[created] = playlists;
    return created;
  }

  /// Restores the remembered mode and queue; safe to call more than once.
  Future<void> restore() async {
    await mode.restore();
    await player.restore();
    await playlists?.load();
  }

  /// Authorization headers for a hub audio URL.
  static Map<String, String>? bearer(String token) => token.isEmpty ? null : {'Authorization': 'Bearer $token'};

  /// Decodes a stored JSON list defensively (used by tests of the snapshot store).
  static List<dynamic> decodeList(String? raw) {
    if (raw == null) return const [];
    try {
      final j = jsonDecode(raw);
      return j is List ? j : const [];
    } on FormatException {
      return const [];
    }
  }
}


/// BI26101807: resolves library tracks to something playable and keeps what was played on the phone, up to 200 MB,
/// least recently played dropped first. The first play streams; the download runs beside it, so the next play of the
/// same file opens the cached copy and works offline.
class LibraryPlayback {
  LibraryPlayback(this.source, this._store);
  final AudioLibrarySource source;
  final ConsoleKeyValue _store;
  static const _key = 'console.audiocache';
  AudioCacheIndex? _index;
  final Set<String> _downloading = {};

  /// BI26112901: hold paths that stay on the phone (every file in a "Keep on phone" playlist).
  Set<String> _keep = {};

  /// Paths downloaded on the phone right now; the queue and playlists mark these as offline.
  final ValueNotifier<Set<String>> cached = ValueNotifier(<String>{});

  /// Paths being fetched for "Keep on phone".
  final ValueNotifier<Set<String>> fetching = ValueNotifier(<String>{});

  /// BI26121512: the most "Keep on phone" may hold, set in Settings (default 2 GB). It sits outside the 200 MB played
  /// cache: kept files are never evicted, and past this limit no more are fetched.
  static const keepCapKey = 'console.keepCapBytes';
  static const defaultKeepCap = 2 * 1024 * 1024 * 1024;
  int keepCapBytes = defaultKeepCap;
  bool _capLoaded = false;

  /// True when the last "Keep on phone" pass stopped at the limit; the playlists card says so.
  final ValueNotifier<bool> keepCapReached = ValueNotifier(false);

  Future<int> loadKeepCap() async {
    if (_capLoaded) return keepCapBytes;
    _capLoaded = true;
    try {
      final v = int.tryParse(await _store.read(keepCapKey) ?? '');
      if (v != null && v > 0) keepCapBytes = v;
    } catch (_) {}
    return keepCapBytes;
  }

  Future<void> setKeepCap(int bytes) async {
    keepCapBytes = bytes;
    _capLoaded = true;
    await _store.write(keepCapKey, '$bytes');
    keepOffline({for (final k in _keep) '$mediaUriPrefix$k'});
  }

  /// Bytes the kept files take on the phone now.
  Future<int> keptBytes() async {
    var n = 0;
    for (final k in _keep) {
      final f = await _fileFor(k);
      if (await f.exists()) n += await f.length();
    }
    return n;
  }

  static String? pathOf(String uri) => uri.startsWith(mediaUriPrefix) ? uri.substring(mediaUriPrefix.length) : null;

  bool isCachedUri(String uri) {
    final p = pathOf(uri);
    return p == null ? uri.startsWith('/') : cached.value.contains(p);
  }

  /// Bytes the audio cache holds.
  Future<int> bytesUsed() async => (await _idx()).totalBytes;

  /// Called by the playlist store: these uris stay on the phone. Missing ones are downloaded one after another.
  Future<void> keepOffline(Set<String> uris) async {
    _keep = {for (final u in uris) if (pathOf(u) case final String p) p};
    final idx = await _idx();
    _publishCached(idx);
    await loadKeepCap();
    var used = await keptBytes();
    keepCapReached.value = false;
    for (final path in _keep) {
      final f = await _fileFor(path);
      if (idx.has(path) && await f.exists()) continue;
      if (used >= keepCapBytes) {
        keepCapReached.value = true;
        break;
      }
      if (!_downloading.add(path)) continue;
      fetching.value = {...fetching.value, path};
      try {
        final s = await source.streamFor(path);
        await _cache(path, s.url, f, s.headers, true);
        if (await f.exists()) used += await f.length();
      } catch (_) {
        _downloading.remove(path);
      } finally {
        fetching.value = {...fetching.value}..remove(path);
      }
    }
  }

  /// Empties the cache except what is kept on the phone.
  Future<void> clearUnkept() async {
    final idx = await _idx();
    for (final k in idx.keys) {
      if (_keep.contains(k)) continue;
      final f = await _fileFor(k);
      if (await f.exists()) await f.delete();
      idx.remove(k);
    }
    _publishCached(idx);
    await _save();
  }

  void _publishCached(AudioCacheIndex idx) => cached.value = idx.keys.toSet();

  Future<AudioCacheIndex> _idx() async {
    if (_index != null) return _index!;
    try {
      final raw = await _store.read(_key);
      _index = AudioCacheIndex.fromJson(raw == null ? null : jsonDecode(raw));
    } catch (_) {
      _index = AudioCacheIndex();
    }
    _publishCached(_index!);
    return _index!;
  }

  // FNV-1a: String.hashCode is not promised to survive a restart, and the cache must find its files again.
  static String _stableHash(String v) {
    var h = 0x811c9dc5;
    for (final c in v.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return h.toRadixString(16);
  }

  Future<File> _fileFor(String path) async {
    final dir = Directory(p.join((await getApplicationSupportDirectory()).path, 'audio-cache'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return File(p.join(dir.path, '${_stableHash(path)}${p.extension(path)}'));
  }

  Future<ConsoleTrack> resolve(ConsoleTrack t) async {
    if (!t.uri.startsWith(mediaUriPrefix)) return t;
    final path = t.uri.substring(mediaUriPrefix.length);
    final idx = await _idx();
    final f = await _fileFor(path);
    if (idx.has(path) && await f.exists()) {
      idx.touch(path, await f.length(), keep: _keep);
      await _save();
      return ConsoleTrack(id: t.id, title: t.title, uri: f.path, isFile: true);
    }
    final ({String url, Map<String, String>? headers}) s;
    try {
      s = await source.streamFor(path);
    } on ApiException catch (e) {
      throw PlayFailure(e.status == 0 || e.status == 502 ? 'hold could not be reached. ${e.message}'.trim() : e.message);
    }
    if (_downloading.add(path)) _cache(path, s.url, f, s.headers);
    return ConsoleTrack(id: t.id, title: t.title, uri: s.url, headers: s.headers);
  }

  Future<void> _cache(String path, String url, File f, [Map<String, String>? headers, bool alreadyMarked = false]) async {
    try {
      // The same headers as the stream (BI26112001: hold's file route needs the app's session).
      final res = await http.Client().send(http.Request('GET', Uri.parse(url))..headers.addAll(headers ?? const {}));
      if (res.statusCode != 200) return;
      final part = File('${f.path}.part');
      final sink = part.openWrite();
      await res.stream.pipe(sink);
      await part.rename(f.path);
      final idx = await _idx();
      for (final gone in idx.touch(path, await f.length(), keep: _keep)) {
        final g = await _fileFor(gone);
        if (await g.exists()) await g.delete();
      }
      _publishCached(idx);
      await _save();
    } catch (_) {
      // A failed cache fill only means the next play streams again.
      if (await f.exists()) await f.delete();
    } finally {
      _downloading.remove(path);
    }
  }

  Future<void> _save() async {
    try {
      await _store.write(_key, jsonEncode((await _idx()).toJson()));
    } catch (_) {}
  }
}

/// 5 Dec 2026 (Sconl's note on the Hub player): video plays inside the player card's own rectangle, goes full screen,
/// and pops out to a floating window (picture in picture) when he leaves the app, like YouTube. One controller serves
/// all three, so nothing restarts when the view changes.
///
/// Videos are kept on the phone the first time they are played: the first play streams while a copy downloads beside
/// it into app-private storage, and every later play opens the copy (offline too).
library;

import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha1;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import '../api/client.dart' show ApiException;
import '../data/hold_media.dart';
import 'console_player.dart';

/// Videos kept on the phone, oldest dropped first past [maxBytes].
class VideoCache {
  VideoCache._();
  static final instance = VideoCache._();

  static const maxBytes = 3 * 1024 * 1024 * 1024; // 3 GB
  Directory? _dir;
  final Set<String> _downloading = {};

  /// Paths kept on the phone right now (the queue marks them).
  final ValueNotifier<Set<String>> cached = ValueNotifier(<String>{});

  Future<Directory> _root() async {
    final d = _dir ??= Directory('${(await getApplicationSupportDirectory()).path}/video-cache');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  String _name(String path) {
    final ext = path.contains('.') ? path.substring(path.lastIndexOf('.')).toLowerCase() : '.mp4';
    final safeExt = RegExp(r'^\.[a-z0-9]{1,5}$').hasMatch(ext) ? ext : '.mp4';
    return '${sha1.convert(path.codeUnits)}$safeExt';
  }

  Future<File?> file(String path) async {
    if (kIsWeb) return null;
    final f = File('${(await _root()).path}/${_name(path)}');
    if (await f.exists() && await f.length() > 0) {
      unawaited(f.setLastModified(DateTime.now()).catchError((_) {}));
      return f;
    }
    return null;
  }

  Future<void> refresh() async {
    if (kIsWeb) return;
    try {
      final names = await (await _root()).list().where((e) => e is File && !e.path.endsWith('.part')).map((e) => e.path.split('/').last).toSet();
      cached.value = names;
    } catch (_) {}
  }

  bool isCached(String path) => cached.value.contains(_name(path));

  /// Downloads [path] beside the stream. Quiet on failure: the next play simply streams again.
  Future<void> keep(HoldMediaApi media, String path) async {
    if (kIsWeb || !_downloading.add(path)) return;
    final client = http.Client();
    try {
      final root = await _root();
      final out = File('${root.path}/${_name(path)}');
      if (await out.exists()) return;
      final part = File('${out.path}.part');
      final res = await client.send(http.Request('GET', Uri.parse(media.fileUrl(path)))..headers.addAll(media.headers));
      if (res.statusCode != 200) return;
      final sink = part.openWrite();
      await res.stream.pipe(sink);
      await part.rename(out.path);
      await _trim(root);
      await refresh();
    } catch (_) {
      // A failed copy costs nothing; the next play streams.
    } finally {
      client.close();
      _downloading.remove(path);
    }
  }

  Future<void> _trim(Directory root) async {
    final files = await root.list().where((e) => e is File && !e.path.endsWith('.part')).cast<File>().toList();
    var total = 0;
    final stats = <(File, FileStat)>[];
    for (final f in files) {
      final st = await f.stat();
      total += st.size;
      stats.add((f, st));
    }
    stats.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
    for (final (f, st) in stats) {
      if (total <= maxBytes) break;
      try {
        await f.delete();
        total -= st.size;
      } catch (_) {}
    }
  }
}

/// The one video playing in the card.
class CardVideo extends ChangeNotifier {
  CardVideo._() {
    _pip.setMethodCallHandler((call) async {
      if (call.method == 'pipChanged') {
        inPip = call.arguments == true;
        notifyListeners();
      }
      return null;
    });
  }
  static final instance = CardVideo._();
  static const _pip = MethodChannel('isconl/pip');

  VideoPlayerController? controller;
  String? trackId;
  String? error;
  bool opening = false;
  bool inPip = false;
  bool fullscreen = false;

  /// What to do when the video ends (the player moves on through its queue).
  VoidCallback? onEnded;
  bool _endedSent = false;

  bool get playing => controller?.value.isPlaying ?? false;

  /// Opens [track] (a hold video) unless it is already the one open.
  Future<void> open(ConsoleTrack track, HoldMediaApi media, {bool autoplay = true}) async {
    if (trackId == track.id && controller != null) return;
    await close();
    trackId = track.id;
    error = null;
    opening = true;
    notifyListeners();
    try {
      final kept = await VideoCache.instance.file(track.uri);
      VideoPlayerController c;
      if (kept != null) {
        c = VideoPlayerController.file(kept);
      } else {
        await media.ensureOpen(track.uri);
        c = VideoPlayerController.networkUrl(Uri.parse(media.fileUrl(track.uri)), httpHeaders: media.headers);
        unawaited(VideoCache.instance.keep(media, track.uri));
      }
      if (trackId != track.id) {
        await c.dispose();
        return;
      }
      controller = c;
      _endedSent = false;
      c.addListener(_tick);
      await c.initialize();
      if (trackId != track.id) return;
      if (autoplay) await c.play();
      await _setAutoPip();
    } on ApiException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'This video could not be played.';
    } finally {
      opening = false;
      notifyListeners();
    }
  }

  bool _wasPlaying = false;
  void _tick() {
    final v = controller?.value;
    if (v == null) return;
    if (v.isPlaying != _wasPlaying) {
      _wasPlaying = v.isPlaying;
      unawaited(_setAutoPip());
      notifyListeners();
    }
    final ended = v.isInitialized && v.duration > Duration.zero && v.position >= v.duration && !v.isPlaying && !v.isLooping;
    if (ended && !_endedSent) {
      _endedSent = true;
      onEnded?.call();
    }
  }

  Future<void> _setAutoPip() async {
    if (kIsWeb || !Platform.isAndroid) return;
    final v = controller?.value;
    final size = v?.size ?? Size.zero;
    try {
      await _pip.invokeMethod<bool>('setAuto', {
        'on': playing,
        'w': size.width > 0 ? size.width.round() : 16,
        'h': size.height > 0 ? size.height.round() : 9,
      });
    } catch (_) {}
  }

  Future<void> enterPip() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _pip.invokeMethod<bool>('enter');
    } catch (_) {}
  }

  Future<void> toggle() async {
    final c = controller;
    if (c == null) return;
    if (c.value.isPlaying) {
      await c.pause();
    } else {
      if (c.value.position >= c.value.duration && c.value.duration > Duration.zero) await c.seekTo(Duration.zero);
      await c.play();
    }
  }

  Future<void> pause() async => controller?.pause();

  Future<void> close() async {
    final c = controller;
    controller = null;
    trackId = null;
    _wasPlaying = false;
    if (c != null) {
      c.removeListener(_tick);
      await c.dispose();
    }
    await _setAutoPip();
    notifyListeners();
  }
}

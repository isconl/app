/// BI26092648: the Console card's Player mode.
///
/// A small queue player. The ring shows the timeline, the centre plays and
/// pauses, and what was playing is remembered so the next launch continues
/// where it left off. The audio engine sits behind [AudioBackend] so the logic
/// here is tested without a device; `just_audio` is the real one
/// (`audio_backends.dart`).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'console_mode.dart';
import 'ring_math.dart';

/// BI26112001: a resolver failure with a reason the person should see (hold unreachable, still fetching, sealed).
class PlayFailure implements Exception {
  const PlayFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// One thing in the queue. [uri] is a URL or, when [isFile], a local path.
class ConsoleTrack {
  const ConsoleTrack({required this.id, required this.title, required this.uri, this.isFile = false, this.headers, this.video = false});

  final String id;
  final String title;
  final String uri;
  final bool isFile;
  final Map<String, String>? headers;

  /// 5 Dec 2026: a video from hold ([uri] is its hold path). It plays in the card's own rectangle, not through audio.
  final bool video;

  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'uri': uri, 'isFile': isFile, if (video) 'video': true};

  /// Request headers are never persisted: a bearer token does not belong in a snapshot.
  static ConsoleTrack? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], title = j['title'], uri = j['uri'];
    if (id is! String || title is! String || uri is! String) return null;
    return ConsoleTrack(id: id, title: title, uri: uri, isFile: j['isFile'] == true, video: j['video'] == true);
  }
}

/// The audio engine, reduced to what the card needs.
abstract class AudioBackend {
  Stream<Duration> get positionStream;
  Stream<Duration?> get durationStream;
  Stream<bool> get playingStream;
  Stream<void> get completedStream;

  /// Loads a track, returning its length when known.
  Future<Duration?> load(ConsoleTrack track);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setSpeed(double speed);

  /// BI26112929: 0 (silent) to 1 (full). Mute and the fade-in both go through this.
  Future<void> setVolume(double volume);
  Future<void> dispose();
}

/// 5 Dec 2026: a backend that can say when it is buffering (the card shows the loading animation then, not a
/// pause button over silence). Optional, so test fakes need not implement it.
abstract class BufferingAudio {
  Stream<bool> get bufferingStream;
}

/// BI26112929: what happens when a track ends. Cycled by the repeat button beside the speed chip:
/// off (stop at the end of the queue), all (loop the queue), one (loop this track), shuffle (a random next track,
/// never the same one twice running).
enum LoopMode { off, all, one, shuffle }

/// The volume steps of a fade-in: [steps] values rising from near silence to [to], eased so the first second is
/// quiet. Pure, so it is tested without a clock.
List<double> fadeInSteps(double to, int steps) => [
      for (var i = 1; i <= steps; i++) to * (i / steps) * (i / steps),
    ];

class ConsolePlayer extends ChangeNotifier {
  ConsolePlayer(this._makeBackend, this._store, {this.fadeIn = Duration.zero, math.Random? random}) : _random = random ?? math.Random();

  /// BI26112929: how long a start takes to reach full volume. Zero in tests; the app passes 3 seconds.
  final Duration fadeIn;
  final math.Random _random;

  final AudioBackend Function() _makeBackend;
  final ConsoleKeyValue _store;

  /// Turns a stored track into one the backend can open right now (a library track's "media:" uri becomes a fresh
  /// streaming url, or a cached file). Null means tracks load as they are.
  Future<ConsoleTrack> Function(ConsoleTrack)? resolver;

  static const speeds = <double>[1.0, 1.25, 1.5, 2.0];
  static const skipBack = Duration(seconds: 15);
  static const skipForward = Duration(seconds: 30);
  static const _key = 'console.player';

  AudioBackend? _backend;
  final List<StreamSubscription<dynamic>> _subs = [];

  final List<ConsoleTrack> queue = [];
  int index = -1;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  bool playing = false;
  bool loading = false;

  /// 5 Dec 2026: the engine is waiting for data (a stream starting, a seek into an unfetched part).
  bool buffering = false;

  /// Loading or buffering: the card shows its loading animation, never a play or pause it cannot keep.
  bool get busy => loading || buffering;

  /// Sound is actually coming out: playing, not waiting for data, not muted.
  bool get audible => playing && !busy && !muted;

  /// Whether the current video should start as soon as it opens (false after a restore, so a launch is silent).
  bool videoAutoplay = false;

  /// The current item is a video.
  bool get onVideo => current?.video ?? false;

  /// Each load takes a ticket; a load overtaken by a newer one (a fast next, next, next) drops its result quietly.
  int _loadTicket = 0;
  double speed = 1.0;
  String? error;

  ConsoleTrack? get current => index >= 0 && index < queue.length ? queue[index] : null;
  double get fraction => fractionOfPosition(position, duration);
  bool get hasTrack => current != null;

  // ---- queue ----

  Future<void> addToQueue(ConsoleTrack t, {bool playNow = false}) async {
    final existing = queue.indexWhere((q) => q.id == t.id);
    if (existing >= 0) {
      if (playNow) await playAt(existing);
      return;
    }
    queue.add(t);
    notifyListeners();
    if (playNow || index < 0) await playAt(queue.length - 1, autoplay: playNow);
    await _persist();
  }

  /// Puts [t] right after the current track (long-press "play next"); a track already queued moves there.
  Future<void> playNext(ConsoleTrack t) async {
    final playingId = current?.id;
    queue.removeWhere((q) => q.id == t.id && q.id != playingId);
    final at = index < 0 ? queue.length : (queue.indexWhere((q) => q.id == playingId) + 1).clamp(0, queue.length);
    queue.insert(at, t);
    if (playingId != null) index = queue.indexWhere((q) => q.id == playingId);
    notifyListeners();
    if (playingId == null) await playAt(queue.indexWhere((q) => q.id == t.id), autoplay: false);
    await _persist();
  }

  Future<void> removeAt(int i) async {
    if (i < 0 || i >= queue.length) return;
    final wasCurrent = i == index;
    queue.removeAt(i);
    if (queue.isEmpty) {
      index = -1;
      await _stopBackend();
    } else if (wasCurrent) {
      index = i.clamp(0, queue.length - 1);
      await playAt(index, autoplay: playing);
    } else if (i < index) {
      index--;
    }
    notifyListeners();
    await _persist();
  }

  /// Moves a queue item to its final position (the index it will have afterwards,
  /// which is what `ReorderableListView.onReorderItem` reports).
  Future<void> reorder(int from, int to) async {
    if (from < 0 || from >= queue.length) return;
    final target = to.clamp(0, queue.length - 1);
    final playingId = current?.id;
    final item = queue.removeAt(from);
    queue.insert(target, item);
    if (playingId != null) index = queue.indexWhere((q) => q.id == playingId);
    notifyListeners();
    await _persist();
  }

  // ---- transport ----

  Future<void> playAt(int i, {bool autoplay = true}) async {
    if (i < 0 || i >= queue.length) return;
    final ticket = ++_loadTicket;
    index = i;
    position = Duration.zero;
    duration = Duration.zero;
    error = null;
    loading = true;
    notifyListeners();
    if (queue[i].video) {
      // A video plays in the card (CardVideo); the audio engine stands aside so the two never sound together.
      final b = _backend;
      if (b != null && playing) await b.pause();
      playing = false;
      loading = false;
      videoAutoplay = autoplay;
      notifyListeners();
      await _persist();
      return;
    }
    final b = _ensureBackend();
    try {
      final track = resolver == null ? queue[i] : await resolver!(queue[i]);
      if (ticket != _loadTicket) return; // a newer next or previous took over
      final d = await b.load(track);
      if (ticket != _loadTicket) return;
      duration = d ?? Duration.zero;
      await b.setSpeed(speed);
      if (autoplay) {
        await _startAudible(b);
      } else if (playing) {
        await b.pause();
      }
    } catch (e) {
      if (ticket != _loadTicket) return; // the engine interrupted this load for a newer one: not an error
      error = e is PlayFailure ? 'Could not play ${queue[i].title}: ${e.message}' : 'Could not play ${queue[i].title}.';
      playing = false;
    } finally {
      if (ticket == _loadTicket) {
        loading = false;
        notifyListeners();
      }
    }
    if (ticket == _loadTicket) await _persist();
  }

  /// Set by the card while a video is current: play and pause go to the video.
  Future<void> Function()? videoToggle;

  Future<void> togglePlay() async {
    final b = _backend;
    if (current == null) return;
    if (onVideo) {
      await videoToggle?.call();
      return;
    }
    if (b == null) {
      // Nothing is loaded yet (a fresh launch with a restored queue): open the
      // saved track at its saved position, then play.
      await _resumeLoaded();
      final fresh = _backend;
      if (fresh != null) await _startAudible(fresh);
      return;
    }
    if (playing) {
      _fadeToken++;
      await b.pause();
    } else {
      await _startAudible(b);
    }
  }

  /// Pauses if playing (a video starting elsewhere in the app stops the sound here).
  Future<void> pause() async {
    if (onVideo) {
      await videoPause?.call();
      return;
    }
    if (playing) await togglePlay();
  }

  /// Set by the card while a video is current.
  Future<void> Function()? videoPause;

  // ---- volume (BI26112929) ----

  /// Starts muted by default so nothing makes a sound on its own (at work, in a meeting). A tap unmutes; the setting
  /// [startMuted] decides what each launch begins with, and is remembered.
  bool startMuted = true;
  bool muted = true;
  int _fadeToken = 0;

  Future<void> toggleMute() => setMuted(!muted);

  Future<void> setMuted(bool v) async {
    muted = v;
    notifyListeners();
    final b = _backend;
    if (b == null) return;
    if (muted) {
      _fadeToken++;
      await b.setVolume(0);
    } else if (playing) {
      await _fade(b);
    }
  }

  Future<void> setStartMuted(bool v) async {
    startMuted = v;
    notifyListeners();
    await _persist();
  }

  /// Plays from silence and, when not muted, eases up to full volume over [fadeIn] so a start never startles.
  Future<void> _startAudible(AudioBackend b) async {
    _fadeToken++;
    await b.setVolume(muted || fadeIn > Duration.zero ? 0 : 1);
    await b.play();
    if (!muted) unawaited(_fade(b));
  }

  Future<void> _fade(AudioBackend b) async {
    final token = ++_fadeToken;
    if (fadeIn <= Duration.zero) {
      await b.setVolume(1);
      return;
    }
    const steps = 20;
    final gap = fadeIn ~/ steps;
    for (final v in fadeInSteps(1, steps)) {
      if (token != _fadeToken || muted || _backend != b) return;
      await b.setVolume(v);
      await Future<void>.delayed(gap);
    }
  }

  Future<void> skipBackward() => seekTo(position - skipBack);

  Future<void> skipForwardNow() => seekTo(position + skipForward);

  Future<void> seekTo(Duration p) async {
    final b = _backend;
    if (b == null || duration <= Duration.zero) return;
    final clamped = p < Duration.zero ? Duration.zero : (p > duration ? duration : p);
    position = clamped;
    notifyListeners();
    await b.seek(clamped);
  }

  /// A drag on the ring: a 0 to 1 fraction of the track.
  Future<void> seekFraction(double f) => seekTo(positionForFraction(f, duration));

  /// Cycles 1x, 1.25x, 1.5x, 2x.
  Future<void> cycleSpeed() async {
    final i = speeds.indexOf(speed);
    speed = speeds[(i + 1) % speeds.length];
    notifyListeners();
    await _backend?.setSpeed(speed);
    await _persist();
  }

  Future<void> next() async {
    if (repeat == LoopMode.shuffle && queue.length > 1) {
      var i = _random.nextInt(queue.length - 1);
      if (i >= index) i++;
      await playAt(i);
    } else if (index + 1 < queue.length) {
      await playAt(index + 1);
    } else if (repeatAll && queue.isNotEmpty) {
      await playAt(0);
    }
  }

  /// A track ran to its end: loop it under repeat-one, else move on as [next] does.
  Future<void> _onCompleted() async {
    if (repeat == LoopMode.one && current != null) {
      await playAt(index);
      return;
    }
    if (repeat == LoopMode.off && index + 1 >= queue.length) {
      // The end of the queue: stop, ready to play again from the top of this track.
      return;
    }
    await next();
  }

  /// BI26112902: back to the start of this track when more than 3 seconds in, else the track before.
  Future<void> previous() async {
    if (current == null) return;
    if (position > const Duration(seconds: 3) || index == 0) {
      if (index == 0 && position <= const Duration(seconds: 3) && repeatAll && queue.length > 1) {
        await playAt(queue.length - 1);
        return;
      }
      await seekTo(Duration.zero);
      return;
    }
    await playAt(index - 1);
  }

  /// 5 Dec 2026 (Sconl: "the buttons for next and previous, when pressed, should actually move to playing the next or
  /// previous media"): the item before, always (the restart-first rule of [previous] read as a dead button). At the top
  /// of the queue it wraps under repeat, else it restarts the first item.
  Future<void> previousItem() async {
    if (current == null) return;
    if (repeat == LoopMode.shuffle && queue.length > 1) {
      await next();
    } else if (index > 0) {
      await playAt(index - 1);
    } else if (repeatAll && queue.length > 1) {
      await playAt(queue.length - 1);
    } else if (onVideo) {
      await playAt(0);
    } else {
      await seekTo(Duration.zero);
    }
  }

  bool get hasNext => index + 1 < queue.length || (repeat != LoopMode.off && queue.length > 1) || (repeatAll && queue.isNotEmpty);
  bool get hasPrevious => current != null;

  /// BI26112929: off, all, one or shuffle.
  LoopMode repeat = LoopMode.off;

  /// Plays from the top again when the queue ends (repeat all, and shuffle, which never runs out).
  bool get repeatAll => repeat == LoopMode.all || repeat == LoopMode.shuffle;

  /// Where the queue came from ("Focus mix", a playlist's name), shown on the card. Null for a hand-built queue.
  String? source;

  /// Cycles off, all, one, shuffle.
  Future<void> toggleRepeat() async {
    repeat = LoopMode.values[(repeat.index + 1) % LoopMode.values.length];
    notifyListeners();
    await _persist();
  }

  /// The words the repeat button and the card show for the current mode.
  static String repeatLabel(LoopMode m) => switch (m) {
        LoopMode.off => 'Repeat off',
        LoopMode.all => 'Repeat all',
        LoopMode.one => 'Repeat one',
        LoopMode.shuffle => 'Shuffle',
      };

  /// BI26112902: the queue becomes [tracks] (a playlist), playing from [start]. [shuffle] mixes the order, keeping
  /// the chosen start first.
  Future<void> replaceQueue(List<ConsoleTrack> tracks, {int start = 0, bool shuffle = false, String? source, bool autoplay = true}) async {
    if (tracks.isEmpty) return;
    final list = [...tracks];
    var at = start.clamp(0, list.length - 1);
    if (shuffle) {
      final first = list.removeAt(at);
      list.shuffle();
      list.insert(0, first);
      at = 0;
    }
    queue
      ..clear()
      ..addAll(list);
    this.source = source;
    notifyListeners();
    await playAt(at, autoplay: autoplay);
  }

  /// Shuffles what is after the current track, keeping the current one playing.
  Future<void> shuffleUpcoming() async {
    if (index + 2 >= queue.length) return;
    final rest = queue.sublist(index + 1)..shuffle();
    queue
      ..removeRange(index + 1, queue.length)
      ..addAll(rest);
    notifyListeners();
    await _persist();
  }

  Future<void> clearQueue() async {
    queue.clear();
    index = -1;
    source = null;
    await _stopBackend();
    notifyListeners();
    await _persist();
  }

  // ---- remembering ----

  /// Brings back the queue and where it was, paused: a launch must not start sound.
  Future<void> restore() async {
    final raw = await _store.read(_key);
    if (raw == null) return;
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return;
      speed = (j['speed'] is num && speeds.contains((j['speed'] as num).toDouble())) ? (j['speed'] as num).toDouble() : 1.0;
      queue
        ..clear()
        ..addAll([
          for (final t in (j['queue'] is List ? j['queue'] as List : const []))
            if (ConsoleTrack.fromJson(t) case final ConsoleTrack ct) ct
        ]);
      final i = j['index'] is int ? j['index'] as int : -1;
      index = i >= 0 && i < queue.length ? i : (queue.isEmpty ? -1 : 0);
      position = Duration(milliseconds: j['positionMs'] is int ? j['positionMs'] as int : 0);
      final r = j['repeat'];
      repeat = r is String
          ? LoopMode.values.firstWhere((m) => m.name == r, orElse: () => LoopMode.off)
          : (j['repeatAll'] == true ? LoopMode.all : LoopMode.off);
      startMuted = j['startMuted'] is bool ? j['startMuted'] as bool : true;
      muted = startMuted;
      source = j['source'] is String ? j['source'] as String : null;
      notifyListeners();
    } on FormatException {
      // A damaged snapshot is not worth failing the card over.
    }
  }

  /// Opens the restored track at its saved position, paused, the first time play is pressed.
  Future<void> _resumeLoaded() async {
    final start = position;
    await playAt(index, autoplay: false);
    if (start > Duration.zero && duration > start) await seekTo(start);
  }

  Future<void> _persist() => _store.write(
      _key,
      jsonEncode({
        'queue': [for (final t in queue) t.toJson()],
        'index': index,
        'positionMs': position.inMilliseconds,
        'speed': speed,
        'repeat': repeat.name,
        'startMuted': startMuted,
        if (source != null) 'source': source,
      }));

  /// Saves where playback is; called on pause and when the card goes away.
  Future<void> savePosition() => _persist();

  // ---- backend wiring ----

  AudioBackend _ensureBackend() {
    final existing = _backend;
    if (existing != null) return existing;
    final b = _makeBackend();
    _backend = b;
    _subs
      ..add(b.positionStream.listen((p) {
        position = p;
        notifyListeners();
      }))
      ..add(b.durationStream.listen((d) {
        if (d != null) duration = d;
        notifyListeners();
      }))
      ..add(b.playingStream.listen((v) {
        final was = playing;
        playing = v;
        notifyListeners();
        if (was && !v) unawaited(_persist());
      }))
      ..add(b.completedStream.listen((_) {
        unawaited(_onCompleted());
      }));
    if (b is BufferingAudio) {
      _subs.add((b as BufferingAudio).bufferingStream.listen((v) {
        if (buffering == v) return;
        buffering = v;
        notifyListeners();
      }));
    }
    return b;
  }

  Future<void> _stopBackend() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await _backend?.dispose();
    _backend = null;
    playing = false;
    buffering = false;
    position = Duration.zero;
    duration = Duration.zero;
  }

  @override
  void dispose() {
    unawaited(_stopBackend());
    super.dispose();
  }
}

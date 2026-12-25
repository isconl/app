/// BI26092648: the Player and Recorder faces of the Console card.
///
/// Same layout as Progress: the 170 px ring, then a row under it. In Player the
/// ring is the timeline and the centre plays; in Recorder the ring is the
/// recording clock and the centre records. Theme tokens only; the recorder's red
/// is the same urgent tone Progress uses when a block is nearly over.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import 'package:cached_network_image/cached_network_image.dart';

import '../../console/card_video.dart';
import '../../data/hold_media.dart';
import 'global_fab.dart';

import '../../app_scope.dart';
import '../../console/console_lines.dart';
import '../../data/audio_library.dart';
import '../../util/fmt.dart' as fmt;
import 'common.dart' show MiniSpinner, toast, EmptyState, ErrorRetry;
import '../../console/console_mode.dart';
import '../../console/console_player.dart';
import '../../console/console_recorder.dart';
import '../../console/console_services.dart';
import '../../console/ring_math.dart';
import '../../theme.dart';
import 'hold_video.dart' show SpeakerIcon, clockOf;
import '../../console/playlists.dart';
import 'playlist_views.dart';
import '../views/media_view.dart' show MediaView;
import '../shell.dart' show SecondaryScreen;

const double kConsoleRingSize = 170;

/// The ring: a track, an arc, and (recording) a glow that follows the input level.
class ConsoleRingPainter extends CustomPainter {
  const ConsoleRingPainter({
    required this.fraction,
    required this.color,
    required this.dim,
    required this.fill,
    this.level = 0,
    this.laps = 0,
  });

  final double fraction;
  final Color color;
  final Color dim;
  final Color fill;

  /// 0 to 1 input level; draws a soft glow on the arc while it is above zero.
  final double level;

  /// Completed laps; each shows as a small tick above the ring.
  final int laps;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width / 2) - 10;
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = C.border
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6);

    final sweep = 2 * math.pi * fraction.clamp(0.0, 1.0);
    if (level > 0.02 && sweep > 0) {
      canvas.drawArc(
          rect,
          -math.pi / 2,
          sweep,
          false,
          Paint()
            ..color = color.withValues(alpha: 0.18 + 0.4 * level)
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 6 + 10 * level
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, 4 + 6 * level));
    }
    canvas.drawArc(
        rect,
        -math.pi / 2,
        sweep,
        false,
        Paint()
          ..shader = LinearGradient(colors: [dim, color]).createShader(rect)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 6);

    canvas.drawCircle(center, radius - 16, Paint()..color = fill);

    for (var i = 0; i < math.min(laps, 6); i++) {
      final x = center.dx - (math.min(laps, 6) - 1) * 4 + i * 8;
      canvas.drawCircle(Offset(x, center.dy - radius - 1), 1.8, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant ConsoleRingPainter old) =>
      old.fraction != fraction || old.color != color || old.level != level || old.laps != laps || old.fill != fill;
}

// ---- Shared layout (BI26101806) ----

/// Every face is the ring, a 10 px gap, then two lines: line 1 (13 px, w600, one line) and line 2 (11 px, one line).
/// The lines sit in fixed-height slots, so the card keeps the same height when you double-tap between faces.
class ConsoleFaceLayout extends StatelessWidget {
  const ConsoleFaceLayout({super.key, required this.ring, required this.line1, required this.line2, this.extra = const []});
  final Widget ring;
  final Widget line1;
  final Widget line2;

  /// Only for a face that needs more than two lines for a moment (the recorder's review step).
  final List<Widget> extra;

  static const double line1Height = 20;
  static const double line2Height = 26;

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Center(child: SizedBox(width: kConsoleRingSize, height: kConsoleRingSize, child: ring)),
      const SizedBox(height: 10),
      SizedBox(height: line1Height, child: Center(child: line1)),
      const SizedBox(height: 4),
      SizedBox(height: line2Height, child: Center(child: line2)),
      ...extra,
    ]);
  }
}

/// Line 1 of any face: 13 px, w600, one line, ellipsised.
Widget consoleLine1(String text, {Key? key, Color? color}) => Text(
      text,
      key: key,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: T.body.copyWith(fontWeight: FontWeight.w600, fontSize: 13, color: color),
    );

/// Line 2 of any face: 11 px, C.text2, one line.
Widget consoleLine2(String text, {Key? key}) => Text(
      text,
      key: key,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: T.monoSmall.copyWith(fontSize: 11, color: C.text2),
    );

// ---- Player ----

class PlayerFace extends StatelessWidget {
  const PlayerFace({super.key, required this.player, required this.services});
  final ConsolePlayer player;
  final ConsoleServices services;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final track = player.current;
        // 5 Dec 2026 (Sconl): the controls speak for themselves (no "repeat all" under them), the mute sits on the
        // card's title row, videos are picked in the queue and play in this card's own rectangle.
        final chips = Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
          Text('${clock(player.position)} / ${clock(player.duration)}',
              key: const ValueKey('console-player-time'), style: T.monoSmall.copyWith(fontSize: 11, color: C.text2)),
          const SizedBox(width: 10),
          if (!player.onVideo) ...[
            _Chip(key: const ValueKey('console-player-speed'), label: '${_speedLabel(player.speed)}×', onTap: player.cycleSpeed),
            const SizedBox(width: 4),
          ],
          Semantics(
            label: ConsolePlayer.repeatLabel(player.repeat),
            child: _Chip(
              key: const ValueKey('console-player-repeat'),
              label: '',
              icon: _repeatIcon(player.repeat),
              active: player.repeat != LoopMode.off,
              onTap: player.toggleRepeat,
            ),
          ),
          const SizedBox(width: 4),
          _Chip(
            key: const ValueKey('console-player-queue'),
            label: player.queue.isEmpty ? '' : '${player.index + 1}/${player.queue.length}',
            icon: Icons.queue_music_rounded,
            onTap: () => showQueueSheet(context, services),
          ),
          const SizedBox(width: 4),
          _Chip(
            key: const ValueKey('console-player-playlists'),
            label: '',
            icon: Icons.library_music_outlined,
            onTap: () => showPlaylistsCard(context, services),
          ),
        ]);
        if (player.onVideo && track != null) {
          return Column(mainAxisSize: MainAxisSize.min, children: [
            CardVideoFace(player: player, track: track),
            const SizedBox(height: 10),
            SizedBox(height: ConsoleFaceLayout.line1Height, child: Center(child: _mediaTap(context, consoleLine1(track.title, key: const ValueKey('console-player-title'))))),
            const SizedBox(height: 4),
            SizedBox(height: ConsoleFaceLayout.line2Height, child: Center(child: chips)),
          ]);
        }
        return SizedBox(
          width: double.infinity,
          child: ConsoleFaceLayout(
            ring: _ScrubRing(
              enabled: player.duration > Duration.zero,
              onFraction: player.seekFraction,
              child: CustomPaint(
                painter: ConsoleRingPainter(fraction: player.fraction, color: C.greenBright, dim: C.greenDim, fill: C.greenBg),
                child: Center(child: _PlayerControls(player: player)),
              ),
            ),
            line1: _mediaTap(context, consoleLine1(track?.title ?? 'Nothing queued', key: const ValueKey('console-player-title'))),
            line2: chips,
            extra: [
              if (player.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(player.error!, style: T.tiny.copyWith(color: C.red)),
                ),
            ],
          ),
        );
      },
    );
  }

  /// BI26121328 (Sconl, 13 Dec 2026): on the media tile, one tap opens the media player view and a long press mutes
  /// or unmutes. On the title line, so the card's own double tap (next face) is untouched.
  Widget _mediaTap(BuildContext context, Widget child) => GestureDetector(
        key: const ValueKey('console-media-tap'),
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => const SecondaryScreen(title: 'Media', child: MediaView()),
        )),
        onLongPress: () async {
          HapticFeedback.mediumImpact();
          await player.toggleMute();
          await CardVideo.instance.controller?.setVolume(player.muted ? 0 : 1);
        },
        child: child,
      );

  static String _speedLabel(double s) => s == s.roundToDouble() ? s.toInt().toString() : s.toString();

  static IconData _repeatIcon(LoopMode m) => switch (m) {
        LoopMode.off => Icons.repeat_rounded,
        LoopMode.all => Icons.repeat_rounded,
        LoopMode.one => Icons.repeat_one_rounded,
        LoopMode.shuffle => Icons.shuffle_rounded,
      };
}

/// BI26112929: the player starts muted, so sound never starts by itself. One tap unmutes, and the sound eases in.
/// 5 Dec 2026: on the card's title row, top right. It reads the player's own state, so the icon is what you hear.
class PlayerMuteButton extends StatelessWidget {
  const PlayerMuteButton({super.key, required this.player});
  final ConsolePlayer player;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([player, CardVideo.instance]),
        builder: (context, _) {
          final muted = player.muted;
          return Semantics(
            button: true,
            label: muted ? 'Muted, tap to unmute' : 'Sound on, tap to mute',
            child: InkWell(
              key: const ValueKey('console-player-mute'),
              onTap: () async {
                await player.toggleMute();
                await CardVideo.instance.controller?.setVolume(player.muted ? 0 : 1);
              },
              customBorder: const CircleBorder(),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: SpeakerIcon(muted: muted, size: 18, color: muted ? C.text3 : C.greenBright),
              ),
            ),
          );
        },
      );
}

/// 5 Dec 2026: the loading state, three dots circling instead of an hourglass.
class PlayerLoading extends StatefulWidget {
  const PlayerLoading({super.key, this.size = 44, this.color = C.greenBright});
  final double size;
  final Color color;

  @override
  State<PlayerLoading> createState() => _PlayerLoadingState();
}

class _PlayerLoadingState extends State<PlayerLoading> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        key: const ValueKey('console-player-loading'),
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => CustomPaint(painter: _OrbitPainter(_c.value, widget.color)),
        ),
      );
}

class _OrbitPainter extends CustomPainter {
  _OrbitPainter(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width * 0.3;
    for (var i = 0; i < 3; i++) {
      final phase = (t + i / 3) % 1.0;
      final a = 2 * math.pi * Curves.easeInOutSine.transform(phase) - math.pi / 2;
      final grow = 0.55 + 0.45 * math.sin(math.pi * phase);
      canvas.drawCircle(
        c + Offset(math.cos(a), math.sin(a)) * r,
        size.width * 0.07 * grow,
        Paint()..color = color.withValues(alpha: 0.35 + 0.65 * grow),
      );
    }
  }

  @override
  bool shouldRepaint(_OrbitPainter old) => old.t != t;
}

/// 5 Dec 2026: a hold video in the card's own rectangle, 16:9, with previous, play, next, full screen and pop-out.
class CardVideoFace extends StatefulWidget {
  const CardVideoFace({super.key, required this.player, required this.track});
  final ConsolePlayer player;
  final ConsoleTrack track;

  @override
  State<CardVideoFace> createState() => _CardVideoFaceState();
}

class _CardVideoFaceState extends State<CardVideoFace> {
  final _video = CardVideo.instance;

  @override
  void initState() {
    super.initState();
    _video.addListener(_changed);
    widget.player.videoToggle = _video.toggle;
    widget.player.videoPause = _video.pause;
    _video.onEnded = () => widget.player.next();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  @override
  void didUpdateWidget(CardVideoFace old) {
    super.didUpdateWidget(old);
    if (old.track.id != widget.track.id) _open();
  }

  void _open() {
    if (!mounted) return;
    final media = HoldMediaApi(AppScope.of(context).api);
    _video.open(widget.track, media, autoplay: widget.player.videoAutoplay).then((_) {
      _video.controller?.setVolume(widget.player.muted ? 0 : 1);
    });
  }

  @override
  void dispose() {
    _video.removeListener(_changed);
    // Leaving video (the queue moved to audio) closes it; a rebuild of the same video keeps it playing.
    if (!widget.player.onVideo) unawaited(_video.close());
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _fullscreen() async {
    final c = _video.controller;
    if (c == null) return;
    await Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (_, _, _) => _FullscreenVideo(player: widget.player),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final c = _video.controller;
    final ready = c != null && c.value.isInitialized;
    final busy = _video.opening || (ready && c.value.isBuffering);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(Sz.rLg),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: GestureDetector(
            onTap: _video.toggle,
            onDoubleTap: _fullscreen,
            child: Stack(fit: StackFit.expand, children: [
              const ColoredBox(color: Colors.black),
              if (ready) Center(child: AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c))),
              if (busy) const Center(child: PlayerLoading(size: 40, color: Colors.white)),
              if (_video.error != null)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(_video.error!, textAlign: TextAlign.center, style: T.small.copyWith(color: Colors.white70)),
                  ),
                ),
              if (ready && !c.value.isPlaying && !busy)
                const Center(child: Icon(Icons.play_circle_fill_rounded, color: Colors.white70, size: 54)),
              if (ready)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: VideoProgressIndicator(c, allowScrubbing: true, padding: const EdgeInsets.only(top: 6),
                      colors: const VideoProgressColors(playedColor: C.greenBright, bufferedColor: Color(0x55FFFFFF), backgroundColor: Color(0x22FFFFFF))),
                ),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        _IconTap(key: const ValueKey('video-prev'), icon: Icons.skip_previous_rounded, size: 28, tooltip: 'Previous', onTap: widget.player.previousItem),
        busy
            ? const SizedBox(width: 56, height: 56, child: Center(child: PlayerLoading(size: 36)))
            : _IconTap(
                key: const ValueKey('video-play'),
                icon: ready && c.value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                size: 40,
                color: C.greenBright,
                tooltip: ready && c.value.isPlaying ? 'Pause' : 'Play',
                onTap: _video.toggle,
              ),
        _IconTap(key: const ValueKey('video-next'), icon: Icons.skip_next_rounded, size: 28, tooltip: 'Next', onTap: widget.player.hasNext ? widget.player.next : null),
        const SizedBox(width: 8),
        _IconTap(key: const ValueKey('video-fullscreen'), icon: Icons.fullscreen_rounded, size: 24, tooltip: 'Full screen', onTap: ready ? _fullscreen : null),
        _IconTap(key: const ValueKey('video-pip'), icon: Icons.picture_in_picture_alt_rounded, size: 22, tooltip: 'Pop out', onTap: ready ? _video.enterPip : null),
      ]),
    ]);
  }
}

class _FullscreenVideo extends StatefulWidget {
  const _FullscreenVideo({required this.player});
  final ConsolePlayer player;

  @override
  State<_FullscreenVideo> createState() => _FullscreenVideoState();
}

class _FullscreenVideoState extends State<_FullscreenVideo> {
  final _video = CardVideo.instance;
  bool _chrome = true;

  @override
  void initState() {
    super.initState();
    _video.fullscreen = true;
    _video.addListener(_changed);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight, DeviceOrientation.portraitUp]);
    GlobalFab.instance.hide();
  }

  @override
  void dispose() {
    _video.fullscreen = false;
    _video.removeListener(_changed);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    GlobalFab.instance.show();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = _video.controller;
    final ready = c != null && c.value.isInitialized;
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _chrome = !_chrome),
        onDoubleTap: _video.toggle,
        child: Stack(fit: StackFit.expand, children: [
          if (ready) Center(child: AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c))),
          if (!ready || c.value.isBuffering) const Center(child: PlayerLoading(color: Colors.white)),
          AnimatedOpacity(
            opacity: _chrome ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: IgnorePointer(
              ignoring: !_chrome,
              child: SafeArea(
                child: Stack(children: [
                  Positioned(
                    top: 4,
                    left: 4,
                    child: IconButton(icon: const Icon(Icons.fullscreen_exit_rounded, color: Colors.white), tooltip: 'Exit full screen', onPressed: () => Navigator.of(context).maybePop()),
                  ),
                  Positioned(
                    top: 4,
                    right: 4,
                    child: IconButton(icon: const Icon(Icons.picture_in_picture_alt_rounded, color: Colors.white), tooltip: 'Pop out', onPressed: _video.enterPip),
                  ),
                  Align(
                    alignment: Alignment.center,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(iconSize: 36, icon: const Icon(Icons.skip_previous_rounded, color: Colors.white), onPressed: widget.player.previousItem),
                      const SizedBox(width: 24),
                      IconButton(
                        iconSize: 60,
                        icon: Icon(ready && c.value.isPlaying ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded, color: Colors.white),
                        onPressed: _video.toggle,
                      ),
                      const SizedBox(width: 24),
                      IconButton(iconSize: 36, icon: const Icon(Icons.skip_next_rounded, color: Colors.white), onPressed: widget.player.hasNext ? widget.player.next : null),
                    ]),
                  ),
                  if (ready)
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 12,
                      child: VideoProgressIndicator(c, allowScrubbing: true, padding: const EdgeInsets.symmetric(vertical: 10),
                          colors: const VideoProgressColors(playedColor: C.greenBright, bufferedColor: Color(0x55FFFFFF), backgroundColor: Color(0x22FFFFFF))),
                    ),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _PlayerControls extends StatelessWidget {
  const _PlayerControls({required this.player});
  final ConsolePlayer player;

  @override
  Widget build(BuildContext context) {
    final enabled = player.hasTrack;
    // BI26112902: previous, play or pause, next. The ring still scrubs; a long press on previous or next skips
    // 15 seconds back or 30 forward.
    return Row(mainAxisSize: MainAxisSize.min, children: [
      _IconTap(
        key: const ValueKey('console-player-prev'),
        icon: Icons.skip_previous_rounded,
        size: 28,
        label: 'Previous, hold to go back 15 seconds',
        onTap: player.hasPrevious ? player.previousItem : null,
        onLongPress: enabled ? player.skipBackward : null,
      ),
      // 5 Dec 2026: the centre shows the true state: the loading orbit while the engine waits for data, pause only
      // while sound is really playing.
      if (player.busy)
        const SizedBox(width: 60, height: 60, child: Center(child: PlayerLoading()))
      else
        _IconTap(
          key: const ValueKey('console-player-play'),
          icon: player.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
          size: 44,
          color: C.greenBright,
          tooltip: player.playing ? 'Pause' : 'Play',
          onTap: enabled ? player.togglePlay : null,
        ),
      _IconTap(
        key: const ValueKey('console-player-next'),
        icon: Icons.skip_next_rounded,
        size: 28,
        label: 'Next, hold to go forward 30 seconds',
        onTap: player.hasNext ? player.next : null,
        onLongPress: enabled ? player.skipForwardNow : null,
      ),
    ]);
  }
}

/// Turns a drag along the ring into a 0 to 1 fraction. A drag has to start on the
/// ring's band, so touching the middle (the buttons) or the corners never scrubs.
class _ScrubRing extends StatefulWidget {
  const _ScrubRing({required this.enabled, required this.onFraction, required this.child});
  final bool enabled;
  final Future<void> Function(double fraction) onFraction;
  final Widget child;

  @override
  State<_ScrubRing> createState() => _ScrubRingState();
}

class _ScrubRingState extends State<_ScrubRing> {
  bool _dragging = false;
  double _last = 0;

  bool _onBand(Offset p, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final d = (p - c).distance;
    final r = size.width / 2 - 10;
    return d >= r - 24 && d <= r + 14;
  }

  void _update(Offset p, Size size, {required bool start}) {
    final f = angleFraction(p, Offset(size.width / 2, size.height / 2));
    final next = start ? f : unwrapDrag(_last, f);
    _last = next;
    widget.onFraction(next);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final size = Size(c.maxWidth, c.maxHeight);
      return GestureDetector(
        key: const ValueKey('console-scrub-ring'),
        behavior: HitTestBehavior.translucent,
        onPanStart: widget.enabled
            ? (d) {
                _dragging = _onBand(d.localPosition, size);
                if (_dragging) _update(d.localPosition, size, start: true);
              }
            : null,
        onPanUpdate: widget.enabled
            ? (d) {
                if (_dragging) _update(d.localPosition, size, start: false);
              }
            : null,
        onPanEnd: (_) => _dragging = false,
        onPanCancel: () => _dragging = false,
        child: widget.child,
      );
    });
  }
}

// ---- Recorder ----

class RecorderFace extends StatefulWidget {
  const RecorderFace({super.key, required this.recorder, required this.services, this.explainMic});
  final ConsoleRecorder recorder;
  final ConsoleServices services;

  /// Shows the "why the microphone" explanation the first time; returns true to go on.
  /// Injectable so a test does not need a dialog.
  final Future<bool> Function(BuildContext context)? explainMic;

  @override
  State<RecorderFace> createState() => _RecorderFaceState();
}

class _RecorderFaceState extends State<RecorderFace> {
  final _title = TextEditingController();
  String? _seededFor;

  // BI26101806: line 2 names the last recording; read it when the face opens and after each state change.
  int? _lastAtMs;
  Duration? _savedFor;
  Duration _takeLength = Duration.zero;
  RecorderState? _seenState;

  @override
  void initState() {
    super.initState();
    _refreshLast();
  }

  Future<void> _refreshLast() async {
    try {
      final all = await widget.recorder.recordings();
      if (!mounted) return;
      setState(() {
        _lastAtMs = all.isEmpty ? null : all.first.createdAt;
      });
    } catch (_) {
      // No list to read: line 2 says "none yet".
    }
  }

  static const _explainedKey = 'console.mic_explained';

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _record() async {
    final r = widget.recorder;
    if (r.state == RecorderState.idle) {
      final store = widget.services.store;
      if (await store.read(_explainedKey) != 'yes') {
        if (!mounted) return;
        final go = await (widget.explainMic ?? _explain)(context);
        if (!go) return;
        await store.write(_explainedKey, 'yes');
      }
    }
    await r.toggleRecord();
  }

  static Future<bool> _explain(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: C.panel,
        title: const Text('Use the microphone?'),
        content: const Text(
            'The Recorder saves audio on this phone first, then sends it to your agent when you are online. '
            'Android will ask once for permission. Nothing is recorded until you press the red button.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not now')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Continue')),
        ],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.recorder;
    return ListenableBuilder(
      listenable: r,
      builder: (context, _) {
        if (r.state == RecorderState.review && _seededFor == null) {
          _seededFor = 'take';
          _title.text = r.suggestedTitle ?? '';
        }
        if (r.state != RecorderState.review) _seededFor = null;
        final live = r.state == RecorderState.recording || r.state == RecorderState.paused;
        // A kept take reads "Saved 02:13" until the next recording starts; the list behind line 2 refreshes on each change.
        if (r.state == RecorderState.review) _takeLength = r.elapsed;
        if (_seenState != r.state) {
          if (_seenState == RecorderState.review && r.state == RecorderState.idle) _savedFor = _takeLength;
          if (r.state == RecorderState.recording) _savedFor = null;
          _seenState = r.state;
          WidgetsBinding.instance.addPostFrameCallback((_) => _refreshLast());
        }
        final lines = recorderLines(
          state: switch (r.state) {
            RecorderState.recording => RecState.recording,
            RecorderState.paused => RecState.paused,
            RecorderState.review => RecState.review,
            _ => RecState.idle,
          },
          elapsed: r.elapsed,
          savedFor: _savedFor,
          lastAtMs: _lastAtMs,
        );
        return ConsoleFaceLayout(
          ring: CustomPaint(
            painter: ConsoleRingPainter(
              fraction: r.state == RecorderState.review ? 1 : r.lap,
              color: C.red,
              dim: const Color(0xFF8B1E17),
              fill: C.redBg,
              level: r.state == RecorderState.recording ? r.level : 0,
              laps: r.laps,
            ),
            child: Center(
              child: GestureDetector(
                key: const ValueKey('console-record'),
                behavior: HitTestBehavior.opaque,
                onTap: r.state == RecorderState.review ? null : _record,
                onLongPress: live ? r.togglePause : null,
                child: Semantics(
                  button: true,
                  label: live ? 'Stop recording' : 'Record',
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: C.red, width: 2),
                      color: r.state == RecorderState.paused ? C.redBg : null,
                    ),
                    alignment: Alignment.center,
                    child: live
                        ? Container(
                            key: const ValueKey('console-stop-glyph'),
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(color: C.red, borderRadius: BorderRadius.circular(4)))
                        : Container(
                            key: const ValueKey('console-record-glyph'),
                            width: 34,
                            height: 34,
                            decoration: const BoxDecoration(color: C.red, shape: BoxShape.circle)),
                  ),
                ),
              ),
            ),
          ),
          line1: consoleLine1(lines.line1, key: const ValueKey('console-rec-clock'), color: live ? C.red : null),
          line2: consoleLine2(r.status != null && r.state == RecorderState.idle ? r.status! : lines.line2, key: const ValueKey('console-rec-status')),
          extra: [
            if (r.state == RecorderState.review) ...[
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('console-rec-title'),
                controller: _title,
                style: T.body.copyWith(fontSize: 13),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: r.suggestedTitle ?? 'Title (optional)',
                  hintStyle: T.body2.copyWith(color: C.text3),
                  enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: C.border)),
                ),
              ),
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                TextButton(key: const ValueKey('console-rec-discard'), onPressed: r.discard, child: const Text('Discard')),
                const SizedBox(width: 8),
                FilledButton(
                  key: const ValueKey('console-rec-keep'),
                  style: FilledButton.styleFrom(backgroundColor: C.red),
                  onPressed: () => r.keep(_title.text),
                  child: const Text('Keep'),
                ),
              ]),
            ],
            if (r.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(r.error!, key: const ValueKey('console-rec-error'), style: T.tiny.copyWith(color: C.red), textAlign: TextAlign.center),
              ),
          ],
        );
      },
    );
  }
}

// ---- queue ----

Future<void> showQueueSheet(BuildContext context, ConsoleServices services) {
  // 5 Dec 2026 (Sconl: "the queue view is ugly, revamp and redesign it better, like an actual top tier media player,
  // fold video option into this"): a floating card like the note card, with Now playing on top and three tabs.
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close the queue',
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (ctx, _, _) => _QueueSheet(services: services),
    transitionBuilder: (ctx, a, _, child) => FadeTransition(
      opacity: a,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ),
  );
}

class _QueueSheet extends StatefulWidget {
  const _QueueSheet({required this.services});
  final ConsoleServices services;

  @override
  State<_QueueSheet> createState() => _QueueSheetState();
}

class _QueueSheetState extends State<_QueueSheet> with SingleTickerProviderStateMixin {
  List<SavedRecording> _recordings = const [];
  late final _tabs = TabController(length: 3, vsync: this);

  // The Video tab: hold's videos, newest first, paged.
  final List<HoldMediaItem> _videos = [];
  String? _videoNext, _videoError;
  bool _videoLoading = false;
  HoldMediaApi? _media;

  @override
  void initState() {
    super.initState();
    widget.services.recorder.recordings().then((r) {
      if (mounted) setState(() => _recordings = r);
    });
    _tabs.addListener(() {
      if (_tabs.index == 2 && _videos.isEmpty && !_videoLoading) _loadVideos(first: true);
    });
    VideoCache.instance.refresh();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _loadVideos({bool first = false}) async {
    if (_videoLoading || (!first && _videoNext == null)) return;
    _media ??= HoldMediaApi(AppScope.of(context).api);
    setState(() => _videoLoading = true);
    try {
      final p = await _media!.page(kind: 'video', cursor: first ? null : _videoNext, limit: 40);
      if (!mounted) return;
      setState(() {
        _videos.addAll(p.items);
        _videoNext = p.next;
        _videoError = null;
      });
    } catch (e) {
      if (mounted) setState(() => _videoError = 'The videos could not be loaded.');
    } finally {
      if (mounted) setState(() => _videoLoading = false);
    }
  }

  ConsoleTrack _videoTrack(HoldMediaItem v) => ConsoleTrack(id: 'video:${v.path}', title: v.name, uri: v.path, video: true);

  Widget _art(ConsoleTrack t, {double size = 44}) {
    final media = _media ??= HoldMediaApi(AppScope.of(context).api);
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: t.video ? size * 16 / 9 : size,
        height: size,
        child: t.video
            ? Stack(fit: StackFit.expand, children: [
                Container(color: C.surface, child: const Icon(Icons.movie_outlined, color: C.text3, size: 18)),
                CachedNetworkImage(
                  imageUrl: media.thumbUrl(t.uri),
                  httpHeaders: media.headers,
                  cacheKey: 'hold-thumb:${t.uri}',
                  fit: BoxFit.cover,
                  errorWidget: (_, _, _) => const SizedBox.shrink(),
                ),
              ])
            : Container(
                decoration: const BoxDecoration(gradient: LinearGradient(colors: [C.greenBg2, C.surface], begin: Alignment.topLeft, end: Alignment.bottomRight)),
                child: Icon(t.id.startsWith('narration:') ? Icons.record_voice_over_rounded : Icons.music_note_rounded, color: C.greenBright, size: size * 0.45),
              ),
      ),
    );
  }

  Widget _nowPlaying(ConsolePlayer player) {
    final t = player.current;
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Sz.rLg),
        gradient: const LinearGradient(colors: [C.greenBg, C.surface], begin: Alignment.topLeft, end: Alignment.bottomRight),
        border: Border.all(color: C.border),
      ),
      child: Row(children: [
        if (t != null) _art(t, size: 56) else _art(const ConsoleTrack(id: '-', title: '', uri: ''), size: 56),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('NOW PLAYING', style: T.label.copyWith(color: C.greenBright, fontSize: 10, letterSpacing: 1.1)),
            const SizedBox(height: 3),
            Text(t?.title ?? 'Nothing queued', maxLines: 2, overflow: TextOverflow.ellipsis, style: T.body.copyWith(fontWeight: FontWeight.w700, fontSize: 15)),
            if (player.source != null) Text(player.source!, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text3)),
          ]),
        ),
        _IconTap(icon: Icons.skip_previous_rounded, size: 26, tooltip: 'Previous', onTap: player.hasPrevious ? player.previousItem : null),
        player.busy
            ? const SizedBox(width: 44, height: 44, child: Center(child: PlayerLoading(size: 30)))
            : _IconTap(
                icon: (player.onVideo ? CardVideo.instance.playing : player.playing) ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded,
                size: 40,
                color: C.greenBright,
                tooltip: 'Play or pause',
                onTap: player.hasTrack ? player.togglePlay : null,
              ),
        _IconTap(icon: Icons.skip_next_rounded, size: 26, tooltip: 'Next', onTap: player.hasNext ? player.next : null),
      ]),
    );
  }

  Widget _upNext(ConsolePlayer player) {
    if (player.queue.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: EmptyState('The queue is empty', 'Pick music, narrations or videos from the Audio and Video tabs.', icon: Icons.queue_music_rounded),
      );
    }
    return ReorderableListView.builder(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
      itemCount: player.queue.length,
      onReorderItem: player.reorder,
      buildDefaultDragHandles: false,
      itemBuilder: (context, i) {
        final t = player.queue[i];
        final now = i == player.index;
        final offline = t.video ? VideoCache.instance.isCached(t.uri) : (widget.services.library?.isCachedUri(t.uri) ?? false);
        return Dismissible(
          key: ValueKey('q-${t.id}'),
          direction: DismissDirection.endToStart,
          onDismissed: (_) => player.removeAt(i),
          background: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 20),
            decoration: BoxDecoration(color: C.redBg, borderRadius: BorderRadius.circular(Sz.rMd)),
            child: const Icon(Icons.delete_outline_rounded, color: C.red),
          ),
          child: Material(
            color: now ? C.greenBg : Colors.transparent,
            borderRadius: BorderRadius.circular(Sz.rMd),
            child: InkWell(
              borderRadius: BorderRadius.circular(Sz.rMd),
              onTap: () => player.playAt(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                child: Row(children: [
                  SizedBox(
                    width: 22,
                    child: now
                        ? Icon(Icons.graphic_eq_rounded, size: 18, color: C.greenBright)
                        : Text('${i + 1}', textAlign: TextAlign.center, style: T.monoSmall.copyWith(color: C.text3, fontSize: 11)),
                  ),
                  const SizedBox(width: 8),
                  _art(t),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: T.body.copyWith(fontSize: 13.5, fontWeight: now ? FontWeight.w700 : FontWeight.w500, color: now ? C.greenBright : C.text)),
                      Row(children: [
                        Icon(t.video ? Icons.movie_outlined : Icons.headphones_rounded, size: 12, color: C.text3),
                        const SizedBox(width: 4),
                        Text(t.video ? 'Video' : (t.id.startsWith('narration:') ? 'Narration' : 'Audio'), style: T.tiny.copyWith(color: C.text3)),
                        if (offline) ...[
                          const SizedBox(width: 8),
                          const Icon(Icons.offline_pin_rounded, size: 12, color: C.green),
                          const SizedBox(width: 2),
                          Text('on phone', style: T.tiny.copyWith(color: C.green)),
                        ],
                      ]),
                    ]),
                  ),
                  if (widget.services.playlists != null && !t.video)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.playlist_add_rounded, size: 18, color: C.text3),
                      tooltip: 'Add to a playlist',
                      onPressed: () => pickPlaylistAndAdd(context, widget.services.playlists!, t),
                    ),
                  ReorderableDragStartListener(
                    index: i,
                    child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.drag_indicator_rounded, size: 20, color: C.text3)),
                  ),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }

  /// BI26121512: the hold playlist open in the library, or null for everything else.
  String? _holdTab;
  bool _holdAsked = false;

  Widget _audio(ConsolePlayer player, AppServices app) {
    final lists = widget.services.playlists;
    if (lists == null) return _everything(player, app);
    if (!_holdAsked) {
      _holdAsked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? pullHoldPlaylists(context, lists) : null);
    }
    return ListenableBuilder(
      listenable: lists,
      builder: (context, _) {
        final hold = [for (final p in lists.playlists) if (p.fromHold) p];
        if (hold.isEmpty) return _everything(player, app);
        final open = hold.where((p) => p.id == _holdTab).firstOrNull;
        return Column(children: [
          SizedBox(
            height: 46,
            child: ListView(key: const ValueKey('hold-tabs'), scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 6, 16, 4), children: [
              for (final (id, name) in [(null, 'Everything'), for (final p in hold) (p.id, p.name)])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(key: ValueKey('hold-tab-${id ?? 'all'}'), label: Text(name, style: T.tiny), selected: open?.id == id, onSelected: (_) => setState(() => _holdTab = id)),
                ),
            ]),
          ),
          Expanded(
            child: open == null
                ? _everything(player, app)
                : SingleChildScrollView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), child: HoldPlaylistPage(playlist: open, services: widget.services)),
          ),
        ]);
      },
    );
  }

  Widget _everything(ConsolePlayer player, AppServices app) {
    final narrated = app.modules.narrated;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
      if (widget.services.library != null) ...[
        Text('LIBRARY', style: T.label.copyWith(color: C.text3)),
        for (final f in libraryFolders())
          _LibraryFolderTile(key: Key('library-${f.label}'), folder: f, source: widget.services.library!.source, player: player, playlists: widget.services.playlists),
      ],
      if (_recordings.isNotEmpty) ...[
        const SizedBox(height: 14),
        Text('RECORDINGS', style: T.label.copyWith(color: C.text3)),
        for (final r in _recordings)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.mic_rounded, color: C.red, size: 18),
            title: Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(clock(Duration(milliseconds: r.durationMs)), style: T.tiny),
            trailing: const Icon(Icons.add_rounded),
            onTap: () => player.addToQueue(ConsoleTrack(id: r.id, title: r.title, uri: r.path, isFile: true)),
          ),
      ],
      if (narrated.isNotEmpty) ...[
        const SizedBox(height: 14),
        Text('NARRATIONS', style: T.label.copyWith(color: C.text3)),
        for (final n in narrated.take(40))
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.record_voice_over_rounded, color: C.cyan, size: 18),
            title: Text(n.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: const Icon(Icons.add_rounded),
            onTap: () => player.addToQueue(ConsoleTrack(
              id: 'narration:${n.course}/${n.file}',
              title: n.title,
              uri: '${_base(app.api.baseUrl)}/api/learning/audio'
                  '?course=${Uri.encodeQueryComponent(n.course)}&file=${Uri.encodeQueryComponent(n.file)}',
              headers: ConsoleServices.bearer(app.api.token),
            )),
          ),
      ],
    ]);
  }

  Widget _videoTab(ConsolePlayer player) {
    if (_videos.isEmpty) {
      if (_videoLoading) return const Center(child: PlayerLoading());
      if (_videoError != null) return ErrorRetry(_videoError!, onRetry: () => _loadVideos(first: true));
      return const EmptyState('No videos yet', 'Videos in hold show here.', icon: Icons.movie_outlined);
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.extentAfter < 600) _loadVideos();
        return false;
      },
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        itemCount: _videos.length + 1,
        itemBuilder: (context, i) {
          if (i == _videos.length) {
            return Padding(padding: const EdgeInsets.all(12), child: Center(child: _videoLoading ? const PlayerLoading(size: 28) : const SizedBox.shrink()));
          }
          final v = _videos[i];
          final t = _videoTrack(v);
          final queued = player.queue.any((q) => q.id == t.id);
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: InkWell(
              borderRadius: BorderRadius.circular(Sz.rMd),
              onTap: () => player.addToQueue(t, playNow: true),
              child: Row(children: [
                Stack(children: [
                  _art(t, size: 60),
                  if (v.duration > Duration.zero)
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(color: const Color(0xAA000000), borderRadius: BorderRadius.circular(6)),
                        child: Text(clockOf(v.duration), style: T.monoSmall.copyWith(color: Colors.white, fontSize: 10)),
                      ),
                    ),
                ]),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(v.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.body.copyWith(fontSize: 13, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (v.modified != null) '${v.modified!.day}/${v.modified!.month}/${v.modified!.year}',
                        if (v.size > 0) '${(v.size / (1 << 20)).toStringAsFixed(0)} MB',
                        if (VideoCache.instance.isCached(v.path)) 'on phone',
                      ].join(' · '),
                      style: T.tiny.copyWith(color: C.text3),
                    ),
                  ]),
                ),
                IconButton(
                  tooltip: 'Play next',
                  icon: const Icon(Icons.playlist_play_rounded, size: 20, color: C.text2),
                  onPressed: () => player.playNext(t),
                ),
                IconButton(
                  tooltip: queued ? 'In the queue' : 'Add to the queue',
                  icon: Icon(queued ? Icons.check_rounded : Icons.add_rounded, size: 20, color: queued ? C.greenBright : C.text2),
                  onPressed: queued ? null : () => player.addToQueue(t),
                ),
              ]),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final player = widget.services.player;
    final mq = MediaQuery.of(context);
    final h = (mq.size.height - mq.padding.top - mq.padding.bottom - 40).clamp(320.0, 860.0);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 620, maxHeight: h),
            child: Material(
              key: const ValueKey('queue-card'),
              color: C.panel,
              elevation: 12,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Sz.rXl), side: const BorderSide(color: C.border)),
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                height: h,
                child: ListenableBuilder(
                  listenable: Listenable.merge([player, CardVideo.instance, VideoCache.instance.cached]),
                  builder: (context, _) => Column(children: [
                    _nowPlaying(player),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Row(children: [
                        Expanded(
                          child: TabBar(
                            controller: _tabs,
                            dividerColor: Colors.transparent,
                            indicatorSize: TabBarIndicatorSize.label,
                            labelStyle: T.small.copyWith(fontWeight: FontWeight.w700),
                            tabs: [
                              Tab(text: player.queue.isEmpty ? 'Up next' : 'Up next · ${player.queue.length}'),
                              const Tab(text: 'Audio'),
                              const Tab(text: 'Video'),
                            ],
                          ),
                        ),
                        IconButton(
                          key: const ValueKey('queue-shuffle'),
                          tooltip: 'Shuffle what is next',
                          icon: const Icon(Icons.shuffle_rounded, size: 19),
                          onPressed: player.queue.length > 2 ? player.shuffleUpcoming : null,
                        ),
                        IconButton(
                          key: const ValueKey('queue-repeat'),
                          tooltip: ConsolePlayer.repeatLabel(player.repeat),
                          icon: Icon(PlayerFace._repeatIcon(player.repeat), size: 19, color: player.repeat != LoopMode.off ? C.greenBright : null),
                          onPressed: player.toggleRepeat,
                        ),
                        PopupMenuButton<String>(
                          tooltip: 'More',
                          icon: const Icon(Icons.more_vert_rounded, size: 19),
                          onSelected: (v) async {
                            if (v == 'save' && widget.services.playlists != null) {
                              final name = await askPlaylistName(context, title: 'Save the queue as');
                              if (name == null) return;
                              await widget.services.playlists!.create(name, tracks: player.queue.where((t) => !t.video).toList());
                              if (context.mounted) toast(context, 'Saved "$name"');
                            } else if (v == 'clear') {
                              await player.clearQueue();
                            }
                          },
                          itemBuilder: (_) => [
                            if (widget.services.playlists != null && player.queue.isNotEmpty)
                              const PopupMenuItem(key: ValueKey('queue-save'), value: 'save', child: Text('Save as a playlist')),
                            if (player.queue.isNotEmpty) const PopupMenuItem(key: ValueKey('queue-clear'), value: 'clear', child: Text('Clear the queue')),
                          ],
                        ),
                      ]),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: TabBarView(controller: _tabs, children: [
                        _upNext(player),
                        _audio(player, app),
                        _videoTab(player),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _base(String b) {
    final t = b.trim();
    return t.endsWith('/') ? t.substring(0, t.length - 1) : t;
  }
}

/// BI26101807: one library folder. Opening it lists its files; tap adds to the queue, long-press plays next.
class _LibraryFolderTile extends StatefulWidget {
  const _LibraryFolderTile({super.key, required this.folder, required this.source, required this.player, this.playlists});
  final PlaylistStore? playlists;
  final LibraryFolder folder;
  final AudioLibrarySource source;
  final ConsolePlayer player;

  @override
  State<_LibraryFolderTile> createState() => _LibraryFolderTileState();
}

class _LibraryFolderTileState extends State<_LibraryFolderTile> {
  List<LibraryTrack>? _tracks;
  String? _error;
  bool _loading = false;

  Future<void> _load() async {
    if (_tracks != null || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final t = await widget.source.files(widget.folder);
      if (mounted) setState(() => _tracks = t);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not read ${widget.folder.label}.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  ConsoleTrack _track(LibraryTrack t) => ConsoleTrack(id: t.id, title: t.title, uri: t.uri);

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      dense: true,
      tilePadding: EdgeInsets.zero,
      leading: Icon(widget.folder.kind == LibraryFolderKind.music ? Icons.library_music_rounded : widget.folder.kind == LibraryFolderKind.recordings ? Icons.mic_rounded : Icons.voicemail_rounded, size: 18, color: C.text2),
      title: Text(widget.folder.label),
      onExpansionChanged: (open) {
        if (open) _load();
      },
      children: [
        if (_loading) const Padding(padding: EdgeInsets.all(12), child: MiniSpinner()),
        if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: T.small.copyWith(color: C.red))),
        if (_tracks != null && _tracks!.isEmpty) Padding(padding: const EdgeInsets.all(8), child: Text('Nothing here yet.', style: T.small.copyWith(color: C.text3))),
        for (final t in _tracks ?? const <LibraryTrack>[])
          ListTile(
            key: Key('lib-${t.path}'),
            dense: true,
            title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(fmt.bytesLabel(t.bytes), style: T.tiny),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                key: Key('lib-play-${t.path}'),
                icon: const Icon(Icons.play_arrow_rounded, size: 20),
                tooltip: 'Play now',
                onPressed: () => widget.player.addToQueue(_track(t), playNow: true),
              ),
              if (widget.playlists != null)
                IconButton(
                  icon: const Icon(Icons.playlist_add_rounded, size: 20),
                  tooltip: 'Add to a playlist',
                  onPressed: () => pickPlaylistAndAdd(context, widget.playlists!, _track(t)),
                ),
              const Icon(Icons.add_rounded),
            ]),
            onTap: () => widget.player.addToQueue(_track(t)),
            onLongPress: () => widget.player.playNext(_track(t)),
          ),
      ],
    );
  }
}

// ---- small pieces ----

class _Chip extends StatelessWidget {
  const _Chip({super.key, required this.label, required this.onTap, this.icon, this.active = false});
  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool active;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: label.isEmpty ? 7 : 10, vertical: 6),
          decoration: BoxDecoration(color: active ? C.greenBg : C.surface, borderRadius: BorderRadius.circular(10)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) Icon(icon, size: label.isEmpty ? 14 : 12, color: active ? C.greenBright : C.text2),
            if (icon != null && label.isNotEmpty) const SizedBox(width: 4),
            if (label.isNotEmpty) Text(label, style: T.monoSmall.copyWith(fontSize: 10.5, color: active ? C.greenBright : C.text2)),
          ]),
        ),
      );
}

class _IconTap extends StatelessWidget {
  const _IconTap({super.key, required this.icon, required this.size, required this.onTap, this.color, this.tooltip, this.onLongPress, this.label});
  final IconData icon;
  final double size;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color? color;
  final String? tooltip;

  /// A screen-reader label for a button whose long press does something else (a tooltip would take the long press).
  final String? label;

  @override
  Widget build(BuildContext context) => onLongPress != null
      ? Semantics(
          button: true,
          label: label,
          child: InkResponse(
            onTap: onTap,
            onLongPress: onLongPress,
            radius: (size + 8) / 2,
            child: SizedBox(
              width: size + 8,
              height: size + 8,
              child: Icon(icon, size: size, color: onTap == null ? C.text3 : (color ?? C.text)),
            ),
          ),
        )
      : IconButton(
        onPressed: onTap,
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        constraints: BoxConstraints.tightFor(width: size + 8, height: size + 8),
        icon: Icon(icon, size: size, color: onTap == null ? C.text3 : (color ?? C.text)),
      );
}

/// The three small dots under the pill, one per mode.
class ConsoleModeDots extends StatelessWidget {
  const ConsoleModeDots({super.key, required this.mode, required this.color});
  final ConsoleMode mode;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (final m in ConsoleMode.values)
          Container(
            key: ValueKey('console-dot-${m.name}'),
            width: 5,
            height: 5,
            margin: const EdgeInsets.only(right: 4),
            decoration: BoxDecoration(shape: BoxShape.circle, color: m == mode ? color : C.border),
          ),
      ]);
}

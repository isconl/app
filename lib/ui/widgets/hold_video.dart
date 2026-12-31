import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../../theme.dart';

/// Whether this platform plays video inside the app (video_player: Android, iOS, macOS, web). Linux and Windows hand
/// the file to the system player instead.
bool get inAppVideo =>
    kIsWeb || defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS;

String clockOf(Duration d) {
  final s = d.inSeconds.abs();
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '$m:${two(sec)}';
}

/// The speaker, with a line through it when muted. Used by the video player and the Hub player card.
class SpeakerIcon extends StatelessWidget {
  const SpeakerIcon({super.key, required this.muted, this.size = 20, this.color});
  final bool muted;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => Icon(muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, size: size, color: color);
}

/// A video from hold, played in the app with a proper player's controls: play and pause, ten-second skips (buttons and
/// double taps on either side), a scrubber that shows what is buffered and previews the time while dragging, speed,
/// mute, loop and full screen. The controls fade after three seconds of play and come back on a tap.
class HoldVideoView extends StatefulWidget {
  const HoldVideoView({
    super.key,
    required this.url,
    this.headers = const {},
    this.poster,
    this.autoplay = true,
    this.onFullscreen,
    this.fullscreen = false,
    this.onControlsVisible,
  });

  final String url;
  final Map<String, String> headers;
  final Widget? poster;
  final bool autoplay, fullscreen;
  final VoidCallback? onFullscreen;
  final ValueChanged<bool>? onControlsVisible;

  @override
  State<HoldVideoView> createState() => HoldVideoViewState();
}

class HoldVideoViewState extends State<HoldVideoView> {
  late final VideoPlayerController _c = VideoPlayerController.networkUrl(Uri.parse(widget.url), httpHeaders: widget.headers);
  bool _ready = false, _controls = true, _dragging = false, _muted = false, _loop = false;
  String? _error;
  double _drag = 0;
  Timer? _hide;
  int _skipFlash = 0; // -1 back, 1 forward, 0 none
  Timer? _flashTimer;

  @override
  void initState() {
    super.initState();
    _c.addListener(_tick);
    _c.initialize().then((_) {
      if (!mounted) return;
      setState(() => _ready = true);
      if (widget.autoplay) {
        _c.play();
        _scheduleHide();
      }
    }).catchError((Object e) {
      if (mounted) setState(() => _error = 'This video could not be played here.');
    });
  }

  void _tick() {
    if (!mounted) return;
    if (_c.value.hasError && _error == null) setState(() => _error = 'This video could not be played here.');
    setState(() {});
  }

  @override
  void dispose() {
    _hide?.cancel();
    _flashTimer?.cancel();
    _c.removeListener(_tick);
    _c.dispose();
    super.dispose();
  }

  void pause() => _c.pause();

  void _setControls(bool v) {
    if (_controls == v) return;
    setState(() => _controls = v);
    widget.onControlsVisible?.call(v);
  }

  void _scheduleHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && _c.value.isPlaying && !_dragging) _setControls(false);
    });
  }

  void _poke() {
    _setControls(true);
    _scheduleHide();
  }

  void _toggle() {
    HapticFeedback.selectionClick();
    if (_c.value.isPlaying) {
      _c.pause();
      _setControls(true);
      _hide?.cancel();
    } else {
      if (_c.value.position >= _c.value.duration && _c.value.duration > Duration.zero) _c.seekTo(Duration.zero);
      _c.play();
      _scheduleHide();
    }
  }

  void _skip(int seconds) {
    final d = _c.value.duration;
    var to = _c.value.position + Duration(seconds: seconds);
    if (to < Duration.zero) to = Duration.zero;
    if (d > Duration.zero && to > d) to = d;
    _c.seekTo(to);
    _flashTimer?.cancel();
    setState(() => _skipFlash = seconds < 0 ? -1 : 1);
    _flashTimer = Timer(const Duration(milliseconds: 550), () {
      if (mounted) setState(() => _skipFlash = 0);
    });
    _poke();
  }

  void _toggleMute() {
    setState(() => _muted = !_muted);
    _c.setVolume(_muted ? 0 : 1);
    _poke();
  }

  void _cycleSpeed() {
    const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
    final i = speeds.indexOf(_c.value.playbackSpeed);
    _c.setPlaybackSpeed(speeds[(i + 1) % speeds.length]);
    _poke();
  }

  void _toggleLoop() {
    setState(() => _loop = !_loop);
    _c.setLooping(_loop);
    _poke();
  }

  @override
  Widget build(BuildContext context) {
    final v = _c.value;
    final aspect = _ready && v.aspectRatio > 0 ? v.aspectRatio : 16 / 9;
    return LayoutBuilder(builder: (context, box) {
      return Stack(fit: StackFit.expand, children: [
        const ColoredBox(color: Colors.black),
        Center(
          child: AspectRatio(
            aspectRatio: aspect,
            child: _ready ? VideoPlayer(_c) : (widget.poster ?? const SizedBox.shrink()),
          ),
        ),
        // Taps: one shows or hides the controls, a double tap on the left or right third skips ten seconds.
        Row(children: [
          Expanded(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _controls ? _setControls(false) : _poke(), onDoubleTap: () => _skip(-10))),
          Expanded(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _controls ? _setControls(false) : _poke(), onDoubleTap: _toggle)),
          Expanded(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _controls ? _setControls(false) : _poke(), onDoubleTap: () => _skip(10))),
        ]),
        if (_skipFlash != 0)
          Align(
            alignment: _skipFlash < 0 ? const Alignment(-0.7, 0) : const Alignment(0.7, 0),
            child: IgnorePointer(child: _SkipFlash(forward: _skipFlash > 0)),
          ),
        if (!_ready && _error == null) const Center(child: _Buffering()),
        if (_ready && v.isBuffering && v.isPlaying) const Center(child: IgnorePointer(child: _Buffering())),
        if (_error != null)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(_error!, textAlign: TextAlign.center, style: T.small.copyWith(color: Colors.white70)),
            ),
          ),
        AnimatedOpacity(
          opacity: _controls || !v.isPlaying ? 1 : 0,
          duration: const Duration(milliseconds: 220),
          child: IgnorePointer(ignoring: !(_controls || !v.isPlaying), child: _controlsLayer(v)),
        ),
      ]);
    });
  }

  Widget _controlsLayer(VideoPlayerValue v) {
    final dur = v.duration;
    final pos = _dragging ? Duration(milliseconds: (_drag * dur.inMilliseconds).round()) : v.position;
    double buffered = 0;
    for (final r in v.buffered) {
      if (dur.inMilliseconds > 0) buffered = buffered < r.end.inMilliseconds / dur.inMilliseconds ? r.end.inMilliseconds / dur.inMilliseconds : buffered;
    }
    final frac = dur.inMilliseconds > 0 ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0) : 0.0;
    return Stack(fit: StackFit.expand, children: [
      // A soft scrim top and bottom so white controls read on any frame.
      const IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x66000000), Color(0x00000000), Color(0x00000000), Color(0x99000000)],
              stops: [0, 0.22, 0.6, 1],
            ),
          ),
        ),
      ),
      // Top right: the speaker, a line through it when muted.
      Positioned(
        top: 8,
        right: 8,
        child: _RoundButton(
          key: const ValueKey('video-mute'),
          tooltip: _muted ? 'Unmute' : 'Mute',
          onTap: _toggleMute,
          child: SpeakerIcon(muted: _muted, color: Colors.white),
        ),
      ),
      Center(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _RoundButton(key: const ValueKey('video-back10'), tooltip: 'Back 10 seconds', onTap: () => _skip(-10), size: 48, child: const Icon(Icons.replay_10_rounded, color: Colors.white, size: 28)),
          const SizedBox(width: 26),
          _RoundButton(
            key: const ValueKey('video-play'),
            tooltip: v.isPlaying ? 'Pause' : 'Play',
            onTap: _toggle,
            size: 68,
            filled: true,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              child: Icon(v.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, key: ValueKey(v.isPlaying), color: Colors.white, size: 40),
            ),
          ),
          const SizedBox(width: 26),
          _RoundButton(key: const ValueKey('video-fwd10'), tooltip: 'Forward 10 seconds', onTap: () => _skip(10), size: 48, child: const Icon(Icons.forward_10_rounded, color: Colors.white, size: 28)),
        ]),
      ),
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 8, 6),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _Scrubber(
                fraction: frac,
                buffered: buffered.clamp(0.0, 1.0),
                onStart: (f) {
                  _hide?.cancel();
                  setState(() {
                    _dragging = true;
                    _drag = f;
                  });
                },
                onUpdate: (f) => setState(() => _drag = f),
                onEnd: (f) {
                  setState(() => _dragging = false);
                  if (dur > Duration.zero) _c.seekTo(Duration(milliseconds: (f * dur.inMilliseconds).round()));
                  _scheduleHide();
                },
              ),
              Row(children: [
                Text('${clockOf(pos)} / ${clockOf(dur)}', style: T.monoSmall.copyWith(color: Colors.white, fontSize: 12)),
                const Spacer(),
                _TextButton(key: const ValueKey('video-speed'), label: '${_speedLabel(v.playbackSpeed)}×', onTap: _cycleSpeed),
                _RoundButton(
                  key: const ValueKey('video-loop'),
                  tooltip: _loop ? 'Loop on' : 'Loop off',
                  onTap: _toggleLoop,
                  child: Icon(Icons.repeat_one_rounded, color: _loop ? C.greenBright : Colors.white70, size: 20),
                ),
                if (widget.onFullscreen != null)
                  _RoundButton(
                    key: const ValueKey('video-fullscreen'),
                    tooltip: widget.fullscreen ? 'Exit full screen' : 'Full screen',
                    onTap: widget.onFullscreen!,
                    child: Icon(widget.fullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded, color: Colors.white, size: 22),
                  ),
              ]),
            ]),
          ),
        ),
      ),
    ]);
  }

  static String _speedLabel(double s) => s == s.roundToDouble() ? s.toInt().toString() : s.toString();
}

class _Buffering extends StatelessWidget {
  const _Buffering();
  @override
  Widget build(BuildContext context) => const SizedBox(width: 34, height: 34, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white70));
}

class _SkipFlash extends StatelessWidget {
  const _SkipFlash({required this.forward});
  final bool forward;
  @override
  Widget build(BuildContext context) => Container(
        width: 84,
        height: 84,
        decoration: const BoxDecoration(color: Color(0x40FFFFFF), shape: BoxShape.circle),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(forward ? Icons.fast_forward_rounded : Icons.fast_rewind_rounded, color: Colors.white, size: 26),
          Text('10 s', style: T.monoSmall.copyWith(color: Colors.white)),
        ]),
      );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({super.key, required this.child, required this.onTap, required this.tooltip, this.size = 40, this.filled = false});
  final Widget child;
  final VoidCallback onTap;
  final String tooltip;
  final double size;
  final bool filled;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: filled ? const Color(0x33FFFFFF) : Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: size, height: size, child: Center(child: child)),
          ),
        ),
      );
}

class _TextButton extends StatelessWidget {
  const _TextButton({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Text(label, style: T.monoSmall.copyWith(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
        ),
      );
}

/// A thin track that grows when touched: played in green, buffered in soft white, with a thumb while dragging.
class _Scrubber extends StatefulWidget {
  const _Scrubber({required this.fraction, required this.buffered, required this.onStart, required this.onUpdate, required this.onEnd});
  final double fraction, buffered;
  final ValueChanged<double> onStart, onUpdate, onEnd;

  @override
  State<_Scrubber> createState() => _ScrubberState();
}

class _ScrubberState extends State<_Scrubber> {
  bool _active = false;
  double _last = 0;

  double _f(BuildContext context, Offset local) {
    final w = (context.size?.width ?? 1);
    return (local.dx / w).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const ValueKey('video-scrubber'),
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (d) {
        setState(() => _active = true);
        widget.onStart(_last = _f(context, d.localPosition));
      },
      onHorizontalDragUpdate: (d) => widget.onUpdate(_last = _f(context, d.localPosition)),
      onHorizontalDragEnd: (_) {
        setState(() => _active = false);
        widget.onEnd(_last);
      },
      onTapUp: (d) {
        final f = _f(context, d.localPosition);
        widget.onStart(f);
        widget.onEnd(f);
      },
      child: SizedBox(
        height: 28,
        child: CustomPaint(painter: _ScrubPainter(widget.fraction, widget.buffered, _active)),
      ),
    );
  }
}

class _ScrubPainter extends CustomPainter {
  _ScrubPainter(this.f, this.b, this.active);
  final double f, b;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final h = active ? 6.0 : 3.0;
    final y = size.height / 2;
    final r = Radius.circular(h / 2);
    RRect bar(double to) => RRect.fromLTRBR(0, y - h / 2, size.width * to, y + h / 2, r);
    canvas.drawRRect(bar(1), Paint()..color = const Color(0x40FFFFFF));
    canvas.drawRRect(bar(b), Paint()..color = const Color(0x66FFFFFF));
    canvas.drawRRect(bar(f), Paint()..color = C.greenBright);
    canvas.drawCircle(Offset(size.width * f, y), active ? 9 : 6, Paint()..color = C.greenBright);
  }

  @override
  bool shouldRepaint(_ScrubPainter o) => o.f != f || o.b != b || o.active != active;
}

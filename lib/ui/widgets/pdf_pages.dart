/// BI26122661 (Sconl, 25 Dec 2026: "I need to be able to pan, and zoom on the drawn pdf's"): a PDF's pages in one
/// scroll, which pinch and pan like a map. Deck and hold both read through it.
///
/// At normal size the list scrolls as any list does. Two fingers zoom about the point between them; once zoomed, one
/// finger moves the page both ways and the list's own scrolling stands aside, so the two never argue. A double tap goes
/// in at that spot and comes back to the full width. Once the hand rests, the part on screen is drawn again at the
/// screen's own detail, so small print is sharp without ever holding a whole page at that size.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../services/platform.dart';
import '../../theme.dart';
import 'common.dart';

/// Draws pages of a PDF that is a file on this phone.
class PdfDraw {
  const PdfDraw();

  Future<({int total, List<Uint8List> pages})?> draw(String path, {required int first, required int pages, required int width}) =>
      PlatformBridge.instance.renderPdf(path, first: first, pages: pages, width: width);

  /// One part of one page, [part] in fractions of the page, [width] by [height] pixels.
  Future<Uint8List?> part(String path, {required int page, required Rect part, required int width, required int height}) =>
      PlatformBridge.instance.renderPdfPart(path, page: page, part: part, width: width, height: height);
}

class PdfPages extends StatefulWidget {
  const PdfPages({super.key, required this.path, required this.failed, this.draw = const PdfDraw(), this.name = 'pdf', this.accent, this.thumbs = true});
  final String path;
  final PdfDraw draw;

  /// What stands here when the phone cannot draw the file.
  final Widget Function(VoidCallback retry) failed;

  /// Prefix of the keys: `<name>-pdf`, `<name>-page-3`, `<name>-thumb-3`.
  final String name;
  final Color? accent;
  final bool thumbs;

  static const maxZoom = 6.0, tapZoom = 2.5;

  @override
  State<PdfPages> createState() => PdfPagesState();
}

@visibleForTesting
class PdfPagesState extends State<PdfPages> with TickerProviderStateMixin {
  static const _batch = 4, _edge = 12.0, _gap = 10.0, _most = 2200.0;
  final _scroll = ScrollController();
  final _pages = <int, Uint8List>{};
  final _thumbs = <int, Uint8List>{};
  final _shapes = <int, double>{};
  final _asked = <int>{};
  final _parts = <int, ({Rect part, Uint8List png})>{};
  late final AnimationController _glide, _ease;
  VoidCallback? _easing;
  Timer? _rest;
  int _round = 0;

  bool _drawing = true, _failed = false;
  int _total = 0, _at = 0;
  Size _view = Size.zero;

  /// How far in, and how far right: the way down is the list's own.
  double zoom = 1, _dx = 0;

  final _fingers = <int, Offset>{};
  double _spread = 1, _from = 1;
  Offset _held = Offset.zero, _tapped = Offset.zero;
  bool _pinching = false;

  @override
  void initState() {
    super.initState();
    _glide = AnimationController.unbounded(vsync: this);
    _glide.addListener(() => _across(_glide.value));
    _ease = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
    _scroll.addListener(_moved);
    _open();
  }

  @override
  void dispose() {
    _rest?.cancel();
    _glide.dispose();
    _ease.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    setState(() {
      _drawing = true;
      _failed = false;
    });
    final first = await widget.draw.draw(widget.path, first: 0, pages: 20, width: 200);
    if (!mounted) return;
    setState(() {
      _drawing = false;
      _failed = first == null || first.total == 0;
      _total = first?.total ?? 0;
      for (final (i, b) in (first?.pages ?? const <Uint8List>[]).indexed) {
        _thumb(i, b);
      }
    });
    if (_failed) return;
    unawaited(_need(0));
    for (var i = first!.pages.length; i < _total && mounted; i += 20) {
      final more = await widget.draw.draw(widget.path, first: i, pages: 20, width: 200);
      if (more == null || more.pages.isEmpty || !mounted) break;
      setState(() {
        for (final (k, b) in more.pages.indexed) {
          _thumb(i + k, b);
        }
      });
    }
  }

  void _thumb(int i, Uint8List b) {
    _thumbs[i] = b;
    // Width and height sit at bytes 16 to 23 of a PNG.
    if (b.length > 24) {
      final d = ByteData.sublistView(b);
      final w = d.getUint32(16), h = d.getUint32(20);
      if (w > 0 && h > 0 && h < w * 10) _shapes[i] = h / w;
    }
  }

  /// Draws the batch that holds page [i], once.
  Future<void> _need(int i) async {
    final start = i ~/ _batch * _batch;
    if (start >= _total || !_asked.add(start)) return;
    final r = await widget.draw.draw(widget.path, first: start, pages: _batch, width: 1240);
    if (!mounted) return;
    if (r == null) {
      _asked.remove(start);
      return;
    }
    setState(() {
      for (final (k, b) in r.pages.indexed) {
        _pages[start + k] = b;
      }
      // A long document stays light: pages far from the one on screen are let go and drawn again when reached.
      _pages.removeWhere((k, _) => (k - _at).abs() > 16);
      _asked.removeWhere((s) => (s - _at).abs() > 20);
    });
  }

  // Everything below is measured at normal size and multiplied by the zoom, so a point keeps its place as it grows.
  double get _pageWidth => math.max(1, _view.width - _edge * 2);
  double _height(int i) => _pageWidth * (_shapes[i] ?? _shapes[0] ?? 1.414) + _gap;
  double _top(int i) {
    var y = 0.0;
    for (var k = 0; k < i; k++) {
      y += _height(k);
    }
    return y;
  }

  double get _lowest => math.max(0, _top(_total) * zoom - _view.height);
  double get _rightmost => _view.width * (zoom - 1);

  void _moved() {
    var y = 0.0, i = 0;
    final look = (_scroll.offset + 120) / zoom;
    while (i < _total - 1 && y + _height(i) < look) {
      y += _height(i);
      i++;
    }
    if (i != _at) setState(() => _at = i);
    _need(i);
    _need(i + 2);
    _settle();
  }

  void _jump(int to) {
    _stop();
    _scroll.jumpTo((_top(to) * zoom).clamp(0, _lowest));
    _need(to);
  }

  void _across(double x) {
    final to = x.clamp(0.0, _rightmost);
    if (to != _dx) setState(() => _dx = to);
    if (to != x && _glide.isAnimating) _glide.stop();
    _settle();
  }

  void _stop() {
    if (_glide.isAnimating) _glide.stop();
    if (_ease.isAnimating) _ease.stop();
    if (_scroll.hasClients && _scroll.position.isScrollingNotifier.value && zoom > 1) _scroll.jumpTo(_scroll.offset.clamp(0, _lowest));
  }

  /// Zooms to [z] with [point] (a place in the document at normal size) under [spot] on the screen.
  void _put(double z, Offset point, Offset spot) {
    setState(() {
      zoom = z.clamp(1.0, PdfPages.maxZoom);
      _dx = (point.dx * zoom - spot.dx).clamp(0.0, _rightmost);
      // The list is laid out again at the new size in this same frame, so its place is set, not scrolled to.
      _scroll.position.correctPixels((point.dy * zoom - spot.dy).clamp(0.0, _lowest));
    });
    _moved();
  }

  Offset _pointUnder(Offset spot) => Offset(_dx + spot.dx, _scroll.offset + spot.dy) / zoom;

  void _down(PointerDownEvent e) {
    _fingers[e.pointer] = e.localPosition;
    _stop();
    if (_fingers.length == 2) _grip();
  }

  void _grip() {
    final [a, b] = _fingers.values.take(2).toList();
    _spread = math.max(1, (a - b).distance);
    _from = zoom;
    _held = _pointUnder((a + b) / 2);
    setState(() => _pinching = true);
  }

  void _move(PointerMoveEvent e) {
    if (!_fingers.containsKey(e.pointer)) return;
    _fingers[e.pointer] = e.localPosition;
    if (!_pinching || _fingers.length < 2) return;
    final [a, b] = _fingers.values.take(2).toList();
    _put(_from * (a - b).distance / _spread, _held, (a + b) / 2);
  }

  void _up(PointerEvent e) {
    _fingers.remove(e.pointer);
    if (!_pinching) return;
    if (_fingers.length >= 2) return _grip();
    setState(() {
      _pinching = false;
      if (zoom < 1.05) {
        final y = _scroll.offset / zoom;
        zoom = 1;
        _dx = 0;
        _scroll.position.correctPixels(y.clamp(0.0, _lowest));
      }
    });
    _settle();
  }

  void _twice() {
    final spot = _tapped, point = _pointUnder(spot);
    final from = zoom, to = zoom > 1 ? 1.0 : PdfPages.tapZoom;
    if (MediaQuery.disableAnimationsOf(context)) return _put(to, point, spot);
    if (_easing != null) _ease.removeListener(_easing!);
    _ease.addListener(_easing = () => _put(from + (to - from) * Curves.easeOutCubic.transform(_ease.value), point, spot));
    _ease.forward(from: 0);
  }

  void _pan(DragUpdateDetails d) {
    if (_pinching) return;
    _across(_dx - d.delta.dx);
    _scroll.jumpTo((_scroll.offset - d.delta.dy).clamp(0.0, _lowest));
  }

  void _throw(DragEndDetails d) {
    if (_pinching || _fingers.isNotEmpty) return;
    final v = d.velocity.pixelsPerSecond;
    if (v.dx.abs() > 80) _glide.animateWith(FrictionSimulation(0.05, _dx, -v.dx));
    final p = _scroll.position;
    if (v.dy.abs() > 80 && p is ScrollPositionWithSingleContext) p.goBallistic(-v.dy);
  }

  void _settle() {
    _rest?.cancel();
    _rest = Timer(const Duration(milliseconds: 180), _sharpen);
  }

  /// Draws again, at the screen's own detail, what is on screen of each page.
  Future<void> _sharpen() async {
    if (!mounted || !_scroll.hasClients) return;
    final round = ++_round;
    if (zoom <= 1.2) {
      if (_parts.isNotEmpty) setState(() => _let((_) => true));
      return;
    }
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final seen = (Offset(_dx, _scroll.offset) & _view).inflate(_view.width * 0.12);
    final wanted = <int, (Rect, Size)>{};
    var y = 0.0;
    for (var i = 0; i < _total && y * zoom < seen.bottom; i++) {
      final h = _height(i);
      final page = Rect.fromLTWH(_edge * zoom, y * zoom, _pageWidth * zoom, (h - _gap) * zoom);
      if (page.overlaps(seen)) {
        final r = page.intersect(seen);
        final by = math.min(dpr, _most / r.longestSide);
        wanted[i] = (
          Rect.fromLTRB((r.left - page.left) / page.width, (r.top - page.top) / page.height, (r.right - page.left) / page.width, (r.bottom - page.top) / page.height),
          r.size * by,
        );
      }
      y += h;
    }
    setState(() => _let((i) => !wanted.containsKey(i)));
    for (final MapEntry(key: i, value: (part, size)) in wanted.entries) {
      if (_parts[i]?.part == part || size.width < 8 || size.height < 8) continue;
      final png = await widget.draw.part(widget.path, page: i, part: part, width: size.width.round(), height: size.height.round());
      if (!mounted || round != _round) return;
      if (png != null) {
        setState(() {
          _let((k) => k == i);
          _parts[i] = (part: part, png: png);
        });
      }
    }
  }

  /// Lets go of the sharp parts [which] picks, and of their decoded pictures.
  void _let(bool Function(int) which) => _parts.removeWhere((i, p) {
        if (!which(i)) return false;
        MemoryImage(p.png).evict();
        return true;
      });

  Widget _page(int i) {
    final w = _pageWidth * zoom, h = (_height(i) - _gap) * zoom;
    final whole = _pages[i] ?? _thumbs[i];
    final sharp = _parts[i];
    return Padding(
      padding: EdgeInsets.only(bottom: _gap * zoom),
      child: Semantics(
        key: Key('${widget.name}-page-$i'),
        image: true,
        label: 'Page ${i + 1} of $_total',
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: ColoredBox(
            color: Colors.white,
            child: Stack(fit: StackFit.expand, children: [
              if (whole != null) Image.memory(whole, fit: BoxFit.fill, gaplessPlayback: true, excludeFromSemantics: true),
              if (sharp != null)
                Positioned(
                  left: sharp.part.left * w,
                  top: sharp.part.top * h,
                  width: sharp.part.width * w,
                  height: sharp.part.height * h,
                  child: Image.memory(sharp.png, key: Key('${widget.name}-sharp-$i'), fit: BoxFit.fill, gaplessPlayback: true, excludeFromSemantics: true),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _sheet(BuildContext context) {
    final zoomed = zoom > 1;
    final media = MediaQuery.of(context);
    return Listener(
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: MediaQuery(
        // Zoomed, a finger on the page belongs to the page, not to the sheet or tab around it.
        data: zoomed ? media.copyWith(gestureSettings: const DeviceGestureSettings(touchSlop: 8)) : media,
        child: Builder(
          builder: (context) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTapDown: (d) => _tapped = d.localPosition,
            onDoubleTap: _twice,
            onPanUpdate: zoomed ? _pan : null,
            onPanEnd: zoomed ? _throw : null,
            child: Stack(children: [
              Positioned(
                left: -_dx,
                top: 0,
                bottom: 0,
                width: _view.width * zoom,
                child: ListView.builder(
                  key: Key('${widget.name}-pdf'),
                  controller: _scroll,
                  physics: zoomed || _pinching ? const NeverScrollableScrollPhysics() : null,
                  padding: EdgeInsets.symmetric(horizontal: _edge * zoom),
                  itemCount: _total,
                  itemExtentBuilder: (i, _) => i >= _total ? null : _height(i) * zoom,
                  itemBuilder: (_, i) => _page(i),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_drawing) {
      return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [const MiniSpinner(), const SizedBox(height: 10), Text('Drawing the pages', style: T.small.copyWith(color: C.text2))]));
    }
    if (_failed) return widget.failed(_open);
    return Column(children: [
      Expanded(
        child: Stack(children: [
          Positioned.fill(
            child: LayoutBuilder(builder: (context, box) {
              _view = box.biggest;
              return _sheet(context);
            }),
          ),
          Positioned(
            right: 20,
            bottom: 12,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.border)),
                child: Text(zoom > 1 ? '${_at + 1} of $_total  ${(zoom * 100).round()}%' : '${_at + 1} of $_total', key: Key('${widget.name}-page-number'), style: T.monoSmall),
              ),
            ),
          ),
        ]),
      ),
      if (widget.thumbs && _total > 1)
        SizedBox(
          height: 74,
          child: ListView.builder(
            key: Key('${widget.name}-thumbs'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            itemCount: _total,
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Semantics(
                button: true,
                selected: i == _at,
                label: 'Go to page ${i + 1}',
                child: GestureDetector(
                  key: Key('${widget.name}-thumb-$i'),
                  onTap: () => _jump(i),
                  child: Container(
                    width: 42,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(5), border: Border.all(color: i == _at ? (widget.accent ?? C.greenBright) : C.border, width: i == _at ? 2 : 1)),
                    child: _thumbs[i] == null ? null : Image.memory(_thumbs[i]!, fit: BoxFit.cover, alignment: Alignment.topCenter, gaplessPlayback: true, excludeFromSemantics: true),
                  ),
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// BI26122571: a document's face on deck's shelf: its real first page when the phone already holds the PDF, otherwise a
/// drawn page in deck's paper and gold, with the title set on it and a sketch of what that kind of paper looks like.
/// The drawn page always shows first, so the shelf never waits for a picture.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../data/deck_docs.dart';
import '../../data/deck_files_native.dart' if (dart.library.js_interop) '../../data/deck_files_web.dart';
import '../../data/deck_shelf.dart';
import '../../theme.dart';
import '../brand.dart';
import '../views/deck_doc.dart' show DeckPdfSource;

const _paper = Color(0xFFF3ECDD), _ink = Color(0xFF2A251C), _faint = Color(0xFFCFC3A8), _gold = Color(0xFF9A6B1F);

IconData deckKindIcon(DeckKind k) => switch (k) {
      DeckKind.letter => Icons.mail_rounded,
      DeckKind.quotation => Icons.sell_rounded,
      DeckKind.invoice => Icons.receipt_long_rounded,
      DeckKind.agreement => Icons.handshake_rounded,
      DeckKind.review => Icons.fact_check_rounded,
      DeckKind.onePager => Icons.article_rounded,
      DeckKind.guide => Icons.menu_book_rounded,
      DeckKind.catalogue => Icons.grid_view_rounded,
      DeckKind.notes => Icons.sticky_note_2_rounded,
      DeckKind.document => Icons.description_rounded,
    };

/// First pages of the PDFs already on the phone, drawn one at a time and only for tiles still on screen.
class DeckCovers {
  DeckCovers._();
  static final instance = DeckCovers._();

  Map<String, ({String path, int rev})> _kept = const {};
  final _drawn = <String, Uint8List>{};
  Future<void> _line = Future.value();

  Future<void> refresh() async => _kept = await DeckFiles.all();

  @visibleForTesting
  void holdForTesting(Map<String, ({String path, int rev})> kept) {
    _kept = kept;
    _drawn.clear();
  }

  /// The kept file, when it is the present revision: an older page would show what the document no longer says.
  String? _path(DeckDoc d) {
    final k = _kept[d.id];
    return k != null && k.rev >= d.rev ? k.path : null;
  }

  Uint8List? ready(DeckDoc d) => _drawn[_path(d)];

  Future<Uint8List?> draw(DeckDoc d, DeckPdfSource source, bool Function() wanted) {
    final path = _path(d);
    if (path == null) return Future.value();
    final job = _line.then((_) async {
      if (_drawn[path] case final p?) return p;
      if (!wanted()) return null;
      try {
        final page = (await source.draw(path, first: 0, pages: 1, width: 420))?.pages.firstOrNull;
        if (page == null) return null;
        if (_drawn.length >= 60) _drawn.remove(_drawn.keys.first);
        return _drawn[path] = page;
      } catch (_) {
        return null; // The drawn cover stays.
      }
    });
    _line = job;
    return job;
  }
}

class DeckCover extends StatefulWidget {
  const DeckCover(this.doc, {super.key, this.mini = false});
  final DeckDoc doc;

  /// The small page beside a row in the list: the sketch alone, as its title stands next to it.
  final bool mini;

  @override
  State<DeckCover> createState() => _DeckCoverState();
}

class _DeckCoverState extends State<DeckCover> {
  Uint8List? _page;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _look();
  }

  @override
  void didUpdateWidget(DeckCover old) {
    super.didUpdateWidget(old);
    if (old.doc.id != widget.doc.id || old.doc.rev != widget.doc.rev) _page = null;
    if (_page == null) _look();
  }

  void _look() {
    final d = widget.doc;
    if (_page != null || (_page = DeckCovers.instance.ready(d)) != null) return;
    DeckCovers.instance.draw(d, DeckPdfSource.of(AppScope.of(context).api), () => mounted && widget.doc.id == d.id).then((p) {
      if (p != null && mounted && widget.doc.id == d.id) setState(() => _page = p);
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.doc, page = _page;
    final kind = deckKindOf(d);
    final mini = widget.mini;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _paper,
        borderRadius: BorderRadius.circular(mini ? 4 : 8),
        boxShadow: mini ? null : const [BoxShadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 4))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(mini ? 4 : 8),
        child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 220),
          child: page != null
              ? SizedBox.expand(
                  key: const ValueKey('page'),
                  child: Stack(fit: StackFit.expand, children: [
                    Image.memory(page, fit: BoxFit.cover, alignment: Alignment.topCenter, gaplessPlayback: true, excludeFromSemantics: true),
                    if (!mini)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.fromLTRB(10, 7, 10, 8),
                          color: _paper.withValues(alpha: 0.96),
                          child: Text(d.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4),
                              style: T.w600(T.small).copyWith(color: _ink, height: 1.25)),
                        ),
                      ),
                  ]),
                )
              : SizedBox.expand(key: const ValueKey('drawn'), child: mini ? CustomPaint(painter: _Sketch(kind, mini: true)) : _drawnPage(d, kind)),
        ),
      ),
    );
  }

  Widget _drawnPage(DeckDoc d, DeckKind kind) => LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth;
        final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4);
        final size = (w * 0.088).clamp(10.5, 17.0);
        final pad = w * 0.09;
        final style = T.body.copyWith(fontSize: size, height: 1.28, fontWeight: FontWeight.w700, color: _ink, letterSpacing: -0.1);
        return Stack(fit: StackFit.expand, children: [
          // The band at the head and the spine of a bound one are the kind's tint, all from deck's gold.
          Align(alignment: Alignment.topCenter, child: Container(height: 4, color: Brand.deck.accent)),
          if (kind == DeckKind.guide || kind == DeckKind.catalogue) Align(alignment: Alignment.centerLeft, child: Container(width: w * 0.045, color: Brand.deck.lo)),
          Padding(
            padding: EdgeInsets.fromLTRB(pad, pad + 3, pad, pad),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(deckKindIcon(kind), size: size * 0.95, color: _gold),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(kind.label, maxLines: 1, overflow: TextOverflow.ellipsis, textScaler: scaler, style: T.tiny.copyWith(fontSize: size * 0.76, color: _gold, fontWeight: FontWeight.w700)),
                ),
              ]),
              SizedBox(height: w * 0.045),
              Expanded(
                flex: 5,
                child: LayoutBuilder(
                  builder: (context, b) => Text(d.title,
                      textScaler: scaler, maxLines: math.max(1, b.maxHeight ~/ (scaler.scale(size) * 1.28)), overflow: TextOverflow.ellipsis, style: style),
                ),
              ),
              SizedBox(height: w * 0.04),
              Expanded(flex: 4, child: CustomPaint(size: Size.infinite, painter: _Sketch(kind))),
            ]),
          ),
        ]);
      });
}

/// What that kind of paper looks like from across the room.
class _Sketch extends CustomPainter {
  const _Sketch(this.kind, {this.mini = false});
  final DeckKind kind;
  final bool mini;

  @override
  void paint(Canvas canvas, Size size) {
    if (mini) {
      canvas.drawRect(Rect.fromLTWH(0, 0, size.width, 3), Paint()..color = Brand.deck.accent);
      canvas.translate(size.width * 0.15, size.height * 0.2);
      size = Size(size.width * 0.7, size.height * 0.65);
    }
    final w = size.width, h = size.height;
    final line = Paint()..color = _faint;
    final gold = Paint()..color = Brand.deck.accent;
    final t = math.max(1.6, h * 0.045);
    void bar(double x, double y, double width, [Paint? p]) =>
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x * w, y * h, width * w, t), Radius.circular(t / 2)), p ?? line);
    void box(double x, double y, double bw, double bh, Paint p) =>
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x * w, y * h, bw * w, bh * h), const Radius.circular(2.5)), p);
    final stroke = Paint()
      ..color = Brand.deck.lo
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.1, t * 0.55)
      ..strokeCap = StrokeCap.round;
    void sign(double x, double y) => canvas.drawPath(
        Path()
          ..moveTo(x * w, y * h)
          ..cubicTo((x + .06) * w, (y - .2) * h, (x + .1) * w, (y + .14) * h, (x + .17) * w, (y - .06) * h)
          ..quadraticBezierTo((x + .22) * w, (y - .14) * h, (x + .32) * w, y * h),
        stroke);
    switch (kind) {
      case DeckKind.quotation || DeckKind.invoice:
        box(0, 0, 1, .15, Paint()..color = Brand.deck.tint(0.45));
        for (var i = 0; i < 3; i++) {
          bar(0, .27 + i * .17, .55);
          bar(.78, .27 + i * .17, .22);
        }
        if (kind == DeckKind.invoice) {
          box(.6, .8, .4, .18, gold);
        } else {
          bar(.62, .86, .38, gold);
        }
      case DeckKind.letter:
        for (final (i, l) in const [.4, 1.0, .94, .98, .62].indexed) {
          bar(0, .02 + i * .15, l);
        }
        sign(0, .92);
      case DeckKind.agreement:
        for (final (i, l) in const [1.0, .95, 1.0, .7].indexed) {
          bar(0, .02 + i * .15, l);
        }
        sign(.02, .84);
        sign(.58, .84);
        bar(0, .94, .4);
        bar(.56, .94, .4);
      case DeckKind.review:
        for (var i = 0; i < 4; i++) {
          final y = .06 + i * .25;
          canvas.drawPath(
              Path()
                ..moveTo(.01 * w, (y + .02) * h)
                ..lineTo(.05 * w, (y + .08) * h)
                ..lineTo(.13 * w, (y - .05) * h),
              stroke);
          bar(.22, y, const [.78, .6, .7, .5][i]);
        }
      case DeckKind.guide:
        for (var i = 0; i < 4; i++) {
          final y = .05 + i * .25;
          canvas.drawCircle(Offset(.05 * w, y * h + t / 2), math.max(2, h * .05), gold);
          bar(.18, y, const [.8, .65, .75, .5][i]);
        }
      case DeckKind.catalogue:
        for (var i = 0; i < 6; i++) {
          box((i % 3) * .35, (i ~/ 3) * .52, .3, .44, i == 0 || i == 4 ? (Paint()..color = Brand.deck.tint(0.7)) : line);
        }
      case DeckKind.onePager:
        box(0, 0, 1, .36, Paint()..color = Brand.deck.tint(0.45));
        for (final (i, l) in const [.45, .42, .38].indexed) {
          bar(0, .5 + i * .17, l);
          bar(.55, .5 + i * .17, l);
        }
      case DeckKind.notes:
        for (final (i, l) in const [.85, .6, .9, .45, .7].indexed) {
          bar(.08, .02 + i * .2, l);
        }
        canvas.drawRect(Rect.fromLTWH(0, 0, math.max(1.5, w * .015), h), gold);
      case DeckKind.document:
        for (final (i, l) in const [1.0, .94, .98, .9, .55].indexed) {
          bar(0, .02 + i * .19, l);
        }
    }
  }

  @override
  bool shouldRepaint(_Sketch old) => old.kind != kind || old.mini != mini;
}

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:kit_tokens/kit_tokens.dart';

/// The five tile sizes (sail's tiles canon, section 3): columns by rows of one unit.
enum KitTileSize {
  small('S', 'Small', 1, 1),
  wide('W', 'Wide', 2, 1),
  tall('T', 'Tall', 1, 2),
  large('L', 'Large', 2, 2),
  full('F', 'Full', 99, 2);

  const KitTileSize(this.code, this.label, this.cols, this.rows);
  final String code, label;
  final int cols, rows;

  static KitTileSize? of(Object? code) {
    for (final s in values) {
      if (s.code == code) return s;
    }
    return null;
  }
}

/// How one page's tiles are arranged: their order, the sizes picked by hand, and the hidden ones.
@immutable
class KitTileLayout {
  const KitTileLayout({this.order = const [], this.sizes = const {}, this.hidden = const {}, this.at = 0});
  final List<String> order;
  final Map<String, KitTileSize> sizes;
  final Set<String> hidden;

  /// When it was arranged (ms); the newest wins between devices.
  final int at;

  bool get untouched => order.isEmpty && sizes.isEmpty && hidden.isEmpty;

  factory KitTileLayout.fromJson(Object? v) {
    if (v is! Map) return const KitTileLayout();
    final tiles = v['tiles'] is List ? v['tiles'] as List : const <Object?>[];
    return KitTileLayout(
      order: [for (final t in tiles) if (t is Map && t['id'] is String) t['id'] as String],
      sizes: {
        for (final t in tiles)
          if (t is Map && t['id'] is String && KitTileSize.of(t['size']) != null) t['id'] as String: KitTileSize.of(t['size'])!,
      },
      hidden: {for (final h in v['hidden'] is List ? v['hidden'] as List : const <Object?>[]) '$h'},
      at: v['at'] is num ? (v['at'] as num).toInt() : 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'v': 1,
        'tiles': [for (final id in order) {'id': id, if (sizes[id] != null) 'size': sizes[id]!.code}],
        'hidden': hidden.toList(),
        'at': at,
      };

  KitTileLayout copyWith({List<String>? order, Map<String, KitTileSize>? sizes, Set<String>? hidden, int? at}) =>
      KitTileLayout(order: order ?? this.order, sizes: sizes ?? this.sizes, hidden: hidden ?? this.hidden, at: at ?? this.at);
}

/// [items] in the saved order. Ones not in it keep their own order after the placed ones; saved ids that are gone are
/// dropped.
List<X> applyTileOrder<X>(List<X> items, String Function(X) idOf, List<String> saved) {
  final pos = {for (var i = 0; i < saved.length; i++) saved[i]: i};
  final placed = items.where((x) => pos.containsKey(idOf(x))).toList()..sort((a, b) => pos[idOf(a)]!.compareTo(pos[idOf(b)]!));
  return [...placed, ...items.where((x) => !pos.containsKey(idOf(x)))];
}

/// One tile. Until a size is picked it keeps its own height: across the page, or [span] columns of it.
class KitTile {
  const KitTile({
    required this.id,
    required this.name,
    required this.child,
    this.span,
    this.sizes = const [KitTileSize.small, KitTileSize.wide, KitTileSize.tall, KitTileSize.large, KitTileSize.full],
    this.pinned = false,
    this.heading,
    this.onOpen,
  });

  /// Stable across builds: it is what the arrangement is saved under.
  final String id;

  /// What a person calls it, read aloud and printed on its picture.
  final String name;
  final Widget child;

  /// 1 or 2 columns for a figure that shares its row; null for a card as wide as the page.
  final int? span;

  /// The sizes it can take; empty for a tile that only has its own shape.
  final List<KitTileSize> sizes;

  /// What needs a person stays put: drawn first, never moved, resized or hidden. Its picture can still be saved.
  final bool pinned;

  /// Drawn above it while the page is in its own order.
  final Widget? heading;

  /// Opens the whole of a tile whose size cuts it short.
  final VoidCallback? onOpen;
}

/// Where a tile of a chosen size sits, in columns and row units.
typedef KitTilePlace = ({int col, int row, int cols, int rows});

/// Fills gaps in reading order: each tile takes the first hole it fits, top to bottom, left to right.
List<KitTilePlace> placeTiles(List<KitTileSize> sizes, int columns) {
  final taken = <(int, int)>{};
  final out = <KitTilePlace>[];
  for (final s in sizes) {
    final w = math.min(s.cols, columns), h = s.rows;
    for (var r = 0;; r++) {
      var done = false;
      for (var c = 0; c + w <= columns && !done; c++) {
        final cells = [for (var y = r; y < r + h; y++) for (var x = c; x < c + w; x++) (y, x)];
        if (cells.any(taken.contains)) continue;
        taken.addAll(cells);
        out.add((col: c, row: r, cols: w, rows: h));
        done = true;
      }
      if (done) break;
    }
  }
  return out;
}

/// The picture of a tile, as a caller needs it to save or share.
typedef KitTilePicture = Future<Uint8List> Function();

/// Tiles a person can arrange. A long press lifts one and the others make room; a long press let go in place opens its
/// menu: move earlier, move later, size, hide, and its picture. Built on Flutter's own drag, so a swipe still scrolls.
class KitTileGrid extends StatefulWidget {
  const KitTileGrid({
    super.key,
    required this.tiles,
    this.layout = const KitTileLayout(),
    required this.onChanged,
    this.onPicture,
    this.present,
    this.product = '',
    this.gap = 14,
    this.wideFrom = 600,
    this.ground = TokenColors.bg,
  });

  final List<KitTile> tiles;
  final KitTileLayout layout;
  final ValueChanged<KitTileLayout> onChanged;

  /// Called with a tile's PNG and whether to share it, save it, or save it as JPEG. Null leaves the picture items out.
  final Future<void> Function(BuildContext context, KitTile tile, KitTilePictureUse use, KitTilePicture picture)? onPicture;

  /// How the menu is shown; a plain dialog when not given.
  final Future<void> Function(BuildContext context, WidgetBuilder menu)? present;

  /// The small mark at the foot of a picture.
  final String product;
  final double gap, wideFrom;
  final Color ground;

  /// One row unit (canon section 3).
  static const unit = 158.0;

  @override
  State<KitTileGrid> createState() => KitTileGridState();
}

enum KitTilePictureUse { save, saveJpeg, share }

class KitTileGridState extends State<KitTileGrid> {
  List<String>? _preview;
  String? _dragging, _settled;
  Offset _from = Offset.zero;
  bool _moved = false;
  final _bounds = <String, GlobalKey>{};

  /// A tile that changes rows under the finger is moved, not rebuilt, so the drag that is moving it stays alive.
  final _frames = <String, GlobalKey>{};

  List<KitTile> get _movable => [for (final t in widget.tiles) if (!t.pinned) t];

  List<KitTile> get _shown {
    final base = applyTileOrder([for (final t in _movable) if (!widget.layout.hidden.contains(t.id)) t], (t) => t.id, widget.layout.order);
    return _preview == null ? base : applyTileOrder(base, (t) => t.id, _preview!);
  }

  void _save(KitTileLayout l) => widget.onChanged(l.copyWith(at: DateTime.now().millisecondsSinceEpoch));

  /// The whole order, hidden tiles kept in their places, with the shown ones as [shown].
  List<String> _withHidden(List<String> shown) {
    final all = applyTileOrder([for (final t in _movable) t.id], (x) => x, widget.layout.order);
    final next = [...shown];
    for (final (i, id) in all.indexed) {
      if (!next.contains(id)) next.insert(math.min(i, next.length), id);
    }
    return next;
  }

  void _hover(String dragged, String over) {
    final ids = [for (final t in _shown) t.id];
    final from = ids.indexOf(dragged), to = ids.indexOf(over);
    if (from < 0 || to < 0 || from == to) return;
    ids
      ..removeAt(from)
      ..insert(to, dragged);
    HapticFeedback.selectionClick();
    setState(() => _preview = ids);
  }

  void _drop() {
    if (_dragging == null) return;
    final id = _dragging!, changed = _preview != null;
    final ids = [for (final t in _shown) t.id];
    setState(() {
      _preview = null;
      _dragging = null;
      _settled = changed ? id : null;
    });
    if (changed) {
      HapticFeedback.lightImpact();
      _save(widget.layout.copyWith(order: _withHidden(ids)));
    } else if (!_moved) {
      openMenu(widget.tiles.firstWhere((t) => t.id == id));
    }
  }

  void _step(KitTile t, int by) {
    final ids = [for (final x in _shown) x.id];
    final i = ids.indexOf(t.id), to = i + by;
    if (i < 0 || to < 0 || to >= ids.length) return;
    ids
      ..removeAt(i)
      ..insert(to, t.id);
    _save(widget.layout.copyWith(order: _withHidden(ids)));
    SemanticsService.sendAnnouncement(View.of(context), '${t.name}, now ${to + 1} of ${ids.length}', Directionality.of(context));
  }

  void _size(KitTile t, KitTileSize? s) {
    final sizes = {...widget.layout.sizes};
    s == null ? sizes.remove(t.id) : sizes[t.id] = s;
    _save(widget.layout.copyWith(order: _withHidden([for (final x in _shown) x.id]), sizes: sizes));
  }

  void _hide(KitTile t) => _save(widget.layout.copyWith(order: _withHidden([for (final x in _shown) x.id]), hidden: {...widget.layout.hidden, t.id}));

  Future<void> _present(WidgetBuilder menu) =>
      widget.present?.call(context, menu) ?? showDialog<void>(context: context, builder: (c) => Dialog(backgroundColor: TokenColors.bgRaised, child: menu(c)));

  Future<void> openMenu(KitTile t) => _present((ctx) {
        final ids = [for (final x in _shown) x.id];
        final i = ids.indexOf(t.id);
        final now = widget.layout.sizes[t.id];
        Widget item(String key, String label, IconData icon, VoidCallback? go) => ListTile(
              key: Key('tile-$key'),
              dense: true,
              enabled: go != null,
              leading: Icon(icon, size: 20),
              title: Text(label),
              onTap: go == null
                  ? null
                  : () {
                      Navigator.pop(ctx);
                      go();
                    },
            );
        return SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 6), child: Text(t.name, style: TokenType.body.copyWith(fontWeight: FontWeight.w600))),
            if (!t.pinned) ...[
              item('earlier', 'Move earlier', Icons.arrow_upward_rounded, i > 0 ? () => _step(t, -1) : null),
              item('later', 'Move later', Icons.arrow_downward_rounded, i >= 0 && i < ids.length - 1 ? () => _step(t, 1) : null),
              if (t.sizes.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: Wrap(spacing: 6, children: [
                    for (final s in <KitTileSize?>[null, ...t.sizes])
                      ChoiceChip(
                        key: Key('tile-size-${s?.code ?? 'own'}'),
                        label: Text(s?.label ?? 'As it was'),
                        selected: now == s,
                        onSelected: (_) {
                          Navigator.pop(ctx);
                          _size(t, s);
                        },
                      ),
                  ]),
                ),
              item('hide', 'Hide', Icons.visibility_off_rounded, () => _hide(t)),
            ],
            if (widget.onPicture != null) ...[
              item('save', 'Save image', Icons.image_outlined, () => _picture(t, KitTilePictureUse.save)),
              item('jpeg', 'Save as JPEG', Icons.photo_outlined, () => _picture(t, KitTilePictureUse.saveJpeg)),
              item('share', 'Share', Icons.ios_share_rounded, () => _picture(t, KitTilePictureUse.share)),
            ],
            const SizedBox(height: 8),
          ]),
        );
      });

  Future<void> _picture(KitTile t, KitTilePictureUse use) async {
    // The menu closes and the tile is painted plain before it is copied.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await widget.onPicture!(context, t, use, () => picture(t));
  }

  /// The tile as it is on screen (what is veiled stays veiled), three times its size, on the page's ground with its
  /// title, the date and the product's mark. At most 4096 px on the longest side.
  Future<Uint8List> picture(KitTile t) async {
    final box = _bounds[t.id]!.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    const pad = 24.0, head = 30.0, foot = 26.0;
    final w = box.size.width + pad * 2, h = box.size.height + pad * 2 + head + foot;
    final scale = math.min(3.0, 4096 / math.max(w, h));
    final tile = await box.toImage(pixelRatio: scale);
    final rec = ui.PictureRecorder();
    final c = Canvas(rec)
      ..scale(scale)
      ..drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = widget.ground);
    void text(String s, Offset at, TextStyle style, {bool right = false}) {
      final p = TextPainter(text: TextSpan(text: s, style: style), textDirection: TextDirection.ltr, maxLines: 1, ellipsis: '…')..layout(maxWidth: w - pad * 2);
      p.paint(c, right ? Offset(w - pad - p.width, at.dy) : at);
      p.dispose();
    }

    final now = DateTime.now();
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    text(t.name, const Offset(pad, pad - 4), TokenType.body.copyWith(fontWeight: FontWeight.w600));
    c.drawImageRect(tile, Rect.fromLTWH(0, 0, tile.width.toDouble(), tile.height.toDouble()), Rect.fromLTWH(pad, pad + head, box.size.width, box.size.height), Paint()..filterQuality = FilterQuality.high);
    text('${now.day} ${months[now.month - 1]} ${now.year}', Offset(pad, h - pad - 10), TokenType.tiny);
    if (widget.product.isNotEmpty) text(widget.product, Offset(pad, h - pad - 10), TokenType.tiny, right: true);
    final img = await rec.endRecording().toImage((w * scale).round(), (h * scale).round());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    tile.dispose();
    img.dispose();
    return bytes!.buffer.asUint8List();
  }

  /// While a tile is held near the top or bottom of the page, the page moves under it.
  void _edge(DragUpdateDetails d) {
    if ((d.globalPosition - _from).distance > 12) _moved = true;
    final s = Scrollable.maybeOf(context);
    final box = s?.context.findRenderObject();
    if (s == null || box is! RenderBox || s.position.axis != Axis.vertical) return;
    final y = box.globalToLocal(d.globalPosition).dy, h = box.size.height;
    final by = y < 70 ? y - 70 : (y > h - 70 ? y - h + 70 : 0.0);
    if (by == 0) return;
    s.position.jumpTo((s.position.pixels + by * 0.25).clamp(s.position.minScrollExtent, s.position.maxScrollExtent));
  }

  Widget _frame(KitTile t, double width, {double? height}) {
    final key = _bounds.putIfAbsent(t.id, GlobalKey.new);
    final body = RepaintBoundary(
      key: key,
      child: height == null ? t.child : SizedBox(width: width, height: height, child: _CutTile(onOpen: t.onOpen, child: t.child)),
    );
    if (t.pinned) {
      return Semantics(
        customSemanticsActions: {if (widget.onPicture != null) const CustomSemanticsAction(label: 'Tile options'): () => openMenu(t)},
        child: GestureDetector(key: Key('tile-${t.id}'), onLongPress: widget.onPicture == null ? null : () => openMenu(t), child: body),
      );
    }
    final calm = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final settled = _settled == t.id && !calm;
    return Semantics(
      key: _frames.putIfAbsent(t.id, GlobalKey.new),
      customSemanticsActions: {const CustomSemanticsAction(label: 'Tile options'): () => openMenu(t)},
      child: DragTarget<String>(
        key: Key('tile-${t.id}'),
        onWillAcceptWithDetails: (d) {
          if (d.data != t.id) _hover(d.data, t.id);
          return true;
        },
        builder: (context, _, __) => LongPressDraggable<String>(
          data: t.id,
          delay: const Duration(milliseconds: 350),
          onDragStarted: () => setState(() {
            _dragging = t.id;
            _settled = null;
            _moved = false;
            _from = Offset.zero;
          }),
          onDragUpdate: (d) {
            if (_from == Offset.zero) _from = d.globalPosition - d.delta;
            _edge(d);
          },
          onDragEnd: (_) => _drop(),
          feedback: Material(
            type: MaterialType.transparency,
            child: Transform.scale(
              scale: 1.03,
              child: Container(
                width: width,
                height: height,
                constraints: const BoxConstraints(maxHeight: 340),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(TokenSize.rLg), boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 18, offset: Offset(0, 8))]),
                child: SingleChildScrollView(physics: const NeverScrollableScrollPhysics(), child: t.child),
              ),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.25, child: height == null ? t.child : SizedBox(width: width, height: height, child: _CutTile(child: t.child))),
          child: TweenAnimationBuilder<double>(
            key: ValueKey('settle-${t.id}-$settled'),
            tween: Tween(begin: settled ? 1.03 : 1, end: 1),
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutBack,
            builder: (context, s, child) => Transform.scale(scale: s, child: child),
            child: body,
          ),
        ),
      ),
    );
  }

  Widget _headed(KitTile t, Widget w) =>
      t.heading == null ? w : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [t.heading!, w]);

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth >= widget.wideFrom ? 4 : 2;
        final gap = widget.gap;
        final cell = (c.maxWidth - gap * (cols - 1)) / cols;
        double across(int n) => cell * n + gap * (n - 1);
        final unit = KitTileGrid.unit * math.max(1.0, MediaQuery.textScalerOf(context).scale(14) / 14);
        final own = widget.layout.untouched && _preview == null;
        final shown = _shown;

        final rows = <Widget>[];
        void add(Widget w) {
          if (rows.isNotEmpty) rows.add(SizedBox(height: gap));
          rows.add(w);
        }

        for (final t in widget.tiles.where((t) => t.pinned)) {
          add(_headed(t, _frame(t, c.maxWidth)));
        }
        for (var i = 0; i < shown.length;) {
          final size = widget.layout.sizes[shown[i].id];
          // A tile that shares its row, Small or Wide, keeps its own height, so a row of figures stays one row.
          bool flows(KitTile t) {
            final s = widget.layout.sizes[t.id];
            return t.span != null && (s == null || s == KitTileSize.small || s == KitTileSize.wide);
          }

          if (flows(shown[i])) {
            final line = <(KitTile, int)>[];
            var used = 0;
            while (i < shown.length && flows(shown[i])) {
              final span = widget.layout.sizes[shown[i].id]?.cols ?? shown[i].span!.clamp(1, 2);
              if (used + span > cols) break;
              line.add((shown[i], span));
              used += span;
              i++;
            }
            add(IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final (k, (t, span)) in line.indexed) ...[
                  if (k > 0) SizedBox(width: gap),
                  SizedBox(width: across(span), child: _frame(t, across(span))),
                ],
              ]),
            ));
          } else if (size == null) {
            add(own ? _headed(shown[i], _frame(shown[i], c.maxWidth)) : _frame(shown[i], c.maxWidth));
            i++;
          } else {
            final band = <KitTile>[];
            while (i < shown.length && widget.layout.sizes[shown[i].id] != null && !flows(shown[i])) {
              band.add(shown[i++]);
            }
            final places = placeTiles([for (final t in band) widget.layout.sizes[t.id]!], cols);
            double tall(int n) => unit * n + gap * (n - 1);
            final deep = places.fold(0, (a, p) => math.max(a, p.row + p.rows));
            add(SizedBox(
              height: tall(deep),
              child: Stack(clipBehavior: Clip.none, children: [
                for (final (k, p) in places.indexed)
                  Positioned(
                    left: p.col * (cell + gap),
                    top: p.row * (unit + gap),
                    width: across(p.cols),
                    height: tall(p.rows),
                    child: _frame(band[k], across(p.cols), height: tall(p.rows)),
                  ),
              ]),
            ));
          }
        }
        if (!widget.layout.untouched) {
          final hidden = [for (final t in _movable) if (widget.layout.hidden.contains(t.id)) t];
          add(Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
            if (hidden.isNotEmpty)
              TextButton(
                key: const Key('tiles-hidden'),
                onPressed: () => _present((ctx) => SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        for (final t in hidden)
                          ListTile(
                            key: Key('tile-show-${t.id}'),
                            title: Text(t.name),
                            trailing: const Icon(Icons.add_rounded),
                            onTap: () {
                              Navigator.pop(ctx);
                              _save(widget.layout.copyWith(hidden: {...widget.layout.hidden}..remove(t.id)));
                            },
                          ),
                      ]),
                    )),
                child: Text('${hidden.length} hidden'),
              ),
            TextButton(key: const Key('tiles-reset'), onPressed: () => _save(const KitTileLayout()), child: const Text('Put the tiles back')),
          ]));
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
      });
}

/// A tile at a chosen size: laid out at a readable width, cut at the bottom with a way to the rest. It never scrolls.
class _CutTile extends StatefulWidget {
  const _CutTile({required this.child, this.onOpen});
  final Widget child;
  final VoidCallback? onOpen;

  /// Narrower than this and a card made for the page's width is drawn smaller rather than squeezed.
  static const readable = 250.0;

  @override
  State<_CutTile> createState() => _CutTileState();
}

class _CutTileState extends State<_CutTile> {
  bool _cut = false;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final w = math.max(c.maxWidth, _CutTile.readable);
        return ClipRRect(
          borderRadius: BorderRadius.circular(TokenSize.rLg),
          child: Stack(fit: StackFit.expand, children: [
            FittedBox(
              fit: BoxFit.fill,
              child: SizedBox(
                width: w,
                height: c.maxHeight * w / c.maxWidth,
                child: NotificationListener<ScrollMetricsNotification>(
                  onNotification: (n) {
                    final cut = n.metrics.maxScrollExtent > 1;
                    if (cut != _cut) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? setState(() => _cut = cut) : null);
                    return true;
                  },
                  child: SingleChildScrollView(
                    physics: const NeverScrollableScrollPhysics(),
                    // A card shorter than its tile fills it.
                    child: ConstrainedBox(constraints: BoxConstraints(minHeight: c.maxHeight * w / c.maxWidth), child: widget.child),
                  ),
                ),
              ),
            ),
            if (_cut)
              Align(
                alignment: Alignment.bottomCenter,
                child: GestureDetector(
                  onTap: widget.onOpen,
                  child: Container(
                    height: 38,
                    alignment: Alignment.bottomRight,
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: const [0, 0.55], colors: [TokenColors.panel.withValues(alpha: 0), TokenColors.panel])),
                    child: widget.onOpen == null ? null : Text('Open', style: TokenType.tiny.copyWith(color: TokenColors.text2, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
          ]),
        );
      });
}

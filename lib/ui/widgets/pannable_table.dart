import 'package:flutter/material.dart';

import '../../theme.dart';

/// BI26112907: Sconl, 29 Nov 2026: horizontal scrolling of module tables "feels strenuous"; every table has to be
/// easy to pan without hurting how it looks.
///
/// Three things make that so:
/// 1. **Fit first.** Each column is as wide as its content but never wider than about 60% of the screen, so a long
///    cell wraps instead of pushing the table off the side. Most module tables then fit with no scrolling at all.
/// 2. **When it still does not fit,** the table scrolls sideways with a thin always-visible bar and a soft fade on the
///    edge that has more, so it is clear there is more and where.
/// 3. **A full view** (the expand button, or a double tap): the table full screen at its natural size, panned freely
///    in any direction and pinch-zoomed, closed with the back button or a tap on the cross.
///
/// [build] makes the table with the column width this widget picks.
class PannableTable extends StatefulWidget {
  const PannableTable({super.key, required this.build, this.decoration, this.margin});

  final Table Function(TableColumnWidth columnWidth) build;
  final BoxDecoration? decoration;
  final EdgeInsetsGeometry? margin;

  @override
  State<PannableTable> createState() => _PannableTableState();
}

class _PannableTableState extends State<PannableTable> {
  final _scroll = ScrollController();
  bool _moreLeft = false, _moreRight = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_edges);
    WidgetsBinding.instance.addPostFrameCallback((_) => _edges());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _edges() {
    if (!mounted || !_scroll.hasClients) return;
    final p = _scroll.position;
    final l = p.pixels > 2, r = p.pixels < p.maxScrollExtent - 2;
    if (l != _moreLeft || r != _moreRight) {
      setState(() {
        _moreLeft = l;
        _moreRight = r;
      });
    }
  }

  void _openFull() {
    Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.black.withValues(alpha: 0.85),
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (ctx, _, _) => _FullTable(table: widget.build(const IntrinsicColumnWidth())),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final width = c.maxWidth.isFinite ? c.maxWidth : MediaQuery.of(context).size.width;
      final cap = (width * 0.62).clamp(140.0, 420.0);
      final table = widget.build(MinColumnWidth(const IntrinsicColumnWidth(), FixedColumnWidth(cap)));
      WidgetsBinding.instance.addPostFrameCallback((_) => _edges());
      final scrolling = _moreLeft || _moreRight;
      return Container(
        margin: widget.margin,
        decoration: widget.decoration,
        clipBehavior: widget.decoration == null ? Clip.none : Clip.antiAlias,
        child: Stack(children: [
          GestureDetector(
            onDoubleTap: _openFull,
            child: Scrollbar(
              controller: _scroll,
              thumbVisibility: scrolling,
              thickness: 3,
              radius: const Radius.circular(3),
              child: Padding(
                // BI26121517 (Sconl, 15 Dec 2026): the bar sits a little below the last row, not against it.
                padding: EdgeInsets.only(bottom: scrolling ? 14 : 0),
                child: SingleChildScrollView(
                  controller: _scroll,
                  scrollDirection: Axis.horizontal,
                  physics: const ClampingScrollPhysics(),
                  child: ConstrainedBox(constraints: BoxConstraints(minWidth: width), child: table),
                ),
              ),
            ),
          ),
          if (_moreLeft) const Positioned(left: 0, top: 0, bottom: 14, child: IgnorePointer(child: _EdgeFade(left: true))),
          if (_moreRight) const Positioned(right: 0, top: 0, bottom: 14, child: IgnorePointer(child: _EdgeFade(left: false))),
          if (scrolling)
            Positioned(
              right: 4,
              top: 4,
              child: Material(
                color: C.surface.withValues(alpha: 0.92),
                shape: const CircleBorder(side: BorderSide(color: C.border)),
                child: InkWell(
                  key: const ValueKey('table-full-view'),
                  customBorder: const CircleBorder(),
                  onTap: _openFull,
                  child: const Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(Icons.open_in_full_rounded, size: 14, color: C.text2),
                  ),
                ),
              ),
            ),
        ]),
      );
    });
  }
}

class _EdgeFade extends StatelessWidget {
  const _EdgeFade({required this.left});
  final bool left;

  @override
  Widget build(BuildContext context) => Container(
        width: 22,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: left ? Alignment.centerLeft : Alignment.centerRight,
            end: left ? Alignment.centerRight : Alignment.centerLeft,
            colors: [C.bg.withValues(alpha: 0.9), C.bg.withValues(alpha: 0)],
          ),
        ),
      );
}

class _FullTable extends StatelessWidget {
  const _FullTable({required this.table});
  final Table table;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Stack(children: [
          Positioned.fill(
            child: InteractiveViewer(
              constrained: false,
              minScale: 0.5,
              maxScale: 3,
              boundaryMargin: const EdgeInsets.all(80),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 56, 16, 24),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: C.panel,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: C.border),
                  ),
                  child: Padding(padding: const EdgeInsets.all(8), child: table),
                ),
              ),
            ),
          ),
          Positioned(
            right: 8,
            top: 8,
            child: IconButton.filledTonal(
              key: const ValueKey('table-full-close'),
              tooltip: 'Close',
              icon: const Icon(Icons.close_rounded),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
          Positioned(
            left: 16,
            top: 18,
            child: Text('Pinch to zoom, drag to pan', style: T.tiny.copyWith(color: C.text3)),
          ),
        ]),
      ),
    );
  }
}

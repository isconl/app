import 'package:flutter/material.dart';

import 'package:kit_ui/kit_ui.dart' show KitTile;

import '../../../data/tile_layouts.dart';
import '../../../theme.dart';
import '../app_tiles.dart';
import 'dash_tile.dart';
import 'stat_tile.dart';

/// One cell of a [DashboardGrid]: the tile and how many columns it spans.
class DashItem {
  const DashItem(this.child, {this.span = 1, this.id});

  /// What its place is kept under; its label when not given.
  final String? id;
  final Widget child;
  final int span;
}

/// Two columns on a phone, four from [wideFrom] up. A tile spans one or two
/// columns (never more than the grid has). Rows are as tall as their tallest
/// tile, so tiles in a row line up.
class DashboardGrid extends StatelessWidget {
  const DashboardGrid({super.key, required this.items, this.wideFrom = 600, this.page});

  /// BI26122411: the name its arrangement is kept under; null for a grid whose tiles stay put.
  final String? page;
  final List<DashItem> items;
  final double wideFrom;

  static String? _labelOf(Widget w) => switch (w) { StatTile(:final label) => label, DashTile(:final label) => label, _ => null };

  static int columnsFor(double width, {double wideFrom = 600}) =>
      width >= wideFrom ? 4 : 2;

  @override
  Widget build(BuildContext context) {
    if (page case final page?) {
      return AppTiles(page: page, gap: Sz.gap, tiles: [
        for (final (i, it) in items.indexed)
          if (it.id ?? _labelOf(it.child) ?? 'Tile ${i + 1}' case final name) KitTile(id: TileLayouts.slug(name), name: name, span: it.span.clamp(1, 2), child: it.child),
      ]);
    }
    return LayoutBuilder(
      builder: (context, c) {
        final cols = columnsFor(c.maxWidth, wideFrom: wideFrom);
        const gap = Sz.gap;
        final cell = (c.maxWidth - gap * (cols - 1)) / cols;
        final rows = <List<DashItem>>[];
        var row = <DashItem>[];
        var used = 0;
        for (final it in items) {
          final span = it.span.clamp(1, 2).clamp(1, cols);
          if (used + span > cols) {
            rows.add(row);
            row = [];
            used = 0;
          }
          row.add(DashItem(it.child, span: span));
          used += span;
        }
        if (row.isNotEmpty) rows.add(row);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var r = 0; r < rows.length; r++) ...[
              if (r > 0) const SizedBox(height: gap),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < rows[r].length; i++) ...[
                      if (i > 0) const SizedBox(width: gap),
                      SizedBox(
                        width:
                            cell * rows[r][i].span +
                            gap * (rows[r][i].span - 1),
                        child: rows[r][i].child,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

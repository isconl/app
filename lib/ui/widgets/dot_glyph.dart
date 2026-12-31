import 'package:flutter/material.dart';

import '../../theme.dart';

/// 5 Dec 2026 (Sconl: "like we did with the maps in the world clock cards, let us have a visual, or icon, in the same dot
/// style as the maps, for the different key dates types"): small pictures drawn as a 9 by 9 grid of dots, the shape in
/// the kind's colour and the rest of the grid as quiet dots, like the land around a country on the map.
const _glyphs = <String, List<String>>{
  // a cake with a candle
  'birthday': [
    '....#....',
    '....#....',
    '.........',
    '..#####..',
    '.#.#.#.#.',
    '.#######.',
    '.#######.',
    '#########',
    '.........',
  ],
  // a heart
  'anniversary': [
    '.........',
    '.##...##.',
    '####.####',
    '#########',
    '#########',
    '.#######.',
    '..#####..',
    '...###...',
    '....#....',
  ],
  // a mortarboard
  'graduation': [
    '.........',
    '....#....',
    '..#####..',
    '#########',
    '..#####.#',
    '..#####.#',
    '...###..#',
    '........#',
    '.........',
  ],
  // a briefcase
  'job': [
    '.........',
    '...###...',
    '...#.#...',
    '#########',
    '#########',
    '#...#...#',
    '#########',
    '#########',
    '.........',
  ],
  // a flag
  'deadline': [
    '.#.......',
    '.#####...',
    '.######..',
    '.#######.',
    '.#####...',
    '.#.......',
    '.#.......',
    '.#.......',
    '.#.......',
  ],
  // a star
  'star': [
    '....#....',
    '....#....',
    '...###...',
    '#########',
    '.#######.',
    '..#####..',
    '..##.##..',
    '.##...##.',
    '.#.....#.',
  ],
};

/// Which picture a key-date kind gets.
String glyphFor(String kind) {
  final k = kind.toLowerCase();
  if (k.contains('birth')) return 'birthday';
  if (k.contains('anniv') || k.contains('wedding') || k.contains('love')) return 'anniversary';
  if (k.contains('grad')) return 'graduation';
  if (k.contains('job') || k.contains('work') || k.contains('first')) return 'job';
  if (k.contains('deadline') || k.contains('due')) return 'deadline';
  return 'star';
}

class DotGlyph extends StatelessWidget {
  const DotGlyph({super.key, required this.kind, required this.color, this.size = 30});
  final String kind;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _DotGlyphPainter(_glyphs[glyphFor(kind)]!, color)),
      );
}

class _DotGlyphPainter extends CustomPainter {
  _DotGlyphPainter(this.rows, this.color);
  final List<String> rows;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final n = rows.length;
    final cell = size.width / n;
    final on = Paint()..color = color;
    final off = Paint()..color = C.text3.withValues(alpha: 0.18);
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < rows[r].length; c++) {
        final lit = rows[r][c] == '#';
        canvas.drawCircle(Offset((c + 0.5) * cell, (r + 0.5) * cell), cell * (lit ? 0.38 : 0.26), lit ? on : off);
      }
    }
  }

  @override
  bool shouldRepaint(_DotGlyphPainter o) => o.color != color || o.rows != rows;
}

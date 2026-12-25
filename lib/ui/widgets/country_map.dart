/// BI26120503: a country on the dot-matrix world map: the land around it as quiet dots, the country itself in its
/// colour, and its city as a glowing pin. Drawn from lib/util/world_map_data.dart; no network, no image files.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../../util/world_map_data.dart';

Uint8List? _land;
Uint8List get _landBits => _land ??= base64Decode(worldLandBase64);

bool _isLand(int r, int c) {
  if (r < 0 || r >= worldMapRows) return false;
  c = (c % worldMapCols + worldMapCols) % worldMapCols;
  final i = r * worldMapCols + c;
  return (_landBits[i >> 3] >> (i & 7)) & 1 == 1;
}

/// The cell a longitude and latitude fall in.
({int r, int c}) cellOf(double lon, double lat) =>
    (r: ((90 - lat) / worldMapRes).floor().clamp(0, worldMapRows - 1), c: ((lon + 180) / worldMapRes).floor().clamp(0, worldMapCols - 1));

/// Cities on the clock, by id: where the pin goes.
const worldClockPins = <String, (double, double)>{
  'nairobi': (36.82, -1.29),
  'dubai': (55.27, 25.20),
  'bucharest': (26.10, 44.43),
  'sofia': (23.32, 42.70),
  'johannesburg': (28.05, -26.20),
  'tallinn': (24.75, 59.44),
  'istanbul': (28.98, 41.01),
  'athens': (23.73, 37.98),
  'cairo': (31.24, 30.04),
  'budapest': (19.04, 47.50),
  'kuwait': (47.98, 29.38),
  'doha': (51.53, 25.29),
  'riyadh': (46.68, 24.71),
  'paris': (2.35, 48.86),
};

class CountryMap extends StatelessWidget {
  const CountryMap({super.key, required this.cityId, required this.color, this.span = 18, this.shift = Offset.zero});

  final String cityId;
  final Color color;

  /// Degrees of longitude shown at the least; a big country widens it so it fits.
  final double span;

  /// Moves the country off centre by a fraction of the box, so it stands clear of something in a corner.
  final Offset shift;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(key: Key('country-map-$cityId'), painter: _CountryMapPainter(cityId, color, span, shift), size: Size.infinite),
      );
}

class _CountryMapPainter extends CustomPainter {
  _CountryMapPainter(this.id, this.color, this.span, this.shift);
  final Offset shift;
  final String id;
  final Color color;
  final double span;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final cells = worldClockCountryCells[id] ?? const <int>[];
    final pin = worldClockPins[id];
    if (pin == null) return;
    final own = cells.toSet();
    // The window: the country's extent, padded, at least [span] degrees wide, shaped like the box.
    var r0 = 1 << 30, r1 = -1, c0 = 1 << 30, c1 = -1;
    for (final i in cells) {
      final r = i ~/ worldMapCols, c = i % worldMapCols;
      r0 = math.min(r0, r);
      r1 = math.max(r1, r);
      c0 = math.min(c0, c);
      c1 = math.max(c1, c);
    }
    final p = cellOf(pin.$1, pin.$2);
    if (cells.isEmpty) {
      r0 = r1 = p.r;
      c0 = c1 = p.c;
    }
    final cr = (r0 + r1) / 2, cc = (c0 + c1) / 2;
    final minCols = span / worldMapRes;
    var cols = math.max(minCols, (c1 - c0 + 1) * 1.5);
    var rows = cols * size.height / size.width;
    if (rows < (r1 - r0 + 1) * 1.4) {
      rows = (r1 - r0 + 1) * 1.4;
      cols = rows * size.width / size.height;
    }
    final cell = size.width / cols;
    final top = cr - rows * (0.5 + shift.dy), left = cc - cols * (0.5 + shift.dx);
    final land = Paint()..color = C.text3.withValues(alpha: 0.28);
    final mine = Paint()..color = color;
    final dot = cell * 0.36;
    for (var rr = top.floor(); rr <= (top + rows).ceil(); rr++) {
      for (var c = left.floor(); c <= (left + cols).ceil(); c++) {
        if (!_isLand(rr, c)) continue;
        final i = rr * worldMapCols + ((c % worldMapCols + worldMapCols) % worldMapCols);
        final o = Offset((c - left + 0.5) * cell, (rr - top + 0.5) * cell);
        canvas.drawCircle(o, dot, own.contains(i) ? mine : land);
      }
    }
    // The city: a soft halo and a bright core.
    final at = Offset(((pin.$1 + 180) / worldMapRes - left) * cell, ((90 - pin.$2) / worldMapRes - top) * cell);
    canvas.drawCircle(at, math.max(5, cell * 2.2), Paint()..color = color.withValues(alpha: 0.22));
    canvas.drawCircle(at, math.max(2.6, cell * 0.9), Paint()..color = Colors.white);
    canvas.drawCircle(at, math.max(1.6, cell * 0.55), mine);
  }

  @override
  bool shouldRepaint(_CountryMapPainter o) => o.id != id || o.color != color || o.span != span || o.shift != shift;
}

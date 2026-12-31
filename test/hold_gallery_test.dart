import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/data/hold_media.dart';
import 'package:isconl/ui/widgets/country_map.dart';
import 'package:isconl/util/world_map_data.dart';

// 5 Dec 2026: xHold Gallery (the mosaic, months, items), and the world clock's map data (BI26120503).
void main() {
  group('justified rows', () {
    test('every full row fills the width exactly and stays near the target height', () {
      final aspects = [1.5, 0.75, 1.0, 1.33, 1.78, 0.56, 1.0, 1.5, 1.5, 0.8];
      const width = 400.0, gap = 3.0;
      final rows = justifiedRows(aspects, width, target: 140, gap: gap);
      expect(rows.expand((r) => r).map((c) => c.index).toList(), List.generate(aspects.length, (i) => i));
      for (final r in rows.take(rows.length - 1)) {
        final w = r.fold<double>(0, (a, c) => a + c.w) + gap * (r.length - 1);
        expect(w, closeTo(width, 0.01));
        expect(r.first.h, lessThanOrEqualTo(140.01));
      }
    });

    test('a lone last photo is not stretched to the full width', () {
      final rows = justifiedRows([1.0], 400, target: 140);
      expect(rows.single.single.h, 140);
      expect(rows.single.single.w, 140);
    });
  });

  test('items read from hold, aspect clamped, unknown size square', () {
    final p = HoldMediaPage.from({
      'items': [
        {'path': 'a/IMG_1.jpg', 'name': 'IMG_1.jpg', 'kind': 'image', 'modified': '2026-03-01T09:00:00Z', 'thumb': 'ready', 'w': 4000, 'h': 3000},
        {'path': 'a/clip.mp4', 'kind': 'video', 'thumb': 'pending', 'w': 0, 'h': 0, 'duration': 12.5},
        {'path': 'a/pano.jpg', 'kind': 'image', 'w': 10000, 'h': 1000},
      ],
      'next': '240',
      'total': 900,
      'images': 850,
      'videos': 50,
    });
    expect(p.next, '240');
    expect(p.items[0].aspect, closeTo(4 / 3, 1e-9));
    expect(p.items[0].hasThumb, isTrue);
    expect(p.items[1].name, 'clip.mp4');
    expect(p.items[1].isVideo, isTrue);
    expect(p.items[1].aspect, 1);
    expect(p.items[1].duration, const Duration(milliseconds: 12500));
    expect(p.items[1].mime, 'video/mp4');
    expect(p.items[2].aspect, 3.0);
  });

  test('months group newest first, this year without the year, undated last', () {
    final now = DateTime(2026, 12, 5);
    HoldMediaItem at(String d) => HoldMediaItem(path: d, name: d, kind: 'image', modified: d.isEmpty ? null : DateTime.parse(d));
    final g = groupByMonth([at('2026-11-30'), at('2026-11-02'), at('2025-07-01'), at('')], now: now);
    expect(g.map((x) => x.label).toList(), ['November', 'July 2025', 'Undated']);
    expect(g.first.items.length, 2);
  });

  test('the world map has land where cities are, and each clock country has cells', () {
    expect(worldMapCols, 720);
    for (final id in worldClockPins.keys) {
      expect(worldClockCountryCells[id], isNotEmpty, reason: id);
    }
    final nairobi = cellOf(36.82, -1.29);
    expect(worldClockCountryCells['nairobi'], contains(nairobi.r * worldMapCols + nairobi.c));
  });

  testWidgets('a country map paints', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SizedBox(width: 120, height: 80, child: CountryMap(cityId: 'dubai', color: Colors.amber))));
    expect(find.byKey(const Key('country-map-dubai')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

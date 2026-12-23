import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/util/markdown.dart';

void main() {
  test('product names are picked out as whole words, casing kept', () {
    final s = productSpans('Log it in Tide, then hold the file in slate; a tidewater is not tide.');
    final named = s.where((t) => t.style != null).map((t) => t.text).toList();
    expect(named, ['Tide', 'slate', 'tide']);
    expect(s.map((t) => t.text).join(), 'Log it in Tide, then hold the file in slate; a tidewater is not tide.');
  });

  test('current names are green and retired ones are not (BI26122181)', () {
    final named = productSpans('QSail and portus serve beau; vela and fanfare are gone, QTide stays.')
        .where((t) => t.style != null)
        .map((t) => t.text)
        .toList();
    expect(named, ['QSail', 'portus', 'beau', 'QTide']);
  });
}

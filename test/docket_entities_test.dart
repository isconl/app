// BI26121223 (Sconl, 12 Dec 2026): Docket's Entities is never empty while the registries hold corporate work.
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/views/corporate.dart';

void main() {
  test('engagements first, then corporate projects not already named', () {
    final e = docketEntities(
      [
        {'id': 'viva', 'name': 'Viva Valentia', 'status': 'prospect'}
      ],
      [
        {'ID': 'p1', 'NAME': 'WABBA Global', 'CATEGORY': 'Corporate', 'STATUS': 'Active'},
        {'ID': 'p2', 'NAME': 'viva valentia', 'CATEGORY': 'corporate'},
        {'ID': 'p3', 'NAME': 'Deck', 'CATEGORY': 'Product'},
      ],
    );
    expect(e.map((x) => x['name']), ['Viva Valentia', 'WABBA Global']);
    expect(e.last['fromProjects'], isTrue);
    expect(e.last['status'], 'active');
  });

  test('both empty stays empty', () => expect(docketEntities([], []), isEmpty));
}

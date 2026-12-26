import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/note_attachments.dart';
import 'package:isconl/ui/brand.dart';
import 'package:isconl/ui/views/tide/tide_home.dart';
import 'package:isconl/ui/widgets/space_header.dart';
import 'package:isconl/ui/widgets/space_manifest.dart';

Widget _host(Widget w) => MaterialApp(home: Scaffold(body: w));

void main() {
  test('tide sits on the rail: overview first, activity last, its three functions between', () {
    expect(spaceDestinations['tide'], ['Overview', 'People', 'Pipeline', 'This week', 'Activity']);
    expect(spaceBrands['tide'], Brand.tide);
    expect(spaceBrands['deck'], Brand.deck);
  });

  test('warmth reads as tide draws it', () {
    expect([for (final n in [70, 45, 25, 24]) warmth(n).$1], ['warmest', 'warm', 'cooling', 'cold']);
  });

  test('a change is only shown against a period that had something', () {
    expect(tideDelta(6, 4), closeTo(0.5, 1e-9));
    expect(tideDelta(6, 0), isNull);
  });

  testWidgets('every product status is the same pill', (t) async {
    await t.pumpWidget(_host(Wrap(children: [for (final s in ProductStatus.values) StatusPill(s, brand: Brand.tide)])));
    for (final s in ProductStatus.values) {
      expect(find.text(s.label.toUpperCase()), findsOneWidget);
    }
  });

  testWidgets('the label row fits a phone with a pill and a search, and the rail wears the brand', (t) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_host(Column(children: [
      SpaceViewLabel(space: 'QTide', destination: 'This week', brand: Brand.tide, status: ProductStatus.owner, search: SpaceSearchButton(hint: 'Search', brand: Brand.tide, onTap: () {})),
      SpaceRail(space: 'tide', index: 0, onSelect: (_) {}, tabs: const [SpaceTab('Overview', SizedBox()), SpaceTab('People', SizedBox())]),
    ])));
    expect(t.takeException(), isNull);
    expect(find.text('OWNER'), findsOneWidget);
    final rail = t.widget<Material>(find.byKey(const ValueKey('tide-rail')));
    expect(rail.color, Brand.tide.solid(0.14));
  });

  test('a note file is handed over with its type', () {
    expect(NoteAttachments.mimeOf('notes/attachments/2026/12/a_plan.PDF'), 'application/pdf');
    expect(NoteAttachments.mimeOf('x/y.unknown'), '*/*');
  });
}

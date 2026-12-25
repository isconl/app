import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kit_ui/kit_ui.dart';

void main() {
  KitTile tile(String id, {int? span, bool pinned = false, double h = 80}) =>
      KitTile(id: id, name: 'Tile $id', span: span, pinned: pinned, child: SizedBox(height: h, child: ColoredBox(color: Colors.blue, child: Text(id))));

  Future<KitTileLayout Function()> pump(WidgetTester t, List<KitTile> tiles, {KitTileLayout layout = const KitTileLayout(), double width = 400}) async {
    t.view.physicalSize = Size(width, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var now = layout;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (_, set) => SingleChildScrollView(child: KitTileGrid(tiles: tiles, layout: now, onChanged: (l) => set(() => now = l), onPicture: (_, __, ___, ____) async {})),
        ),
      ),
    ));
    return () => now;
  }

  double top(WidgetTester t, String id) => t.getTopLeft(find.byKey(Key('tile-$id'))).dy;

  test('saved order first, new tiles after, gone ones dropped', () {
    expect(applyTileOrder(['a', 'b', 'c', 'd'], (x) => x, ['c', 'x', 'a']), ['c', 'a', 'b', 'd']);
  });

  test('tiles fill the first hole they fit', () {
    final p = placeTiles([KitTileSize.tall, KitTileSize.small, KitTileSize.wide, KitTileSize.small, KitTileSize.full], 2);
    expect([for (final x in p) (x.col, x.row)], [(0, 0), (1, 0), (0, 2), (1, 1), (0, 3)]);
    expect(placeTiles([KitTileSize.full], 4).single.cols, 4);
  });

  test('a layout goes to JSON and back, and a strange one is empty', () {
    const l = KitTileLayout(order: ['a', 'b'], sizes: {'b': KitTileSize.large}, hidden: {'a'}, at: 5);
    final back = KitTileLayout.fromJson(l.toJson());
    expect(back.at, 5);
    expect(back.order, l.order);
    expect(back.sizes, l.sizes);
    expect(back.hidden, l.hidden);
    expect(KitTileLayout.fromJson('nope').untouched, isTrue);
  });

  testWidgets('a long press and drag moves a tile and the order is saved', (t) async {
    final now = await pump(t, [tile('a'), tile('b'), tile('c')]);
    final g = await t.startGesture(t.getCenter(find.byKey(const Key('tile-a'))));
    await t.pump(const Duration(milliseconds: 400));
    await g.moveTo(t.getCenter(find.byKey(const Key('tile-c'))));
    await t.pump();
    await g.moveBy(const Offset(0, 4));
    await t.pump();
    await g.up();
    await t.pumpAndSettle();
    expect(now().order, ['b', 'c', 'a']);
    expect(top(t, 'a'), greaterThan(top(t, 'c')));
  });

  testWidgets('a long press let go in place opens the menu: size, hide, show again, put back', (t) async {
    final now = await pump(t, [tile('a'), tile('b', h: 600)]);
    await t.longPress(find.byKey(const Key('tile-b')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('tile-size-S')));
    await t.pumpAndSettle();
    expect(t.getSize(find.byKey(const Key('tile-b'))), const Size(193, 158));
    await t.longPress(find.byKey(const Key('tile-a')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('tile-hide')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('tile-a')), findsNothing);
    await t.tap(find.byKey(const Key('tiles-hidden')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('tile-show-a')));
    await t.pumpAndSettle();
    expect(top(t, 'a'), lessThan(top(t, 'b')), reason: 'it comes back where it was');
    await t.tap(find.byKey(const Key('tiles-reset')));
    await t.pumpAndSettle();
    expect(now().untouched, isTrue);
  });

  testWidgets('a pinned tile stays first and offers only its picture', (t) async {
    await pump(t, [tile('a'), tile('need', pinned: true)], layout: const KitTileLayout(order: ['a', 'need'], hidden: {'need'}));
    expect(top(t, 'need'), lessThan(top(t, 'a')));
    await t.longPress(find.byKey(const Key('tile-need')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('tile-hide')), findsNothing);
    expect(find.byKey(const Key('tile-later')), findsNothing);
    expect(find.byKey(const Key('tile-save')), findsOneWidget);
  });

  testWidgets('tiles that share a row sit two to a row on a phone and four on a wide page', (t) async {
    final four = [for (final x in 'abcd'.split('')) tile(x, span: 1)];
    await pump(t, four);
    expect(top(t, 'a'), top(t, 'b'));
    expect(top(t, 'c'), greaterThan(top(t, 'a')));
    await pump(t, four, width: 900);
    expect(top(t, 'd'), top(t, 'a'));
  });

  testWidgets('a picture of a tile is a PNG with its title and date around it', (t) async {
    await pump(t, [tile('a')]);
    final state = t.state<KitTileGridState>(find.byType(KitTileGrid));
    final png = (await t.runAsync(() => state.picture(tile('a'))))!;
    expect(png.sublist(1, 4), 'PNG'.codeUnits);
    final img = (await t.runAsync(() => decodeImageFromList(png)))!;
    expect((img.width, img.height), ((400 + 48) * 3, (80 + 48 + 56) * 3));
  });
}

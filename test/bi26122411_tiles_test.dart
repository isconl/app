import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/data/tile_layouts.dart';
import 'package:isconl/ui/widgets/app_tiles.dart';
import 'package:isconl/ui/widgets/dashboard/space_dashboard.dart';
import 'package:isconl/ui/widgets/privacy_veil.dart';
import 'package:kit_ui/kit_ui.dart';

import 'support/test_services.dart';

void main() {
  Widget page(Widget w) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 380, child: w))));

  testWidgets('a space dashboard keeps what needs him first and moves the rest', (t) async {
    t.view.physicalSize = const Size(400, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(() => TileLayouts.instance.set('test-dashboard', false, const KitTileLayout()));
    await t.pumpWidget(page(const SpaceDashboard(
      key: Key('test-dashboard'),
      hero: DashHero(main: DashStat(label: 'Main', value: 1)),
      side: [],
      tri: [DashStat(label: 'one', value: 1), DashStat(label: 'two', value: 2), DashStat(label: 'three', value: 3)],
      blocks: [
        DashBlock(title: 'Waiting', lead: true, child: SizedBox(height: 40)),
        DashBlock(title: 'First', child: SizedBox(height: 40)),
        DashBlock(title: 'Second', child: SizedBox(height: 40)),
      ],
    )));
    await t.pumpAndSettle();
    double top(String id) => t.getTopLeft(find.byKey(Key('tile-$id'))).dy;
    expect(top('waiting'), lessThan(top('figures')));
    expect(top('first'), lessThan(top('second')));
    expect(find.text('In depth'), findsOneWidget);
    await t.longPress(find.byKey(const Key('tile-second')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('tile-earlier')));
    await t.pumpAndSettle();
    expect(top('second'), lessThan(top('first')));
    expect(top('waiting'), lessThan(top('figures')));
    expect(TileLayouts.instance.of('test-dashboard', false).order, ['figures', 'stats', 'second', 'first']);
    expect(t.takeException(), isNull);
  });

  testWidgets('the old track order moves across, and the newest arrangement of a page wins', (t) async {
    await t.runAsync(() async {
      final services = await buildTestServices(ScriptedApi({
        '/api/layouts': {
          'layouts': {
            'home|narrow': {'v': 1, 'tiles': [{'id': 'old', 'size': 'S'}], 'hidden': <String>[], 'at': 10},
            'home|wide': {'v': 1, 'tiles': [{'id': 'b', 'size': 'L'}], 'hidden': ['c'], 'at': 60},
          },
        },
      }));
      await services.db.putSnapshot('ispark.track-order.v1', {'ids': ['t2', 't1']});
      final l = TileLayouts();
      await l.attach(db: services.db, remote: services.store.tileLayouts);
      expect(l.of(TileLayouts.tracks, false).order, ['t2', 't1']);
      l.set('home', false, const KitTileLayout(order: ['a'], at: 50));
      await services.store.tileLayouts.refresh();
      expect(l.of('home', false).order, ['a'], reason: 'an older arrangement does not undo a newer one');
      expect(l.of('home', true).sizes, {'b': KitTileSize.large});
      final again = TileLayouts();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await again.attach(db: services.db);
      expect(again.of('home', true).hidden, {'c'}, reason: 'kept on the phone');
    });
  });

  testWidgets('a picture is asked for with the tile as it is on screen, veiled figures veiled', (t) async {
    KitTilePictureUse? asked;
    await t.pumpWidget(page(AppTiles(
      page: 'p',
      layouts: TileLayouts(),
      savePicture: (_, _, use, _) async => asked = use,
      tiles: const [KitTile(id: 'money', name: 'Money', child: SizedBox(height: 80, child: VeilText('12,345')))],
    )));
    await t.longPress(find.byKey(const Key('tile-money')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('tile-jpeg')));
    await t.pumpAndSettle();
    expect(asked, KitTilePictureUse.saveJpeg);
  });

  test('names a picture by its tile and the time', () {
    expect(tilePictureName('Last 30 days', DateTime(2026, 12, 25, 9, 5)), 'last-30-days-20261225-0905.png');
    expect(TileLayouts.slug('  Net worth: KES!  '), 'net-worth-kes');
  });
}

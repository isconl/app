import 'package:flutter/material.dart';
import 'package:kit_ui/kit_ui.dart';

import '../../data/tile_layouts.dart';
import '../../services/platform.dart';
import '../../theme.dart';
import '../../features/spark/screens/learning_export_stub.dart' if (dart.library.io) '../../features/spark/screens/learning_export_native.dart' as files;
import 'centered_card.dart';
import 'common.dart';

/// BI26122411: a dashboard's tiles, movable, sizable and savable as pictures, arranged under [page].
class AppTiles extends StatelessWidget {
  const AppTiles({super.key, required this.page, required this.tiles, this.gap = Sz.cardGap, this.layouts, this.savePicture = keepTilePicture});
  final String page;
  final List<KitTile> tiles;
  final double gap;

  /// Replaced in tests.
  final TileLayouts? layouts;
  final Future<void> Function(BuildContext, KitTile, KitTilePictureUse, KitTilePicture) savePicture;

  /// Two tiles of one name stay two tiles.
  static List<KitTile> _apart(List<KitTile> tiles) {
    final seen = <String, int>{};
    return [
      for (final t in tiles)
        if ((seen[t.id] = (seen[t.id] ?? 0) + 1) case final n) n == 1 ? t : KitTile(id: '${t.id}-$n', name: t.name, span: t.span, sizes: t.sizes, pinned: t.pinned, heading: t.heading, onOpen: t.onOpen, child: t.child),
    ];
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth >= 600;
        final kept = layouts ?? TileLayouts.instance;
        return ListenableBuilder(
          listenable: kept,
          builder: (context, _) => KitTileGrid(
            tiles: _apart(tiles),
            gap: gap,
            layout: kept.of(page, wide),
            onChanged: (l) => kept.set(page, wide, l),
            onPicture: savePicture,
            present: (context, menu) => showCenteredCard<void>(context: context, backgroundColor: C.bgRaised, builder: menu),
            product: 'iSconl',
            ground: C.bg,
          ),
        );
      });
}

/// What the picture is called: the tile and the day.
String tilePictureName(String tile, DateTime at, {bool jpeg = false}) {
  String two(int n) => '$n'.padLeft(2, '0');
  return '${TileLayouts.slug(tile)}-${at.year}${two(at.month)}${two(at.day)}-${two(at.hour)}${two(at.minute)}.${jpeg ? 'jpg' : 'png'}';
}

/// Keeps a tile's picture in the phone's Pictures, or hands it to the share sheet.
Future<void> keepTilePicture(BuildContext context, KitTile tile, KitTilePictureUse use, KitTilePicture picture) async {
  final jpeg = use == KitTilePictureUse.saveJpeg;
  final now = DateTime.now();
  String? said;
  try {
    final bytes = await picture();
    String? path = await files.writeExport(tilePictureName(tile.name, now), bytes);
    if (path != null && jpeg) path = await PlatformBridge.instance.toJpeg(path);
    if (path != null) {
      final mime = jpeg ? 'image/jpeg' : 'image/png';
      if (use == KitTilePictureUse.share) {
        if (await PlatformBridge.instance.shareFile(path, title: tile.name, mime: mime)) return;
      } else {
        final folder = await PlatformBridge.instance.saveToPhone(path, tilePictureName(tile.name, now, jpeg: jpeg), mime);
        if (folder != null) said = 'Saved in $folder';
      }
    }
  } catch (_) {
    // Said below.
  }
  if (!context.mounted) return;
  toast(context, said ?? 'The picture could not be ${use == KitTilePictureUse.share ? 'shared' : 'saved'} on this device.', error: said == null);
}

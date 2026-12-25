/// BI26122411 (Sconl, 24 Dec 2026: every dashboard's tiles move the way the tracks do): how each dashboard is arranged,
/// one small record per page and width, kept on the phone and shared with his other devices through hub. The newest
/// arrangement of a page wins.
library;

import 'package:flutter/foundation.dart';
import 'package:kit_ui/kit_ui.dart';

import '../api/client.dart';
import 'db.dart';
import 'store.dart';

class TileLayouts extends ChangeNotifier {
  TileLayouts();
  static final TileLayouts instance = TileLayouts();

  static const _kept = 'tile.layouts.v1';
  static const _oldTracks = 'ispark.track-order.v1';

  /// The page iSpark's track order is kept under.
  static const tracks = 'ispark-tracks';

  Map<String, KitTileLayout> _all = {};
  AppDb? _db;
  Snapshot? _remote;
  ApiClient Function()? _api;

  static String keyOf(String page, bool wide) => '$page|${wide ? 'wide' : 'narrow'}';

  /// A page or tile name as hub keeps it: small letters, digits and hyphens, at most 60.
  static String slug(String s) {
    final v = s.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    return v.length <= 60 ? v : v.substring(0, 60);
  }

  KitTileLayout of(String page, bool wide) => _all[keyOf(page, wide)] ?? const KitTileLayout();

  /// Reads what this phone holds, once, at start, then follows what the sync brings.
  Future<void> attach({required AppDb db, Snapshot? remote, ApiClient Function()? apiOf}) async {
    _db = db;
    _api = apiOf;
    _remote?.removeListener(_fromRemote);
    _remote = remote;
    try {
      final v = (await db.getSnapshot(_kept))?.$1;
      if (v is Map) _all = {for (final e in v.entries) '${e.key}': KitTileLayout.fromJson(e.value)};
      if (!_all.containsKey(keyOf(tracks, false))) {
        final old = (await db.getSnapshot(_oldTracks))?.$1;
        final ids = [for (final x in old is Map && old['ids'] is List ? old['ids'] as List : const []) '$x'];
        if (ids.isNotEmpty) set(tracks, false, KitTileLayout(order: ids, at: DateTime.now().millisecondsSinceEpoch));
      }
    } catch (_) {
      // Unreadable: every page starts in its own order.
    }
    remote?.addListener(_fromRemote);
    await remote?.hydrate();
    notifyListeners();
  }

  void _fromRemote() {
    final v = _remote?.value;
    final m = v is Map ? v['layouts'] : null;
    if (m is! Map) return;
    var moved = false;
    for (final e in m.entries) {
      final l = KitTileLayout.fromJson(e.value);
      if (l.at > (_all['${e.key}']?.at ?? 0)) {
        _all['${e.key}'] = l;
        moved = true;
      }
    }
    if (!moved) return;
    _keep();
    notifyListeners();
  }

  void set(String page, bool wide, KitTileLayout l) {
    _all[keyOf(page, wide)] = l;
    notifyListeners();
    _keep();
    // Offline it waits in the outbox; `at` keeps an old arrangement from undoing a newer one.
    _api?.call().postJson('/api/layouts/$page?w=${wide ? 'wide' : 'narrow'}', l.toJson()).then((_) {}, onError: (Object _) {});
  }

  void _keep() => _db?.putSnapshot(_kept, {for (final e in _all.entries) e.key: e.value.toJson()}).then((_) {}, onError: (Object _) {});
}

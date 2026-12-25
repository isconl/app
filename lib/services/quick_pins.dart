/// BI26122572 (Sconl, 25 Dec 2026): "the revisit feature, i need it to keep working automatically, but i can pin views
/// that i go to most". Up to six pinned views come first in Revisit, in his order; the other places keep ranking
/// themselves (quick_nav.dart, untouched). Pins live with the tile layouts: on the phone first, then shared with his
/// other phones through hub, the newest arrangement winning. A pinned view the app no longer has is left out.
library;

import 'package:flutter/foundation.dart';
import 'package:kit_ui/kit_ui.dart';

import '../data/tile_layouts.dart';
import '../ui/widgets/space_manifest.dart' show spaceViewExists;
import 'quick_nav.dart';

class QuickPins extends ChangeNotifier {
  QuickPins([TileLayouts? layouts, this.exists = _any]) : _layouts = layouts ?? TileLayouts.instance {
    _layouts.addListener(notifyListeners);
  }

  /// The app's own; a test puts its own in.
  static QuickPins instance = QuickPins(null, spaceViewExists);

  static const page = 'revisit-pins';
  static const most = 6;
  static const places = 8;

  final TileLayouts _layouts;

  /// Whether the app still has this view.
  final bool Function(String space, String tab) exists;
  static bool _any(String space, String tab) => true;

  static String idOf(String space, String tab) => '$space/$tab';

  List<QuickNavItem> get pins {
    final seen = <String>{};
    return [
      for (final id in _layouts.of(page, false).order)
        if (id.indexOf('/') case final i when i > 0 && i < id.length - 1 && seen.add(id) && exists(id.substring(0, i), id.substring(i + 1)))
          QuickNavItem(space: id.substring(0, i), tab: id.substring(i + 1), score: 0),
    ].take(most).toList();
  }

  List<String> get _ids => [for (final p in pins) idOf(p.space, p.tab)];
  bool isPinned(String space, String tab) => _ids.contains(idOf(space, tab));
  bool get full => pins.length >= most;

  /// False when six are pinned already: the caller then offers a swap ([replace]).
  bool pin(String space, String tab) {
    if (isPinned(space, tab)) return true;
    if (full || !exists(space, tab)) return false;
    _save([..._ids, idOf(space, tab)]);
    return true;
  }

  void unpin(String space, String tab) => _save(_ids..remove(idOf(space, tab)));

  /// [space]/[tab] takes the place of [old].
  void replace(QuickNavItem old, String space, String tab) {
    final o = idOf(old.space, old.tab);
    if (isPinned(space, tab)) return;
    _save([for (final id in _ids) id == o ? idOf(space, tab) : id]);
  }

  /// Moves a pin [by] places, staying within the pins.
  void move(String space, String tab, int by) {
    final ids = _ids;
    final from = ids.indexOf(idOf(space, tab));
    if (from < 0) return;
    final to = (from + by).clamp(0, ids.length - 1);
    if (to == from) return;
    ids.insert(to, ids.removeAt(from));
    _save(ids);
  }

  void _save(List<String> ids) =>
      _layouts.set(page, false, KitTileLayout(order: List.unmodifiable(ids), at: DateTime.now().millisecondsSinceEpoch));

  @override
  void dispose() {
    _layouts.removeListener(notifyListeners);
    super.dispose();
  }
}

/// What Revisit shows: the pins, then the ranked views that are not pinned, topped up from the starters when there is
/// little history. Eight at most, and with six pins the last two are always automatic.
List<QuickNavItem> revisitItems(List<QuickNavItem> pins, List<QuickNavItem> ranked) {
  final out = [...pins];
  bool has(String s, String t) => out.any((r) => r.space == s && r.tab == t);
  for (final r in ranked) {
    if (out.length >= QuickPins.places) break;
    if (!has(r.space, r.tab)) out.add(r);
  }
  if (ranked.length < 5) {
    final want = (pins.length + 2).clamp(6, QuickPins.places);
    for (final (space, tab) in quickNavStarters) {
      if (out.length >= want) break;
      if (!has(space, tab)) out.add(QuickNavItem(space: space, tab: tab, score: 0));
    }
  }
  return out;
}

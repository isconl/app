import 'dart:ui' show Color;

import 'apps.g.dart';

/// One app of the estate, as listed in ESTATE in vela's kits/rust/app_shell.rs.
class KitApp {
  const KitApp({required this.name, required this.weight, required this.ownerOnly, required this.live, required this.local, required this.line});

  final String name;
  final int weight;

  /// Shown only to the estate's owner, under "Only you".
  final bool ownerOnly;

  /// The live link, or `-` when the app has no host yet (a Soon tile).
  final String live;
  final String local;
  final String line;

  /// The id a native module is registered under: the name without its system letter, lower case ("QDeck" is `deck`).
  String get id => bareName(name).toLowerCase();

  /// The app's theme colour, used as a subtle tint on its grid tile (BI26120611, Sconl 6 Dec: "the tiles to be colored
  /// subtly by the app's themes"). Apps without a theme of their own fall back to a neutral grey.
  Color get tint => kitAppTints[id] ?? const Color(0xFF8B949E);

  /// The tile's letter, the same rule as the web shell's `bare_name`.
  String get mark => bareName(name).substring(0, 1);

  /// The link to open, or null for a Soon tile.
  String? url({bool local = false}) {
    final u = local ? this.local : live;
    return (u.isEmpty || u == '-') ? null : u;
  }
}

/// A name without its system letter: "QDeck" is "Deck", "xSlate" is "Slate", "Quill" keeps its Q (the next letter is lower case).
String bareName(String name) {
  if (name.length > 1 && 'Qxi'.contains(name[0]) && name[1].toUpperCase() == name[1] && name[1].toLowerCase() != name[1]) {
    return name.substring(1);
  }
  return name;
}

/// The grid's tiles, heaviest first, ties by name: the [kitAppsVisible] heaviest public apps, or with [owner] the owner-only apps.
List<KitApp> gridApps({bool owner = false, List<KitApp> from = kitApps}) {
  final v = from.where((a) => a.ownerOnly == owner).toList()
    ..sort((a, b) {
      final w = b.weight.compareTo(a.weight);
      return w != 0 ? w : a.name.compareTo(b.name);
    });
  return owner ? v : v.take(kitAppsVisible).toList();
}

/// Each app's theme colour, by [KitApp.id]. Kept here, beside the generated list, until vela's ESTATE carries a colour
/// per app (follow-up row in vela); the generated file is never edited by hand.
const Map<String, Color> kitAppTints = {
  'vela': Color(0xFF3FB950), // green: the web
  'deck': Color(0xFFBC8CFF), // violet: documents
  'tide': Color(0xFF4FB0A5), // teal: conversations
  'float': Color(0xFFD29922), // amber: money
  'quill': Color(0xFFD98A4F), // copper: publishing
  'slate': Color(0xFFBBC5D1), // silver: slate's own accent
  'hold': Color(0xFF58A6FF), // blue: hold's own accent
  'aria': Color(0xFFE07BB0), // rose: video and courses
  'chest': Color(0xFFD9C15C), // gold: records
  'link': Color(0xFF6EA6D9), // sky: connections
};

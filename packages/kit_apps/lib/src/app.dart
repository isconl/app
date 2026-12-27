import 'apps.g.dart';
import 'brands.g.dart';

/// One app of the estate, as listed in ESTATE in sail's kits/rust/app_shell.rs.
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

  /// The product's colours from sail's brand registry, or null for an app that has none of its own.
  BrandColors? get brand => kitBrands[const {'mint': 'qmint', 'true': 'qtrue', 'rope': 'xrope'}[id] ?? id];

  /// The name as it is printed. xSlate prints QSlate (Sconl, 27 Dec 2026) while sail's list still has the old name.
  String get label => id == 'slate' ? 'QSlate' : name;

  /// The tile's letter, the same rule as the web shell's `bare_name`.
  String get mark => bareName(name).substring(0, 1);

  /// The link to open, or null for a Soon tile.
  String? url({bool local = false}) {
    final u = local ? this.local : live;
    return (u.isEmpty || u == '-') ? null : u;
  }
}

/// A name without its system letter: "QDeck" is "Deck", "xSlate" is "Slate", "Quill" would keep its Q (the next letter is lower case).
String bareName(String name) {
  if (name.length > 1 && 'Qxi'.contains(name[0]) && name[1].toUpperCase() == name[1] && name[1].toLowerCase() != name[1]) {
    return name.substring(1);
  }
  return name;
}

/// Every product, heaviest first, ties by name; with [owner] the owner-only ones. None is left out.
List<KitApp> gridApps({bool owner = false, List<KitApp> from = const [...kitApps, ...kitExtraApps]}) =>
    from.where((a) => a.ownerOnly == owner).toList()
      ..sort((a, b) {
        final w = b.weight.compareTo(a.weight);
        return w != 0 ? w : a.name.compareTo(b.name);
      });

/// The product modal's three rows, by [KitApp.id] (Sconl, 27 Dec 2026). Beau and Aria are sold separately, so they are
/// not in it.
const kitAppRows = [
  ('Win the work', ['sail', 'tide', 'deck']),
  ('Run the work', ['mint', 'true', 'cove']),
  ('xKeel', ['slate', 'hold', 'rope']),
];

List<KitApp> kitAppsOf(List<String> ids) {
  final all = {for (final a in const [...kitApps, ...kitExtraApps]) a.id: a};
  return [for (final id in ids) all[id]!];
}

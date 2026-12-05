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

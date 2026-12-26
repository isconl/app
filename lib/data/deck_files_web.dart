/// The web build has no files to keep: a PDF opens on deck itself.
class DeckFiles {
  DeckFiles._();
  static Future<({String path, int rev})?> kept(String id) async => null;
  static Future<Map<String, ({String path, int rev})>> all() async => const {};
  static Future<String> keep(String id, int rev, List<int> bytes) async => '';
  static Future<String> forSharing(String path, String name) async => '';
}

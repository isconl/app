import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// BI26122541: the PDFs opened in deck, kept on the phone so they read and print without a connection. One file per
/// document, named by the revision it was drawn from; a newer revision replaces it.
class DeckFiles {
  DeckFiles._();
  static Future<Directory> _dir() async => Directory('${(await getApplicationSupportDirectory()).path}/deck').create(recursive: true);

  static Future<({String path, int rev})?> kept(String id) async {
    try {
      await for (final f in (await _dir()).list()) {
        final m = RegExp(r'([^/\\]+)@(\d+)\.pdf$').firstMatch(f.path);
        if (m != null && m.group(1) == id) return (path: f.path, rev: int.parse(m.group(2)!));
      }
    } catch (_) {}
    return null;
  }

  /// Every PDF kept on this phone, by document, in one read of the folder.
  static Future<Map<String, ({String path, int rev})>> all() async {
    final out = <String, ({String path, int rev})>{};
    try {
      await for (final f in (await _dir()).list()) {
        final m = RegExp(r'([^/\\]+)@(\d+)\.pdf$').firstMatch(f.path);
        if (m != null) out[m.group(1)!] = (path: f.path, rev: int.parse(m.group(2)!));
      }
    } catch (_) {}
    return out;
  }

  static Future<String> keep(String id, int rev, List<int> bytes) async {
    final dir = await _dir();
    final out = File('${dir.path}/$id@$rev.pdf');
    final part = File('${out.path}.part');
    await part.writeAsBytes(bytes, flush: true);
    await for (final f in dir.list()) {
      if (f is File && f.path.split(RegExp(r'[/\\]')).last.startsWith('$id@') && f.path != part.path) await f.delete();
    }
    await part.rename(out.path);
    return out.path;
  }

  /// A copy under its readable name, in the one folder other apps may be given a file from.
  static Future<String> forSharing(String path, String name) async {
    final dir = await Directory('${(await getTemporaryDirectory()).path}/exports').create(recursive: true);
    return (await File(path).copy('${dir.path}/$name')).path;
  }
}

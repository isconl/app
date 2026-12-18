/// BI26112904: hold files kept on the phone, inside the app.
///
/// Sconl, 29 Nov 2026: the hold file manager has to work, be isolated from the device file system and portable;
/// most used files kept in the local cache, others downloaded on demand and kept on the device.
///
/// So: every file opened in the file manager is kept in the app's private support folder (`hold-offline/`, which no
/// other app and no device file browser can see), up to [capBytes], the least recently used dropped first. A file
/// Sconl marks "Keep on phone" is never dropped. Reading a kept file needs no network, and a file changed in hold
/// (a newer `modified` in any listing) is dropped so the next open fetches the new one. Nothing reaches the device's
/// shared storage except through the explicit "Save a copy to the device" action. A new phone simply refills the
/// cache from hold: the files live in hold, the cache only follows them, which is what makes it portable.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'hold_data.dart';

class HoldKept {
  HoldKept({required this.path, required this.bytes, required this.used, this.pinned = false, this.modifiedMs, this.hits = 1});
  final String path;
  int bytes, used, hits;
  bool pinned;
  int? modifiedMs;

  Map<String, dynamic> toJson() => {'b': bytes, 'u': used, 'p': pinned, 'm': modifiedMs, 'h': hits};
  static HoldKept? fromJson(String path, Object? j) {
    if (j is! Map || j['b'] is! int || j['u'] is! int) return null;
    return HoldKept(
      path: path,
      bytes: j['b'] as int,
      used: j['u'] as int,
      pinned: j['p'] == true,
      modifiedMs: j['m'] is int ? j['m'] as int : null,
      hits: j['h'] is int ? j['h'] as int : 1,
    );
  }
}

/// The index and the eviction rule, without any file system, so it is tested directly.
class HoldKeptIndex {
  HoldKeptIndex({this.capBytes = 400 * 1024 * 1024});
  final int capBytes;
  final Map<String, HoldKept> entries = {};
  int _clock = 0;

  int get totalBytes => entries.values.fold(0, (a, e) => a + e.bytes);
  int get pinnedBytes => entries.values.where((e) => e.pinned).fold(0, (a, e) => a + e.bytes);

  /// Records [path] as just used and returns the paths to delete to get under the cap (never pinned, never [path]).
  List<String> use(String path, int bytes, {int? modifiedMs, bool? pin}) {
    final e = entries[path];
    if (e == null) {
      entries[path] = HoldKept(path: path, bytes: bytes, used: ++_clock, modifiedMs: modifiedMs, pinned: pin ?? false);
    } else {
      e
        ..bytes = bytes
        ..used = ++_clock
        ..hits = e.hits + 1
        ..modifiedMs = modifiedMs ?? e.modifiedMs
        ..pinned = pin ?? e.pinned;
    }
    final drop = <String>[];
    final byAge = entries.values.where((x) => x.path != path && !x.pinned).toList()..sort((a, b) => a.used.compareTo(b.used));
    var total = totalBytes;
    for (final x in byAge) {
      if (total <= capBytes) break;
      drop.add(x.path);
      total -= x.bytes;
    }
    for (final d in drop) {
      entries.remove(d);
    }
    return drop;
  }

  Map<String, dynamic> toJson() => {'clock': _clock, 'entries': {for (final e in entries.values) e.path: e.toJson()}};

  static HoldKeptIndex fromJson(Object? j, {int capBytes = 400 * 1024 * 1024}) {
    final idx = HoldKeptIndex(capBytes: capBytes);
    if (j is Map) {
      idx._clock = j['clock'] is int ? j['clock'] as int : 0;
      final es = j['entries'];
      if (es is Map) {
        es.forEach((k, v) {
          final e = HoldKept.fromJson('$k', v);
          if (e != null) idx.entries[e.path] = e;
        });
      }
    }
    return idx;
  }
}

/// The phone's copy of hold files, in app-private storage.
class HoldOfflineStore extends ChangeNotifier {
  HoldOfflineStore({Future<Directory> Function()? root, this.maxAutoKeepBytes = 60 * 1024 * 1024})
      : _root = root ?? (() async => Directory(p.join((await getApplicationSupportDirectory()).path, 'hold-offline')));

  static final HoldOfflineStore instance = HoldOfflineStore();

  final Future<Directory> Function() _root;

  /// Files bigger than this are kept only when pinned (a film should not push out a month of documents).
  final int maxAutoKeepBytes;

  HoldKeptIndex? _idx;
  Directory? _dir;

  Future<Directory> _folder() async {
    if (_dir != null) return _dir!;
    final d = await _root();
    if (!await d.exists()) await d.create(recursive: true);
    return _dir = d;
  }

  Future<HoldKeptIndex> index() async {
    if (_idx != null) return _idx!;
    try {
      final f = File(p.join((await _folder()).path, 'index.json'));
      _idx = await f.exists() ? HoldKeptIndex.fromJson(jsonDecode(await f.readAsString())) : HoldKeptIndex();
    } catch (_) {
      _idx = HoldKeptIndex();
    }
    return _idx!;
  }

  static String _name(String path) {
    var h = 0x811c9dc5;
    for (final c in path.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return '${h.toRadixString(16)}-${path.length}${p.extension(path)}';
  }

  Future<File> _file(String path) async => File(p.join((await _folder()).path, _name(path)));

  Future<void> _save() async {
    try {
      final f = File(p.join((await _folder()).path, 'index.json'));
      await f.writeAsString(jsonEncode((await index()).toJson()));
    } catch (_) {}
    notifyListeners();
  }

  Future<bool> has(String path) async => (await index()).entries.containsKey(path) && await (await _file(path)).exists();

  bool isPinnedSync(String path) => _idx?.entries[path]?.pinned ?? false;
  bool isKeptSync(String path) => _idx?.entries.containsKey(path) ?? false;

  /// The kept bytes, or null.
  Future<Uint8List?> read(String path) async {
    if (!await has(path)) return null;
    final f = await _file(path);
    final b = await f.readAsBytes();
    final idx = await index();
    final e = idx.entries[path]!;
    idx.use(path, b.length, modifiedMs: e.modifiedMs);
    await _save();
    return b;
  }

  /// Keeps [bytes] for [path]; [pin] marks it "Keep on phone".
  Future<void> put(String path, Uint8List bytes, {DateTime? modified, bool? pin}) async {
    final idx = await index();
    final pinned = pin ?? idx.entries[path]?.pinned ?? false;
    if (!pinned && bytes.length > maxAutoKeepBytes) return;
    final f = await _file(path);
    final part = File('${f.path}.part');
    await part.writeAsBytes(bytes, flush: true);
    await part.rename(f.path);
    for (final gone in idx.use(path, bytes.length, modifiedMs: modified?.millisecondsSinceEpoch, pin: pin)) {
      final g = await _file(gone);
      if (await g.exists()) await g.delete();
    }
    await _save();
  }

  Future<void> setPinned(String path, bool pinned) async {
    final idx = await index();
    final e = idx.entries[path];
    if (e == null) return;
    e.pinned = pinned;
    await _save();
  }

  Future<void> remove(String path) async {
    final idx = await index();
    idx.entries.remove(path);
    final f = await _file(path);
    if (await f.exists()) await f.delete();
    await _save();
  }

  /// Drops kept copies older than what hold now lists.
  Future<void> reconcile(Iterable<HoldEntry> listed) async {
    final idx = await index();
    var changed = false;
    for (final e in listed) {
      final k = idx.entries[e.path];
      final m = e.modified?.millisecondsSinceEpoch;
      if (k != null && m != null && k.modifiedMs != null && m > k.modifiedMs!) {
        final f = await _file(e.path);
        if (k.pinned) {
          // A pinned file is refetched on the next open; mark it stale by dropping the bytes but keeping the pin.
          if (await f.exists()) await f.delete();
          k.modifiedMs = null;
        } else {
          idx.entries.remove(e.path);
          if (await f.exists()) await f.delete();
        }
        changed = true;
      }
    }
    if (changed) await _save();
  }

  /// Kept files, most recently used first.
  Future<List<HoldKept>> kept() async => (await index()).entries.values.toList()..sort((a, b) => b.used.compareTo(a.used));

  Future<void> clearUnpinned() async {
    final idx = await index();
    for (final e in idx.entries.values.where((e) => !e.pinned).toList()) {
      idx.entries.remove(e.path);
      final f = await _file(e.path);
      if (await f.exists()) await f.delete();
    }
    await _save();
  }

  /// Everything: used on sign-out, so kept files never outlive the session.
  Future<void> clearAll() async {
    final d = await _folder();
    if (await d.exists()) await d.delete(recursive: true);
    _dir = null;
    _idx = HoldKeptIndex();
    notifyListeners();
  }
}

/// [HoldApi] with the phone's copy in front of whole-file reads: a kept file opens without the network, a fetched one
/// is kept, and renames, moves and deletes keep the copy in step.
class OfflineHoldApi implements HoldApi {
  OfflineHoldApi(this.inner, this.store);
  final HoldApi inner;
  final HoldOfflineStore store;

  @override
  Future<Uint8List> read(String path, {int start = 0, int? length}) async {
    if (start != 0 || length != null) {
      // A preview slice: serve it from the kept copy when there is one, else from hold, never kept.
      final kept = await store.read(path);
      if (kept != null) {
        final end = length == null ? kept.length : (start + length).clamp(0, kept.length);
        return Uint8List.sublistView(kept, start.clamp(0, kept.length), end);
      }
      return inner.read(path, start: start, length: length);
    }
    final kept = await store.read(path);
    if (kept != null) return kept;
    final b = await inner.read(path);
    await store.put(path, b);
    return b;
  }

  /// Fetches [e] and keeps it on the phone for good.
  Future<void> keepOnPhone(HoldEntry e) async {
    if (await store.has(e.path) && (store._idx?.entries[e.path]?.modifiedMs != null)) {
      await store.setPinned(e.path, true);
      return;
    }
    final b = await inner.read(e.path);
    await store.put(e.path, b, modified: e.modified, pin: true);
  }

  @override
  Future<HoldPage> list(String path, {HoldSort sort = HoldSort.name, bool descending = false, String? cursor, int limit = 100}) async {
    final page = await inner.list(path, sort: sort, descending: descending, cursor: cursor, limit: limit);
    await store.reconcile(page.items);
    return page;
  }

  @override
  Future<List<HoldEntry>> recent({int limit = 50}) => inner.recent(limit: limit);
  @override
  Future<List<HoldEntry>> search(String q, {int limit = 60}) => inner.search(q, limit: limit);
  @override
  Future<void> mkdir(String path) => inner.mkdir(path);
  @override
  Future<void> rename(String path, String name) async {
    await inner.rename(path, name);
    await store.remove(path);
  }

  @override
  Future<void> move(String path, String to) async {
    await inner.move(path, to);
    await store.remove(path);
  }

  @override
  Future<void> copy(String path, String to) => inner.copy(path, to);
  @override
  Future<void> delete(String path) async {
    await inner.delete(path);
    await store.remove(path);
  }

  @override
  Future<void> restore(String path) => inner.restore(path);
  @override
  Future<HoldShare> share(String path, {int ttlHours = 24}) => inner.share(path, ttlHours: ttlHours);
  @override
  Future<HoldUploadSession> beginUpload(String path, int size, String hash) => inner.beginUpload(path, size, hash);
  @override
  Future<int> sendChunk(String id, int offset, Uint8List data) => inner.sendChunk(id, offset, data);
  @override
  Future<HoldEntry> finishUpload(String id) => inner.finishUpload(id);
  @override
  Future<HoldUsage> usage({bool refresh = false}) => inner.usage(refresh: refresh);
  @override
  Future<List<HoldEntry>> largestFiles({String? folder, String? source, String? type, int limit = 20}) =>
      inner.largestFiles(folder: folder, source: source, type: type, limit: limit);
  @override
  Future<List<HoldSuggestion>> suggestions() => inner.suggestions();
  @override
  Future<int> emptyTrash() => inner.emptyTrash();
}

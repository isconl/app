import 'package:flutter/foundation.dart';

import '../api/client.dart';
import '../util/fmt.dart' as fmt;
import 'db.dart';
import 'response_cache.dart';
import 'store.dart';

/// The local module library.
///
/// ARCHITECT reads learning modules on his phone, often with no signal, and a module
/// written to the depth standard is a long read. So the rule he asked for is:
/// **once a module is downloaded it stays downloaded, until the module itself
/// changes.** Not until a cache expires, not until the next sync, not until the
/// app is reinstalled. Until the content moves.
///
/// The body is already cached in SQLite by [Snapshot] - what was missing was any
/// way to know the day it went stale. A client holding a body cannot infer that
/// from the body. So the agent publishes `/api/learning/manifest`: every module
/// with a content revision. This class compares that against what is on the
/// device and answers three questions the UI needs:
///
///   * is this module downloaded?
///   * is the downloaded copy still current?
///   * how much of the course is readable offline right now?
///
/// The revision is a hash of the bytes, not a timestamp. The vault round-trips
/// through OneDrive, so mtimes move without content moving; a timestamp
/// comparison would re-download the whole library after every mirror pass and
/// would still miss an edit that landed with an unchanged clock.
///
/// Nothing here ever evicts. A module leaves the device when ARCHITECT says so
/// ([forget]), not when a policy decides the disk would look tidier.
enum ModuleState {
  /// Never downloaded on this device.
  absent,

  /// Downloaded, and the copy matches what the agent holds.
  current,

  /// Downloaded, but the agent's copy has moved on.
  stale,

  /// Downloaded before the agent published revisions, so it cannot be compared.
  /// Treated as readable but refreshable - never discarded.
  unversioned,
}

class ModuleStatus {
  const ModuleStatus(this.state, {this.rev, this.bytes, this.updated});
  final ModuleState state;
  final String? rev;
  final int? bytes;
  final String? updated;

  bool get downloaded => state != ModuleState.absent;
  bool get needsRefresh => state == ModuleState.stale || state == ModuleState.absent;
}

class ModuleLibrary extends ChangeNotifier {
  ModuleLibrary(this._db, this._store, this._api);

  final AppDb _db;
  final Store _store;
  final ApiClient Function() _api;

  /// course/file -> manifest entry, as published by the agent.
  final Map<String, Map<String, dynamic>> _manifest = {};

  /// course/file -> revision of the copy on this device.
  final Map<String, String> _local = {};

  /// BI26112303: course/file -> the revision last opened in the reader, so a module republished since reads as
  /// Updated. Kept on the phone (snapshot [readKey]); the prefetcher refreshing a copy does not touch it.
  final Map<String, String> _read = {};
  static const readKey = 'module_read';
  bool _readSaveQueued = false;

  bool busy = false;
  DateTime? checkedAt;

  static String keyOf(String course, String file) => '$course/$file';
  static String snapshotKey(String course, String file) => 'lesson:$course/$file';

  /// Every module on this device, "course/file" to its revision.
  Map<String, String> get localRevisions => Map.unmodifiable(_local);

  /// How many modules are readable with no connection.
  int get downloadedCount => _local.length;

  int get staleCount => _local.keys
      .where((k) => _manifest[k] != null && _manifest[k]!['rev'] != _local[k])
      .length;

  /// Every module the agent knows about, whether or not it is on the device.
  int get knownCount => _manifest.length;

  /// The manifest entry for one module, straight from the agent's `/api/learning/manifest`.
  Map<String, dynamic>? manifestEntry(String course, String file) =>
      _manifest[keyOf(course, file)];

  @visibleForTesting
  void setManifestForTesting(dynamic res) => _applyManifest(res);

  /// The agent's narration state for a module, straight from the manifest:
  /// { available, rev, stale, bytes, at }, or null when the manifest has not
  /// been fetched. Null and {available:false} both mean "no audio to play";
  /// the distinction is whether we have asked the agent yet.
  Map<String, dynamic>? audioFor(String course, String file) {
    final e = _manifest[keyOf(course, file)];
    if (e == null) return null;
    final a = e['audio'];
    return a is Map ? a.cast<String, dynamic>() : null;
  }

  /// Modules the agent has narration for, with a title to show. BI26092648 offers
  /// these in the Console player's queue.
  List<({String course, String file, String title})> get narrated {
    final out = <({String course, String file, String title})>[];
    _manifest.forEach((k, e) {
      final a = e['audio'];
      if (a is! Map || a['available'] != true) return;
      final i = k.indexOf('/');
      if (i <= 0 || i == k.length - 1) return;
      final file = k.substring(i + 1);
      final title = fmt.s(e['title']);
      out.add((course: k.substring(0, i), file: file, title: title.isEmpty ? file : title));
    });
    out.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return out;
  }

  /// BI26102805: every module the library knows in one course, from the manifest and from what is on the device,
  /// as lesson rows (`file`, `title`) for a module link that points into another course.
  List<Map<String, dynamic>> lessonsOf(String course) {
    final seen = <String>{};
    final out = <Map<String, dynamic>>[];
    void add(String key, Map<String, dynamic>? entry) {
      final i = key.indexOf('/');
      if (i <= 0 || key.substring(0, i) != course) return;
      final file = key.substring(i + 1);
      if (file.isEmpty || !seen.add(file)) return;
      final title = fmt.s(entry?['title']);
      out.add({'file': file, 'title': title.isEmpty ? file : title});
    }

    _manifest.forEach(add);
    for (final k in _local.keys) {
      add(k, _manifest[k]);
    }
    out.sort((a, b) => fmt.s(a['file']).compareTo(fmt.s(b['file'])));
    return out;
  }

  ModuleStatus status(String course, String file) {
    final k = keyOf(course, file);
    final entry = _manifest[k];
    final localRev = _local[k];
    if (localRev == null) {
      return ModuleStatus(ModuleState.absent,
          rev: fmt.s(entry?['rev']).isEmpty ? null : fmt.s(entry?['rev']),
          bytes: entry == null ? null : fmt.i(entry['bytes']),
          updated: entry == null ? null : fmt.s(entry['updated']));
    }
    if (localRev.isEmpty) {
      return const ModuleStatus(ModuleState.unversioned);
    }
    if (entry == null) {
      // On the device, absent from the manifest. Keep it - it may be a module
      // the agent has not published yet, and deleting a body the user can read
      // to tidy an index is never the right trade.
      return ModuleStatus(ModuleState.current, rev: localRev);
    }
    final remote = fmt.s(entry['rev']);
    return ModuleStatus(
      remote.isEmpty || remote == localRev ? ModuleState.current : ModuleState.stale,
      rev: localRev,
      bytes: fmt.i(entry['bytes']),
      updated: fmt.s(entry['updated']),
    );
  }

  /// Read what the device already holds. Cheap: one indexed scan, no network.
  Future<void> load() => _loading ??= _load();
  Future<void>? _loading;

  Future<void> _load() async {
    await _rescanLocal();
    final read = await _db.getSnapshot(readKey);
    if (read != null) {
      fmt.m(read.$1).forEach((k, v) => _read[k] = fmt.s(v));
    }
    // The manifest the server last sent, so a restart with no server still lists the whole library
    // (Sconl, 27 Oct 2026). A later check() replaces it only with a newer good answer.
    final kept = await _db.getSnapshot(DbResponseCache.keyOf(manifestPath));
    if (kept != null) _applyManifest(kept.$1);
    notifyListeners();
  }

  static const manifestPath = '/api/learning/manifest';

  /// BI26112303: true when a module already opened, in progress or done has been republished since it was last
  /// opened on this phone. A module never seen by this check before (opened before this existed) is taken as read
  /// at its current revision, so the first run does not flag the whole library.
  bool isUpdated(String course, String file, String status) {
    final s = status.toLowerCase();
    if (s != 'opened' && s != 'learning' && s != 'done') return false;
    final live = fmt.s(manifestEntry(course, file)?['rev']);
    if (live.isEmpty) return false;
    final k = keyOf(course, file);
    final seen = _read[k];
    if (seen == null) {
      _read[k] = live;
      _queueReadSave();
      return false;
    }
    return seen != live;
  }

  /// BI26112303: the module was opened at its current revision; an Updated pill goes back to its own status.
  Future<void> markRead(String course, String file) async {
    final live = fmt.s(manifestEntry(course, file)?['rev']);
    if (live.isEmpty) return;
    final k = keyOf(course, file);
    if (_read[k] == live) return;
    _read[k] = live;
    await _db.putSnapshot(readKey, Map<String, String>.of(_read));
    notifyListeners();
  }

  void _queueReadSave() {
    if (_readSaveQueued) return;
    _readSaveQueued = true;
    Future.microtask(() async {
      _readSaveQueued = false;
      try {
        await _db.putSnapshot(readKey, Map<String, String>.of(_read));
      } catch (_) {}
    });
  }

  void _applyManifest(dynamic res) {
    final lessons = fmt.lm(fmt.m(res)['lessons']);
    if (lessons.isEmpty) return;   // an empty answer never wipes a library the phone already knows
    _manifest.clear();
    for (final l in lessons) {
      final course = fmt.s(l['course']);
      final file = fmt.s(l['file']);
      if (course.isEmpty || file.isEmpty) continue;
      _manifest[keyOf(course, file)] = l;
    }
  }

  Future<void> _rescanLocal() async {
    // BI26122666: the revisions only, never the bodies. An empty string records "downloaded, but before revisions existed".
    void take(Map<String, String> revs) {
      _local.clear();
      revs.forEach((key, rev) => _local[key.substring('lesson:'.length)] = rev);
    }

    take(await _db.lessonRevs(onPart: (known) {
      if (known.length < _local.length) return;
      take(known);
      notifyListeners();
    }));
  }

  /// Ask the agent what it holds. Safe offline: the library keeps working from
  /// whatever it knew last, which is the entire point of it.
  Future<void> check({bool force = false}) async {
    if (busy) return;
    if (!force && checkedAt != null &&
        DateTime.now().difference(checkedAt!) < const Duration(minutes: 2)) {
      return;
    }
    busy = true;
    notifyListeners();
    try {
      final api = _api();
      final res = await api.getJson(manifestPath);
      _applyManifest(res);
      // A stored copy served while the server is down is not a check: leave checkedAt alone so the next
      // call asks again rather than waiting out the two-minute window.
      if (!api.serverUnreachable) checkedAt = DateTime.now();
      await _rescanLocal();
    } catch (_) {
      // Offline or unreachable. Deliberately silent: a failed manifest check
      // must never make a downloaded module look absent.
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Pull one module onto the device, or refresh it because its revision moved.
  /// Returns true when a body is on disk afterwards.
  Future<bool> download(String course, String file) async {
    final snap = _store.detail(
      'lesson',
      keyOf(course, file),
      '/api/learning/lesson?course=${Uri.encodeComponent(course)}'
      '&file=${Uri.encodeComponent(file)}',
    );
    final ok = await snap.refresh();
    if (ok) {
      _local[keyOf(course, file)] = fmt.s(fmt.m(snap.value)['rev']);
      notifyListeners();
    }
    return ok || snap.hasData;
  }

  /// Refresh only what actually moved, and only when online.
  ///
  /// On a library of ninety modules this is usually zero requests, which is the
  /// difference between "cached" and "kept".
  Future<int> refreshStale({int limit = 25}) async {
    final stale = _local.keys
        .where((k) => _manifest[k] != null && fmt.s(_manifest[k]!['rev']) != _local[k])
        .take(limit)
        .toList();
    var done = 0;
    for (final k in stale) {
      final parts = k.split('/');
      if (parts.length != 2) continue;
      if (await download(parts[0], parts[1])) done++;
    }
    return done;
  }

  /// Whether a full pre-download pass is running, and how far through.
  bool prefetching = false;
  int prefetchDone = 0;
  int prefetchTotal = 0;

  /// EVERY module, downloaded whether or not it has been opened.
  ///
  /// ARCHITECT's instruction: he wants the whole library on the phone wherever he
  /// goes, without having opened each module first. So this is not a cache warm
  /// that triggers on use - it runs after every sync and pulls anything not
  /// already current, including modules he has never touched.
  ///
  /// Affordable by arithmetic rather than by hope: 91 modules of markdown is
  /// about 1.5MB, so this is not gated on WiFi and does not need a setting. If
  /// the library ever grows to where that stops being true, the gate belongs
  /// here and nowhere else.
  ///
  /// Sequential, and it stops the moment a request fails. A phone that just lost
  /// signal should not grind through ninety timeouts; the next sync picks up
  /// exactly where this left off, because the manifest comparison is stateless.
  Future<int> prefetchAll() async {
    if (prefetching) return 0;
    final wanted = _manifest.keys
        .where((k) => status(k.split('/').first, k.split('/').last).needsRefresh)
        .toList()
      ..sort();
    if (wanted.isEmpty) return 0;

    prefetching = true;
    prefetchDone = 0;
    prefetchTotal = wanted.length;
    notifyListeners();
    var done = 0;
    try {
      for (final k in wanted) {
        final parts = k.split('/');
        if (parts.length != 2) continue;
        if (!await download(parts[0], parts[1])) break;   // offline - stop, resume later
        done++;
        prefetchDone = done;
        notifyListeners();
      }
    } finally {
      prefetching = false;
      notifyListeners();
    }
    return done;
  }

  /// Download a whole course for offline reading. Sequential on purpose - a
  /// phone on a weak connection does worse with twenty parallel requests than
  /// with twenty in a row.
  Future<int> downloadCourse(String course, List<String> files,
      {void Function(int done, int total)? onProgress}) async {
    var done = 0;
    for (final f in files) {
      final st = status(course, f);
      if (st.state == ModuleState.current) { done++; onProgress?.call(done, files.length); continue; }
      if (await download(course, f)) done++;
      onProgress?.call(done, files.length);
    }
    return done;
  }

  /// The markdown of a downloaded module, or empty when it is not on the device.
  Future<String> markdownOf(String course, String file) async {
    final s = await _db.getSnapshot(snapshotKey(course, file));
    return fmt.s(fmt.m(s?.$1)['content']);
  }

  /// About how many bytes a course download will fetch: the modules not yet current,
  /// plus the narration audio the manifest says exists. A guess from the manifest, shown
  /// before the download starts so a reader on mobile data can say no.
  ({int text, int audio}) estimateDownload(String course, List<String> files, {bool audio = true}) {
    var text = 0;
    var aud = 0;
    for (final f in files) {
      final e = _manifest[keyOf(course, f)];
      if (e == null) continue;
      if (status(course, f).state != ModuleState.current) text += fmt.i(e['bytes']);
      final a = e['audio'];
      if (audio && a is Map && a['available'] == true) aud += fmt.i(a['bytes']);
    }
    return (text: text, audio: aud);
  }

  /// Remove a downloaded body. Only ever called because ARCHITECT asked.
  Future<void> forget(String course, String file) async {
    await _db.deleteSnapshot(snapshotKey(course, file));
    _local.remove(keyOf(course, file));
    notifyListeners();
  }
}

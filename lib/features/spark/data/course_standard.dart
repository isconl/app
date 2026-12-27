import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../api/client.dart';
import '../../../data/db.dart';
import '../../../util/fmt.dart' as fmt;

/// BI26112307: one archetype the standard defines, as hub reads it from the standard's own §11.
class StandardArchetype {
  const StandardArchetype({required this.name, this.usedFor = '', this.explanation = '', this.exampleCourse = '', this.exampleModule = '', this.exampleTitle = ''});

  factory StandardArchetype.fromJson(Map<String, dynamic> j) {
    final ex = fmt.m(j['example']);
    return StandardArchetype(
      name: fmt.s(j['name']),
      usedFor: fmt.s(j['used_for']),
      explanation: fmt.s(j['explanation']),
      exampleCourse: fmt.s(ex['course_id']),
      exampleModule: fmt.s(ex['module_id']),
      exampleTitle: fmt.s(ex['title']),
    );
  }

  final String name;
  final String usedFor;
  final String explanation;
  final String exampleCourse;
  final String exampleModule;
  final String exampleTitle;

  bool get hasExample => exampleCourse.isNotEmpty && exampleModule.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'name': name,
        'used_for': usedFor,
        'explanation': explanation,
        'example': hasExample ? {'course_id': exampleCourse, 'module_id': exampleModule, 'title': exampleTitle} : null,
      };
}

/// BI26121521: a section's earlier text, kept when a newer copy changed it.
class SectionChange {
  const SectionChange({required this.at, required this.version, required this.newVersion, required this.markdown});
  factory SectionChange.fromJson(Map<String, dynamic> j) => SectionChange(
      at: DateTime.tryParse(fmt.s(j['at'])) ?? DateTime.fromMillisecondsSinceEpoch(0),
      version: fmt.s(j['version']),
      newVersion: fmt.s(j['newVersion']),
      markdown: fmt.s(j['markdown']));
  final DateTime at;
  final String version, newVersion, markdown;
  Map<String, dynamic> toJson() => {'at': at.toIso8601String(), 'version': version, 'newVersion': newVersion, 'markdown': markdown};
}

/// A line diff: each line of [after] and [before] marked kept (0), added (1) or removed (-1), in reading order. Pure,
/// so it is tested; a longest-common-subsequence over lines, capped so a huge section cannot stall the phone.
List<(int, String)> lineDiff(String before, String after) {
  final a = before.split('\n'), b = after.split('\n');
  if (a.length * b.length > 400000) {
    return [for (final l in a) (-1, l), for (final l in b) (1, l)];
  }
  final n = a.length, m = b.length;
  final dp = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      dp[i][j] = a[i] == b[j] ? dp[i + 1][j + 1] + 1 : (dp[i + 1][j] >= dp[i][j + 1] ? dp[i + 1][j] : dp[i][j + 1]);
    }
  }
  final out = <(int, String)>[];
  var i = 0, j = 0;
  while (i < n && j < m) {
    if (a[i] == b[j]) {
      out.add((0, a[i]));
      i++;
      j++;
    } else if (dp[i + 1][j] >= dp[i][j + 1]) {
      out.add((-1, a[i++]));
    } else {
      out.add((1, b[j++]));
    }
  }
  while (i < n) {
    out.add((-1, a[i++]));
  }
  while (j < m) {
    out.add((1, b[j++]));
  }
  return out;
}

/// BI26120501: one section of the standard as the document has it: `## 11 · Archetypes ...` is number `11`, title
/// `Archetypes ...`, and its markdown down to the next section.
class StandardSection {
  const StandardSection({required this.id, required this.number, required this.title, required this.markdown});
  factory StandardSection.fromJson(Map<String, dynamic> j) =>
      StandardSection(id: fmt.s(j['id']), number: fmt.s(j['number']), title: fmt.s(j['title']), markdown: fmt.s(j['markdown']));
  final String id, number, title, markdown;

  /// "§11 Archetypes" or just the title for the preamble, appendices and amendments.
  String get heading => number.isEmpty ? title : '§$number  $title';

  /// The short title, without the "(new in 4.9.0, A19)" kind of note the document keeps in its headings.
  String get shortTitle => title.replaceAll(RegExp(r'\s*\((?:new|changed|added|unchanged|rewritten|generali[sz]ed|merged|restated|tightened|extended|named)[^)]*\)\s*$', caseSensitive: false), '');

  Map<String, dynamic> toJson() => {'id': id, 'number': number, 'title': title, 'markdown': markdown};
}

/// BI26101601: the current course standard, served by hub (`GET /api/learning/standard`, `{version, ...}`),
/// kept for a day on the device so a module's tag can say "older standard" with no network. Also the
/// Settings switch that puts the same small tag on every row of a module list.
class CourseStandard extends ChangeNotifier {
  CourseStandard._();
  static final CourseStandard instance = CourseStandard._();

  @visibleForTesting
  CourseStandard.forTesting();

  static const _key = 'course.standard.v1';
  static const _listKey = 'course.standard.show_list.v1';
  static const maxAge = Duration(days: 1);

  /// The current standard as served, like `4.5.0`, or null until one has been read.
  String? current;

  /// BI26112307: the archetypes of the current standard, in its own order. Empty until read.
  List<StandardArchetype> archetypes = const [];
  bool showOnList = false;
  bool _loaded = false;

  /// BI26120501: the whole standard, section by section, for the reader; empty until read once.
  List<StandardSection> sections = const [];

  /// The standard's own date (`2026-11-23`) and when hub served the copy on the phone.
  String updated = '';
  DateTime? servedAt;
  String? _etag;
  static const _fullKey = 'course.standard.full.v1';
  bool _fullLoaded = false;

  /// Reads the kept copy of the whole standard (once), then asks hub for a newer one; 304 keeps the copy. Returns null
  /// on success, or the reason in words.
  Future<String?> refreshFull(ApiClient api, AppDb db, {DateTime Function()? now}) async {
    if (!_fullLoaded) {
      _fullLoaded = true;
      try {
        final v = (await db.getSnapshot(_fullKey))?.$1;
        if (v is Map) _applyFull(v, etag: fmt.s(v['etag']), at: DateTime.fromMillisecondsSinceEpoch(fmt.i(v['at'])));
        notifyListeners();
      } catch (_) {}
    }
    try {
      final r = await api.getConditional('/api/learning/standard?full=1', etag: _etag);
      final at = (now ?? DateTime.now)();
      if (r.status == 304) {
        servedAt = at;
        notifyListeners();
        return null;
      }
      final j = jsonDecode(r.body);
      if (j is! Map || fmt.lm(j['sections']).isEmpty) return 'The server sent the standard without its sections.';
      // BI26121521: before the new copy replaces the old one, keep every section whose words changed.
      final before = {for (final x in sections) x.id: x};
      final beforeVersion = current ?? '';
      _applyFull(j, etag: r.etag, at: at);
      if (before.isNotEmpty) {
        await _recordChanges(db, before, beforeVersion, at);
      }
      notifyListeners();
      await db.putSnapshot(_fullKey, {
        'version': current,
        'updated': updated,
        'archetypes': [for (final a in archetypes) a.toJson()],
        'sections': [for (final x in sections) x.toJson()],
        'etag': _etag ?? '',
        'at': at.millisecondsSinceEpoch,
      });
      return null;
    } catch (e) {
      return refreshProblem(e, hasCopy: sections.isNotEmpty);
    }
  }

  // ── BI26121521: section history ────────────────────────────────────────────────────────────────────────────────
  // Sconl, 15 Dec 2026: "have a button that shows the previous course standards or an indicator that shows what
  // changes in a particular section, when I tap the indicator, I get a popup or preview of how or what changed across
  // the versions". Hub serves only the live copy, so the phone keeps the earlier text of every section that changes
  // (newest first, up to five per section) as each new copy arrives.

  static const _historyKey = 'standard.history.v1';
  Map<String, List<SectionChange>> history = {};
  bool _historyLoaded = false;

  Future<void> loadHistory(AppDb db) async {
    if (_historyLoaded) return;
    _historyLoaded = true;
    try {
      final v = (await db.getSnapshot(_historyKey))?.$1;
      if (v is Map) {
        history = {
          for (final e in v.entries)
            '${e.key}': [for (final c in (e.value is List ? e.value as List : const [])) SectionChange.fromJson(fmt.m(c))],
        };
      }
    } catch (_) {}
  }

  Future<void> _recordChanges(AppDb db, Map<String, StandardSection> before, String beforeVersion, DateTime at) async {
    await loadHistory(db);
    var changed = false;
    for (final x in sections) {
      final old = before[x.id];
      if (old == null || old.markdown == x.markdown) continue;
      final list = history[x.id] ?? [];
      list.insert(0, SectionChange(at: at, version: beforeVersion, newVersion: current ?? '', markdown: old.markdown));
      history[x.id] = list.take(5).toList();
      changed = true;
    }
    if (!changed) return;
    notifyListeners();
    try {
      await db.putSnapshot(_historyKey, {for (final e in history.entries) e.key: [for (final c in e.value) c.toJson()]});
    } catch (_) {}
  }

  void _applyFull(Map v, {String? etag, DateTime? at}) {
    final secs = fmt.lm(v['sections']).map(StandardSection.fromJson).where((x) => x.title.isNotEmpty).toList();
    if (secs.isEmpty) return;
    sections = secs;
    if (fmt.s(v['version']).isNotEmpty) current = fmt.s(v['version']);
    updated = fmt.s(v['updated']);
    final arch = _archetypesOf(v['archetypes']);
    if (arch.isNotEmpty) archetypes = arch;
    _etag = (etag == null || etag.isEmpty) ? null : etag;
    servedAt = at;
  }

  /// Reads the cached value and the list switch, then refreshes the standard when the cache is a day old.
  Future<void> ensureLoaded(ApiClient api, AppDb db, {DateTime Function()? now}) async {
    if (_loaded) return;
    _loaded = true;
    var fresh = false;
    try {
      final snap = await db.getSnapshot(_key);
      final v = snap?.$1;
      if (v is Map && fmt.s(v['version']).isNotEmpty) {
        current = fmt.s(v['version']);
        archetypes = _archetypesOf(v['archetypes']);
        final at = DateTime.fromMillisecondsSinceEpoch(fmt.i(v['at']));
        fresh = (now ?? DateTime.now)().difference(at) < maxAge;
      }
      final list = (await db.getSnapshot(_listKey))?.$1;
      if (list is Map) showOnList = list['on'] == true;
      notifyListeners();
    } catch (_) {
      // Nothing stored: the fetch below fills it.
    }
    if (fresh && archetypes.isNotEmpty) return;
    await refresh(api, db, now: now);
  }

  static List<StandardArchetype> _archetypesOf(dynamic raw) =>
      fmt.lm(raw).map(StandardArchetype.fromJson).where((a) => a.name.isNotEmpty).toList();

  /// Reads the standard from hub now. Returns null on success, or the reason in words; the cached value stays.
  Future<String?> refresh(ApiClient api, AppDb db, {DateTime Function()? now}) async {
    try {
      final res = fmt.m(await api.getJson('/api/learning/standard'));
      final v = fmt.s(res['version'] ?? res['current']);
      if (v.isEmpty) return fmt.s(res['error']).isEmpty ? 'The server did not say which standard is current.' : fmt.s(res['error']);
      current = v;
      archetypes = _archetypesOf(res['archetypes']);
      notifyListeners();
      await db.putSnapshot(_key, {
        'version': v,
        'archetypes': [for (final a in archetypes) a.toJson()],
        'at': (now ?? DateTime.now)().millisecondsSinceEpoch,
      });
      // BI26112934: a version with no archetypes is said, not shown as an empty page.
      if (archetypes.isEmpty) return 'Version $v was read, but the server sent no archetypes with it. Pull down to try again.';
      return null;
    } catch (e) {
      // Offline or unreachable: the cached value, if any, stays. The reason is the real one, never a guess.
      return refreshProblem(e, hasCopy: current != null);
    }
  }

  /// BI26112934: what went wrong, in words, from the error the request raised. The page used to say "could not be
  /// reached" for every failure, so a signed-out phone or a server that could not read the standard looked the same.
  @visibleForTesting
  static String refreshProblem(Object e, {bool hasCopy = false}) {
    final kept = hasCopy ? ' Showing the copy saved on the phone.' : '';
    if (e is ApiException) {
      if (e.status == 401 || e.status == 403) return 'Signed out: sign in again, then pull down to load the standard.$kept';
      if (e.status == 404) return 'The server did not find the course standard (signed out, or this server has no standard page yet).$kept';
      if (e.status == 503 || e.status >= 500) {
        return e.message.isEmpty ? 'The server could not read the course standard.$kept' : '${e.message}.$kept'.replaceAll('..', '.');
      }
      if (e.status == 0) return 'The server could not be reached.$kept';
      return '${e.message}.$kept'.replaceAll('..', '.');
    }
    return 'The server could not be reached.$kept';
  }

  /// For tests of screens that merely contain the tag: marks the standard as already read, so the
  /// widget starts no database or network work of its own.
  @visibleForTesting
  void debugPreload({String? version, List<StandardArchetype> archetypes = const []}) {
    _loaded = true;
    current = version;
    this.archetypes = archetypes;
  }

  Future<void> setShowOnList(bool on, AppDb db) async {
    showOnList = on;
    notifyListeners();
    try {
      await db.putSnapshot(_listKey, {'on': on});
    } catch (_) {}
  }
}

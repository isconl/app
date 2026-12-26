import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/client.dart';
import 'db.dart';
import '../util/big_json.dart';
import 'response_cache.dart';

/// One cached endpoint: exposes the last known value instantly (offline-first)
/// and refreshes it over the network when asked.
class Snapshot extends ChangeNotifier {
  Snapshot(this.key, this.path, this._db, this._api);

  final String key;
  final String path;
  final AppDb _db;
  final ApiClient Function() _api;

  dynamic value;
  DateTime? fetchedAt;
  bool loading = false;
  String? error;
  Map<String, int> lastPruned = const {};
  Future<void>? _hydrating;

  bool get hasData => value != null;

  DateTime? _lastTry;

  /// BI26121801: refetch when the phone holds no copy, or one older than [maxAge]. A view calls this from build, so a
  /// failed try (offline) waits [retryAfter] before the next, and a fetch already running is never doubled.
  void ensureFresh({Duration maxAge = const Duration(minutes: 30), Duration retryAfter = const Duration(minutes: 2)}) {
    if (loading) return;
    final now = DateTime.now();
    final fresh = hasData && fetchedAt != null && now.difference(fetchedAt!) < maxAge;
    if (fresh) return;
    if (_lastTry != null && now.difference(_lastTry!) < retryAfter) return;
    _lastTry = now;
    refresh();
  }

  /// BI26121392 (Sconl, 13 Dec 2026: "four items that just don't seem to sync... audit, orientation, reference,
  /// tags"): the server has no engine for this space yet (hub answers 404 or 501, or 503 / 200 `unavailable`). That
  /// is not a failed pull: the space is shown once as "not on this server yet", left out of the behind count, never
  /// reported as an error, and asked again only after [notServedRecheck]. Whatever the phone already holds stays.
  bool notServed = false;
  DateTime? notServedAt;
  static const notServedRecheck = Duration(hours: 6);

  /// Pure, so it is tested: does this refusal mean the server does not serve the space at all?
  static bool isNotServed(int status, String message) {
    final m = message.toLowerCase();
    return status == 404 || status == 501 || (status == 503 && m.contains('not running'));
  }

  static bool _unavailableBody(dynamic v) => v is Map && v['unavailable'] == true && v.length <= 3;

  /// Load the cached copy from SQLite (once). BN26083107: overlays the
  /// mirrored per-collection tables on top of the blob before exposing it
  /// -- a real (offline-capable) upgrade over the blob alone, since the
  /// tables accumulate every row ever seen, not just the last fetch; see
  /// `overlayVaultMirror`'s own doc comment for why this is a safe merge,
  /// not a blind replace. A no-op for a snapshot key with no mirror
  /// source, so most keys are entirely unaffected.
  ///
  /// BI26122666: a second caller waits for the first read rather than carrying on without the stored copy.
  /// One that already has something to show never waits.
  Future<void> hydrate() => _hydrating != null && value != null ? Future.value() : _hydrating ??= _hydrate();

  Future<void> _hydrate() async {
    var row = await _db.getSnapshot(key);
    if (row == null && key != DbResponseCache.keyOf(path)) {
      row = await _db.getSnapshot(DbResponseCache.keyOf(path));
    }
    if (value == null) {
      dynamic overlaid = row?.$1;
      try {
        overlaid = await _db.overlayVaultMirror(key, row?.$1);
      } catch (e) {
        // The stored copy alone still shows; every later caller shares this one read, so it must not fail for them.
        debugPrint('mirror for "$key" skipped: $e');
      }
      final hasMirrorOnlyData = row == null && overlaid is Map && overlaid.isNotEmpty;
      if (row != null || hasMirrorOnlyData) {
        value = overlaid;
        fetchedAt = row?.$2;
        notifyListeners();
      }
    }
  }

  /// Fetch a fresh copy. Serves the cache when offline; never throws.
  /// When [isFullPull] is true, prunes local mirror rows absent from the server.
  Future<bool> refresh({bool cold = false, bool isFullPull = false}) async {
    await hydrate();
    if (loading) return false;
    if (notServed && !cold && notServedAt != null && DateTime.now().difference(notServedAt!) < notServedRecheck) {
      return false;
    }
    loading = true;
    error = null;
    notifyListeners();
    try {
      // stored: false, because this class keeps its own copy (and its own fetched-at, which must not move
      // when the server is down); the client still records whether the server answered.
      final fresh = await _api().getJson(path, cold: cold, stored: false);
      if (_unavailableBody(fresh)) {
        // 200 {unavailable: true}: hub has no engine for this here. Keep what the phone holds; do not overwrite it.
        _markNotServed();
        return false;
      }
      await _take(fresh, isFullPull: isFullPull);
      loading = false;
      notifyListeners();
      return true;
    } on OfflineException {
      error = 'offline';
    } on ApiException catch (e) {
      // A server that did not answer (5xx, timeout), or a lesson it refused to parse (a 400 from spark), is the same
      // as no signal for this copy: keep showing what is stored (hydrate() above already loaded it), under the
      // shell's "server unreachable" strip, not an error over it. Any other answer (a 404, say) is a real error and
      // shows as one, stored copy or not.
      final isLessonParse =
          path.contains('/api/learning/lesson') &&
          (e.status == 400 || e.message.toLowerCase().contains('refused to parse'));
      if (ApiClient.isUnreachable(e) || isLessonParse) {
        error = 'offline';
        final api = _api();
        // BI26111402: only a missing answer marks the server unreachable; a lesson it refused to parse does not.
        if (!isLessonParse || ApiClient.isUnreachable(e)) api.serverUnreachable = true;
        api.servedFromCacheAt ??= fetchedAt;
        api.onReachabilityChanged?.call();
        loading = false;
        notifyListeners();
        return false;
      }
      if (isNotServed(e.status, e.message)) {
        _markNotServed();
        return false;
      }
      error = e.message;
    } catch (e) {
      error = 'Unexpected: $e';
    }
    loading = false;
    notifyListeners();
    return false;
  }

  /// Stores a good answer. [hash] is hub's own mark for it, sent back on the next sync so an unchanged space costs one short
  /// line instead of its whole body; an answer that came without one (a single GET) clears the mark.
  Future<void> _take(dynamic fresh, {bool isFullPull = false, String hash = '', String? text}) async {
      notServed = false;
      notServedAt = null;
      fetchedAt = DateTime.now();
      await _setHash('');
      await _db.putSnapshot(key, fresh, json: text);
      // BN26083107, BI26092608: real per-collection tables, populated alongside
      // (not instead of) the blob cache above -- a no-op for snapshot keys with
      // no declared mirror source. When isFullPull is true, prunes stale rows.
      // Deliberately NOT called from patchLocal() below: that path writes a
      // locally-edited, not server-confirmed, blob -- mirroring speculative
      // edits into the structured tables risks the tables disagreeing with what
      // the server actually has once the edit round-trips.
      lastPruned = await _db.mirrorSnapshot(key, fresh, isFullPull: isFullPull);
      // Overlay right back on top of the response we just stored -- the
      // mirror can genuinely know MORE than this one fetch did (rows
      // accumulated from earlier fetches this one didn't happen to
      // include), so `value` ends up at least as complete as `fresh`
      // alone, per-row-merged the same safe way hydrate() does.
      value = await _db.overlayVaultMirror(key, fresh, fresh: true);
      await _setHash(hash);
  }

  String _hash = '';
  bool _hashRead = false;
  int _edits = 0;
  String get _hashKey => 'synchash:$key';

  Future<void> _setHash(String h) async {
    if (_hashRead && _hash == h) return;
    _hashRead = true;
    _hash = h;
    try {
      await _db.putSnapshot(_hashKey, h);
    } catch (_) {
      _hash = '';
    }
  }

  /// BI26122501: this space's line in the one sync request: where it lives and which copy the phone has. [edits] goes back
  /// to [applyLine], so an edit made here while the answer was on its way is not written over by an older copy.
  Future<({Map<String, dynamic> ask, int edits})> prepareAsk() async {
    await hydrate();
    if (!_hashRead) {
      _hashRead = true;
      final row = await _db.getSnapshot(_hashKey);
      _hash = row?.$1 is String ? row!.$1 as String : '';
    }
    return (ask: {'key': key, 'path': path, if (_hash.isNotEmpty && hasData) 'have': _hash}, edits: _edits);
  }

  /// Takes this space's line of the sync answer. True when the phone's copy is now the server's.
  Future<bool> applyLine(Map<String, dynamic> line, {required int edits}) async {
    final status = line['status'] is num ? (line['status'] as num).toInt() : 0;
    error = null;
    if (status != 200) {
      final message = line['error'] is String ? line['error'] as String : 'HTTP $status';
      if (isNotServed(status, message)) {
        _markNotServed();
      } else {
        error = message;
        notifyListeners();
      }
      return false;
    }
    if (line['same'] == true) {
      notServed = false;
      notServedAt = null;
      fetchedAt = DateTime.now();
      final live = line['live'];
      if (live is Map && value is Map) value = {...value as Map<dynamic, dynamic>, ...live}.cast<String, dynamic>();
      await _db.touchSnapshot(key);
      notifyListeners();
      return true;
    }
    final body = line['body'];
    if (_unavailableBody(body)) {
      _markNotServed();
      return false;
    }
    // Edited here since the question was asked: his edit stands, and the next sync brings the server's answer to it.
    if (edits != _edits) return true;
    await _take(body, isFullPull: true, hash: line['hash'] is String ? line['hash'] as String : '', text: line[bodyTextKey] as String?);
    notifyListeners();
    return true;
  }

  void _markNotServed() {
    notServed = true;
    notServedAt = DateTime.now();
    loading = false;
    notifyListeners();
  }

  /// The server went quiet before this space's turn: the phone's copy stands.
  void markOffline() {
    error = 'offline';
    notifyListeners();
  }

  /// Optimistically patch the cached value locally (offline edits).
  Future<void> patchLocal(dynamic Function(dynamic current) fn) async {
    await hydrate();
    _edits++;
    value = fn(value);
    await _setHash('');
    fetchedAt = fetchedAt ?? DateTime.now();
    await _db.putSnapshot(key, value);
    notifyListeners();
  }

  void resetLocal() {
    value = null;
    fetchedAt = null;
    error = null;
    lastPruned = const {};
    _hash = '';
    _hashRead = true;
    _edits++;
    _hydrating = Future.value(); // don't re-hydrate the value we just wiped
    notifyListeners();
  }
}

/// Registry of all cached endpoints the app mirrors.
class Store {
  Store(this._db, this._api);

  final AppDb _db;
  final ApiClient Function() _api;
  final Map<String, Snapshot> _snapshots = {};

  /// Every endpoint snapshot opened so far, for status pages (last fetch per domain).
  Iterable<Snapshot> get snapshots => List.unmodifiable(_snapshots.values);

  Snapshot of(String key, String path) => _snapshots.putIfAbsent(key, () => Snapshot(key, path, _db, _api));

  // Core
  Snapshot get state => of('state', '/api/state');
  Snapshot get day => of('day', '/api/blocks');
  Snapshot get dayBlock => day;
  Snapshot get orientation => of('orientation', '/api/orientation');
  Snapshot get signals => of('signals', '/api/signals');
  Snapshot get notifications => of('notifications', '/api/notifications?limit=200');
  Snapshot get audit => of('audit', '/api/audit');
  Snapshot get backlog => of('backlog', '/api/backlog');
  // BI26100910: the Changed since you read it cards on Today.
  Snapshot get studyRefreshers => of('study_refreshers', '/api/study/refreshers');
  // BI26100534: rows waiting on a person, from hub's read-only slate view.
  Snapshot get slateDecisions => of('slate_decisions', '/api/slate/decisions');
  Snapshot get refs => of('refs', '/api/refs');
  Snapshot get dataHealth => of('dataHealth', '/api/health/data');
  Snapshot get vitals => of('vitals', '/api/vitals');
  Snapshot get backupOffsite => of('backupOffsite', '/api/vitals/backup');
  Snapshot get inboxUnknown => of('inboxUnknown', '/api/inbox/unknown');
  Snapshot get nav => of('nav', '/api/nav');
  Snapshot get checkpoint => of('checkpoint', '/api/checkpoint');
  Snapshot get opsStatus => of('opsStatus', '/api/ops/status');
  Snapshot get deckStudio => of('deckStudio', '/api/deck/studio');
  // BI26122541: every document in the tenant, and the archived ones.
  /// BI26122411: how each dashboard's tiles are arranged, for every device he signs in on.
  Snapshot get tileLayouts => of('tileLayouts', '/api/layouts');
  Snapshot get deckLibrary => of('deckLibrary', '/api/deck/app/library');
  Snapshot get deckArchive => of('deckArchive', '/api/deck/app/library?archived=1');
  /// BI26100327: captured pages with their text, newest first; the last list stays readable offline.
  Snapshot get codexScans => of('codexScans', '/api/codex/scans?text=1');
  Snapshot get deckTemplates => of('deckTemplates', '/api/deck/app/templates');
  Snapshot deckTemplate(String id) => detail('decktemplate', id, '/api/deck/app/templates/${Uri.encodeComponent(id)}');
  Snapshot deckDoc(String id) => detail('deckdoc', id, '/api/deck/app/doc/${Uri.encodeComponent(id)}');

  // Domains
  Snapshot get jira => of('jira', '/api/jira/issues');
  Snapshot get calendar => of('calendar', '/api/calendar/events');
  Snapshot get dates => of('dates', '/api/dates');
  Snapshot get finance => of('finance', '/api/finance/summary');
  Snapshot get journal => of('journal', '/api/journal');
  Snapshot get learning => of('learning', '/api/learning');
  Snapshot get circle => of('circle', '/api/circle');
  Snapshot get spaces => of('spaces', '/api/spaces');
  Snapshot get plans => of('plans', '/api/plans');
  Snapshot get projects => of('projects', '/api/projects');
  // BN26090606: Sconl's own curated CVs/resumes/portfolio-document links --
  // NOT ProjectsView(cat:'portfolio') (a venture-category filter that was
  // never the real Portfolio feature; confirmed reading web's own
  // renderPortfolio()/fetchPortfolio(), a completely separate view/API).
  Snapshot get portfolio => of('portfolio', '/api/portfolio');
  Snapshot get github => of('github', '/api/github/snapshot');
  Snapshot get ventures => of('ventures', '/api/ventures');

  // Domains the agent grew after the first native build (30 Jul - 1 Aug).
  Snapshot get ideas => of('ideas', '/api/ideas');
  Snapshot get rhythm => of('rhythm', '/api/personal/rhythm');
  // BI26121219/BI26121227: daily mental-state readings derived from the notes (no note text).
  Snapshot get moodMetrics => of('moodMetrics', '/api/personal/mood');
  Snapshot get insights => of('insights', '/api/insights');
  Snapshot get decisions => of('decisions', '/api/decisions');
  Snapshot get corporate => of('corporate', '/api/corporate');
  Snapshot get wishlist => of('wishlist', '/api/finance/wishlist');
  Snapshot get chatThreads => of('chatThreads', '/api/chat/threads');
  Snapshot get articles => of('articles', '/api/articles/list');
  Snapshot get buffer => of('buffer', '/api/buffer/desk');

  /// The hosted-infrastructure catalogue (hub's native `/services`, not the
  /// `/api/*` compat layer) -- distinct from `state['services']`'s
  /// integration-credential status map and from the unrelated axial
  /// `spaces` tree above; this is "every app/engine the owner runs."
  Snapshot get hostedServices => of('hostedServices', '/services');

  /// Per-entity caches (task detail, lessons, DIA profiles...).
  Snapshot detail(String kind, String id, String path) => of('$kind:$id', path);

  /// A OneDrive folder listing. Cached per path so the file manager still opens
  /// somewhere useful with no connection.
  Snapshot folder(String folderPath) =>
      of('folder:$folderPath', '/api/onedrive/list?path=${Uri.encodeQueryComponent(folderPath)}');

  /// Everything worth pulling in a full sync, core first.
  ///
  /// Buffer and the OneDrive listings are deliberately absent: both are live
  /// third-party calls that cost a rate-limit budget, and neither is worth
  /// spending on a background poll the user may never look at.
  List<Snapshot> get syncSet => [
    state,
    signals,
    dayBlock,
    notifications,
    orientation,
    jira,
    calendar,
    dates,
    finance,
    journal,
    circle,
    learning,
    spaces,
    plans,
    projects,
    corporate,
    articles,
    ventures,
    github,
    ideas,
    rhythm,
    // BI26121801: Wellbeing was never in the full sync, so a phone that cached the empty record from before the
    // readings existed (13 to 16 Dec 2026) kept showing nothing.
    moodMetrics,
    decisions,
    audit,
    refs,
    hostedServices,
    dataHealth,
    wishlist,
    deckLibrary,
    deckStudio,
    tileLayouts,
  ];

  Future<void> clearAll() async {
    await _db.deleteSnapshots();
    for (final snap in _snapshots.values) {
      snap.resetLocal();
    }
  }
}

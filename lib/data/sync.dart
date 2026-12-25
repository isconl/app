import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import '../api/client.dart';
import '../util/fmt.dart' as fmt;
import 'outbox.dart';
import 'store.dart';
import 'sync_state.dart';

enum SyncPhase { idle, pulling, pushing }

/// Keeps the local mirror fresh and delivers queued writes.
///
/// Cycle on reconnect or "Sync now":
///   1. drain the outbox to the server
///   2. ask the server to push the vault to OneDrive (so offline edits land
///      in OneDrive promptly, not just on the server's own 60s timer)
///   3. bring every space in one request (hub's /api/sync/pull), only what changed
class SyncEngine extends ChangeNotifier {
  SyncEngine(this._store, this._outbox, this._api);

  final Store _store;
  final OutboxService _outbox;
  final ApiClient Function() _api;

  bool online = true;

  /// The phone has signal but the server did not answer (tunnel down, VM off). The app then reads the
  /// copies on the phone, and the shell says so.
  bool get serverUnreachable => _api().serverUnreachable;

  /// When the copy most recently shown in place of the server was fetched, for "last updated".
  DateTime? get servedFromCacheAt => _api().servedFromCacheAt;

  /// Wired to ApiClient.onReachabilityChanged. Coming back from unreachable delivers queued writes and
  /// refreshes, the same as regaining signal.
  void reachabilityChanged() {
    notifyListeners();
    // 5 Dec 2026: the server coming back is a full sync, queued or not, so nothing waits for a tap.
    if (!serverUnreachable && online) autoSync('server back');
  }

  /// 5 Dec 2026, per Sconl: sync is automatic and unprompted whenever the device has internet.
  /// Every trigger (start, app back in front, any network change, server back, the periodic tick)
  /// lands here. A sync already running absorbs the call; a sync ran in the last [_minGap] is not
  /// repeated unless writes are waiting.
  static const _minGap = Duration(seconds: 20);
  static const _fullEvery = Duration(minutes: 5);
  Timer? _debounce;

  void autoSync(String why) {
    if (!online) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 800), () {
      if (!online || phase != SyncPhase.idle) return;
      final last = lastFullSync;
      final recent = last != null && DateTime.now().difference(last) < _minGap;
      if (recent && _outbox.pending == 0) return;
      log('auto sync: $why');
      fullSync();
    });
  }

  /// The app came back to the front.
  void resumed() => autoSync('resumed');

  SyncPhase phase = SyncPhase.idle;
  DateTime? lastFullSync;
  String? lastError;
  int newAlerts = 0;
  final List<String> syncLog = [];

  /// Log a sync message to [syncLog] and debug console.
  void log(String message) {
    final entry = '${DateTime.now().toIso8601String()} · $message';
    syncLog.add(entry);
    if (syncLog.length > 200) {
      syncLog.removeAt(0);
    }
    debugPrint('[SyncEngine] $message');
  }

  /// Raised after a sync discovers fresh high-priority notifications.
  void Function(List<Map<String, dynamic>> fresh)? onNewAlerts;

  Timer? _pollTimer;
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  final Set<String> _seenAlertIds = {};
  bool _started = false;

  /// BI26111402: other local-first stores (lesson notes) that send their own
  /// waiting changes. Run on every full sync and on every poll tick.
  final List<Future<int> Function()> pushers = [];

  /// BI26121220: work that follows every successful pull (the course library, other phones' activity), so a phone
  /// that is not new still picks up what another phone did, without opening each view first.
  final List<Future<void> Function()> afterPull = [];

  /// Where every space stands on this phone, for the Sync tile and the sync sheet.
  SyncPicture get picture => syncPicture(
        [for (final s in _store.syncSet) (key: s.key, at: s.fetchedAt, error: s.error, notServed: s.notServed)],
        now: DateTime.now(),
        pending: _outbox.pending,
      );

  bool _following = false;
  Future<void> _runAfterPull() async {
    if (_following) return;
    _following = true;
    try {
      for (final run in afterPull) {
        try {
          await run();
        } catch (_) {}
      }
    } finally {
      _following = false;
    }
  }

  Future<int> _runPushers() async {
    var n = 0;
    for (final push in pushers) {
      try {
        n += await push();
      } catch (_) {}
    }
    return n;
  }

  void start() {
    if (_started) return;
    _started = true;
    _connSub = Connectivity().onConnectivityChanged.listen((results) {
      online = results.any((r) => r != ConnectivityResult.none);
      notifyListeners();
      // Any network change with a connection (back from offline, or mobile to wifi): sync.
      if (online) autoSync('network ${results.map((r) => r.name).join('+')}');
    });
    Connectivity().checkConnectivity().then((results) {
      online = results.any((r) => r != ConnectivityResult.none);
      notifyListeners();
      if (online) autoSync('start');
    });
    // Match the dashboard's 90s polling cadence for the core state.
    _pollTimer = Timer.periodic(const Duration(seconds: 90), (_) {
      if (online && phase == SyncPhase.idle) {
        // Queued writes (notes, progress) go out on the next tick, not only
        // on reconnect or the next time the app comes to the front.
        if (_outbox.pending > 0 && !_outbox.draining) _outbox.drain();
        _runPushers();
        final last = lastFullSync;
        if (last == null || DateTime.now().difference(last) >= _fullEvery) {
          // A full pull every few minutes while online, so every domain stays current untouched.
          autoSync('periodic');
        } else {
          unawaited(_pollCore());
        }
      }
    });
  }

  Future<void> _pollCore() async {
    if (await pullSpaces([_store.state, _store.notifications])) _recountAlerts(raise: true);
  }

  void _recountAlerts({bool raise = false}) {
    final data = _store.notifications.value;
    final items = fmt.lm(fmt.m(data)['notifications']);
    final unseen =
        items.where((n) => fmt.s(n['STATUS']).toLowerCase() == 'new').toList();
    newAlerts = unseen.length;
    if (raise && onNewAlerts != null) {
      final fresh = unseen
          .where((n) =>
              !_seenAlertIds.contains(fmt.s(n['ID'])) &&
              fmt.s(n['SEVERITY']).toLowerCase() == 'high')
          .toList();
      if (fresh.isNotEmpty) onNewAlerts!(fresh);
    }
    for (final n in unseen) {
      _seenAlertIds.add(fmt.s(n['ID']));
    }
    notifyListeners();
  }

  /// BI26122501 (Sconl, 25 Dec 2026: sync "more powerful, faster, and more elegant"). The whole cycle: send what waits here,
  /// then bring every space in one request, the one on screen first, each landing as it arrives. A space that has not
  /// changed costs a short line; a dropped connection carries on with only what is missing; a space that failed is asked
  /// once more by itself, then again after a while without a tap.
  Future<void> fullSync() async {
    if (phase != SyncPhase.idle) return;
    lastError = null;
    _retry?.cancel();
    var anyOk = false;
    try {
      phase = SyncPhase.pushing;
      notifyListeners();
      final delivered = await _outbox.drain() + await _runPushers();
      if (delivered > 0) {
        // The server copies the vault out on its own minute; this only nudges it, so nothing here waits for it.
        unawaited(_api().postJson('/api/vault/sync', {}).then<void>((_) {}, onError: (_) {}));
      }
      phase = SyncPhase.pulling;
      notifyListeners();
      anyOk = await pullSpaces(_store.syncSet, track: true);
      if (anyOk) {
        lastFullSync = DateTime.now();
        // Writes made while the pull ran go out now, not on the next tick.
        if (_outbox.pending > 0 && !_outbox.draining) unawaited(_outbox.drain());
        online = true;
        _recountAlerts(raise: true);
      } else {
        lastError = _store.state.error;
      }
    } finally {
      phase = SyncPhase.idle;
      notifyListeners();
    }
    _planRetry();
    // The spaces are in; the course library and the other phones' activity follow without holding "Syncing" up.
    if (anyOk) unawaited(_runAfterPull());
  }

  /// Spaces in so far, and asked for, while a pull runs.
  int pulled = 0, pulling = 0;

  /// The space last opened: it comes first.
  String? _onScreen;

  /// After hub answered that it has no such request (an older server), ask space by space until this time.
  DateTime? _oneByOneUntil;

  Future<bool> pullSpaces(List<Snapshot> spaces, {bool track = false}) async {
    final started = DateTime.now();
    final list = [...spaces];
    final front = list.indexWhere((s) => s.key == _onScreen);
    if (front > 0) list.insert(0, list.removeAt(front));
    // A space the server does not serve is asked for again only every few hours.
    list.removeWhere((s) => s.notServed && s.notServedAt != null && started.difference(s.notServedAt!) < Snapshot.notServedRecheck);
    if (track) {
      pulled = 0;
      pulling = list.length;
      notifyListeners();
    }
    void landed() {
      if (!track) return;
      pulled++;
      notifyListeners();
    }

    var ok = await _pullOnce(list, landed);
    // One more go for a space whose own part of the server stumbled, while the rest is already in.
    final again = [for (final s in list) if (s.error != null && s.error != 'offline') s];
    if (again.isNotEmpty) ok = await _pullOnce(again, () {}) || ok;
    for (final s in list) {
      if (s.lastPruned.isEmpty) continue;
      s.lastPruned.forEach((table, n) => log('Pruned $n stale row(s) from $table'));
      s.lastPruned = const {};
    }
    if (track) {
      final behind = list.where((s) => s.error != null).length;
      log('${list.length - behind} of ${list.length} spaces in ${(DateTime.now().difference(started).inMilliseconds / 1000).toStringAsFixed(1)} s');
    }
    return ok;
  }

  Future<bool> _pullOnce(List<Snapshot> spaces, void Function() landed) async {
    if (spaces.isEmpty) return false;
    if (_oneByOneUntil != null && DateTime.now().isBefore(_oneByOneUntil!)) return _oneByOne(spaces, landed);
    final left = {for (final s in spaces) s.key: s};
    var ok = false;
    for (final wait in const [Duration.zero, Duration(seconds: 1), Duration(seconds: 3)]) {
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      final asks = <Map<String, dynamic>>[];
      final edits = <String, int>{};
      for (final s in left.values) {
        final a = await s.prepareAsk();
        asks.add(a.ask);
        edits[s.key] = a.edits;
      }
      try {
        await for (final line in _api().syncPull(asks)) {
          final s = left.remove(line['key']);
          if (s == null) continue;
          ok = await s.applyLine(line, edits: edits[s.key]!) || ok;
          landed();
        }
      } on ApiException {
        // Not a request this server knows (or the sign-in is gone, which the single asks settle).
        _oneByOneUntil = DateTime.now().add(const Duration(hours: 1));
        return await _oneByOne(left.values.toList(), landed) || ok;
      } on OfflineException {
        // Carry on below with what has not arrived.
      }
      if (left.isEmpty) return ok;
    }
    await _api().confirmReachable();
    for (final s in left.values) {
      s.markOffline();
    }
    return ok;
  }

  Future<bool> _oneByOne(List<Snapshot> spaces, void Function() landed) async {
    var next = 0, ok = false, stop = false;
    Future<void> worker() async {
      while (next < spaces.length && !stop) {
        final s = spaces[next++];
        final got = await s.refresh(isFullPull: true);
        ok = ok || got;
        if (!got && s.error == 'offline') stop = true;
        landed();
      }
    }

    await Future.wait([for (var i = 0; i < 6; i++) worker()]);
    return ok;
  }

  /// One space again, from its line in the sync sheet.
  Future<void> syncOne(String key) async {
    final s = _store.syncSet.where((x) => x.key == key).firstOrNull;
    if (s == null) return;
    s.notServedAt = null;
    await pullSpaces([s]);
    notifyListeners();
  }

  static const retryWaits = [Duration(seconds: 15), Duration(seconds: 45), Duration(minutes: 2), Duration(minutes: 5)];
  Timer? _retry;
  int _retries = 0;

  /// Spaces still behind are asked for again by themselves, less often each time, until they are in.
  void _planRetry() {
    final behind = [for (final s in _store.syncSet) if (s.error != null) s];
    if (behind.isEmpty) {
      _retries = 0;
      return;
    }
    if (!_started || !online || serverUnreachable) return; // coming back already starts a sync
    final wait = retryWaits[_retries.clamp(0, retryWaits.length - 1)];
    _retries++;
    _retry?.cancel();
    _retry = Timer(wait, () async {
      if (!online || phase != SyncPhase.idle) return;
      await pullSpaces(behind);
      notifyListeners();
      _planRetry();
    });
  }

  /// Cheap foreground refresh for one view's snapshot.
  Future<void> touch(Snapshot snap) async {
    _onScreen = snap.key;
    await snap.hydrate();
    if (online) await snap.refresh();
  }

  String get statusLine {
    if (!online) {
      final queued = _outbox.pending;
      return queued > 0
          ? 'Offline · $queued change${queued == 1 ? '' : 's'} queued'
          : 'Offline · reading local mirror';
    }
    return switch (phase) {
      SyncPhase.pushing => 'Sending your changes',
      SyncPhase.pulling => pulling == 0 ? 'Syncing' : 'Syncing $pulled of $pulling',
      SyncPhase.idle => lastFullSync == null
          ? 'Not synced yet'
          : 'Synced ${fmt.ago(lastFullSync!.toIso8601String())}',
    };
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _retry?.cancel();
    _pollTimer?.cancel();
    _connSub?.cancel();
    super.dispose();
  }
}

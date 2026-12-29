import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import '../api/client.dart';
import '../util/fmt.dart' as fmt;
import 'outbox.dart';
import 'store.dart';
import 'sync_state.dart';

enum SyncPhase { idle, waking, pulling, pushing }

/// Keeps the local mirror fresh and delivers queued writes.
///
/// Cycle on reconnect or "Sync now":
///   1. drain the outbox to the server
///   2. ask the server to push the vault to OneDrive (so offline edits land
///      in OneDrive promptly, not just on the server's own 60s timer)
///   3. pull fresh snapshots of every domain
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

  Future<void> _runAfterPull() async {
    for (final run in afterPull) {
      try {
        await run();
      } catch (_) {}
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
          _store.state.refresh();
          _refreshAlerts();
        }
      }
    });
  }

  Future<void> _refreshAlerts() async {
    final ok = await _store.notifications.refresh();
    if (ok) _recountAlerts(raise: true);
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

  /// Full cycle: push queued writes, nudge OneDrive, pull all domains.
  Future<void> fullSync({bool wake = false}) async {
    if (phase != SyncPhase.idle) return;
    lastError = null;
    try {
      if (wake) {
        phase = SyncPhase.waking;
        notifyListeners();
        await _api().health(cold: true);
      }

      phase = SyncPhase.pushing;
      notifyListeners();
      final delivered = await _outbox.drain() + await _runPushers();

      if (delivered > 0) {
        // Ask the server to sync the vault to OneDrive now.
        try {
          await _api().postJson('/api/vault/sync', {});
        } catch (_) {
          // Non-fatal: the server's own 60s loop will catch up.
        }
      }

      phase = SyncPhase.pulling;
      notifyListeners();
      var anyOk = false;
      for (final snap in _store.syncSet) {
        final ok = await snap.refresh(isFullPull: true);
        anyOk = anyOk || ok;
        if (!ok && snap.error == 'offline') break;
        if (snap.lastPruned.isNotEmpty) {
          for (final entry in snap.lastPruned.entries) {
            log('Pruned ${entry.value} stale row(s) from ${entry.key}');
          }
        }
      }
      if (anyOk) {
        lastFullSync = DateTime.now();
        // Writes made while the pull ran go out now, not on the next tick.
        if (_outbox.pending > 0 && !_outbox.draining) unawaited(_outbox.drain());
        online = true;
        _recountAlerts(raise: true);
        await _runAfterPull();
      } else {
        lastError = _store.state.error;
      }
    } finally {
      phase = SyncPhase.idle;
      notifyListeners();
    }
  }

  /// Cheap foreground refresh for one view's snapshot.
  Future<void> touch(Snapshot snap) async {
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
      SyncPhase.waking => 'Waking the server…',
      SyncPhase.pushing => 'Delivering queued changes…',
      SyncPhase.pulling => 'Syncing…',
      SyncPhase.idle => lastFullSync == null
          ? 'Not synced yet'
          : 'Synced ${fmt.ago(lastFullSync!.toIso8601String())}',
    };
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _pollTimer?.cancel();
    _connSub?.cancel();
    super.dispose();
  }
}

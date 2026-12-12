/// BI26121107: a new phone gets everything back, without a tap, and every phone keeps a backup of its own data.
///
/// First run after sign-in on a fresh install: pull every space from the server one by one (with progress), bring the
/// analytics days of the other phones over, then merge the newest phone backup from hold (preferences, playlists,
/// readiness, chat, reading positions, study sessions). On a phone that already has data, nothing is pulled over it:
/// it just starts backing itself up, once a day while online, so the next new phone has something to restore.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../app_scope.dart';
import '../data/analytics.dart';
import '../data/db.dart';
import '../data/hold_data.dart';
import '../data/portable_backup.dart';

typedef RestoreStep = ({String label, Future<bool> Function() run});

class RestoreService extends ChangeNotifier {
  RestoreService({
    required this.db,
    required this.backup,
    required this.steps,
    Future<String> Function()? deviceId,
    DateTime Function()? clock,
  })  : _deviceId = deviceId ?? (() async => ''),
        _clock = clock ?? DateTime.now;

  final AppDb db;
  final PortableBackup backup;
  final List<RestoreStep> Function() steps;
  final Future<String> Function() _deviceId;
  final DateTime Function() _clock;

  static const doneKey = 'restore.firstrun.v1';
  static const lastBackupKey = 'restore.lastBackup.v1';
  static const lastRestoreKey = 'restore.lastRestore.v1';
  static const backupEvery = Duration(hours: 24);

  static RestoreService? _instance;

  /// The one service for the running app, built from its services on first use.
  static RestoreService of(AppServices s) => _instance ??= RestoreService(
        db: s.db,
        backup: PortableBackup(s.db, HttpHoldApi(s.api)),
        deviceId: Analytics.instance.deviceId,
        steps: () => [
          for (final snap in s.store.syncSet)
            (label: _labelOf(snap.key), run: () => snap.refresh(isFullPull: true)),
          (
            label: 'activity from your other phones',
            run: () => Analytics.instance.sync(
                  get: (p) => s.api.getJson(p, stored: false),
                  post: (p, b) => s.api.postJson(p, b, queueIfOffline: false),
                ),
          ),
          (
            label: 'course library',
            run: () async {
              await s.modules.check(force: true);
              return true;
            },
          ),
        ],
      );

  @visibleForTesting
  static set instanceForTesting(RestoreService? r) => _instance = r;

  bool running = false;
  int done = 0, total = 0;
  String label = '';
  String? error;
  BackupSummary? lastSummary;
  DateTime? lastBackupAt, lastRestoreAt;
  bool backingUp = false;

  double? get fraction => total == 0 ? null : done / total;

  Future<void> load() async {
    lastBackupAt = DateTime.tryParse('${(await db.getSnapshot(lastBackupKey))?.$1 ?? ''}');
    lastRestoreAt = DateTime.tryParse('${(await db.getSnapshot(lastRestoreKey))?.$1 ?? ''}');
    notifyListeners();
  }

  /// True when this install holds none of Sconl's own data yet.
  Future<bool> isFreshInstall() async {
    for (final t in kPortableTables.keys) {
      try {
        final n = await db.raw.rawQuery('SELECT COUNT(*) AS n FROM $t');
        if (((n.first['n'] as num?) ?? 0) > 0) return false;
      } catch (_) {}
    }
    final keys = await db.raw.query('snapshots', columns: ['key']);
    return !keys.any((r) => isPortableKey('${r['key']}'));
  }

  /// Called once the shell is up and signed in. Fresh install: restore everything. Otherwise: keep the daily backup.
  Future<void> maybeFirstRun({void Function(String message)? say}) async {
    await load();
    final already = await db.getSnapshot(doneKey) != null;
    if (!already) {
      if (await isFreshInstall()) {
        say?.call('New phone: bringing all your data back from the server');
        final ok = await restore();
        if (ok) say?.call('Restored: ${lastSummary?.line ?? 'every space'}');
        if (!ok) return; // tried again next start
      } else {
        await db.putSnapshot(doneKey, _clock().toIso8601String());
      }
    }
    unawaited(maybeDailyBackup());
  }

  /// Pull every space, then merge the newest phone backup. Returns false when the server could not be reached.
  Future<bool> restore() async {
    if (running) return false;
    running = true;
    error = null;
    final list = steps();
    total = list.length + 1;
    done = 0;
    notifyListeners();
    var anyOk = false;
    try {
      for (final st in list) {
        label = st.label;
        notifyListeners();
        try {
          anyOk = await st.run() || anyOk;
        } catch (_) {}
        done++;
        notifyListeners();
      }
      label = 'your phone settings and history';
      notifyListeners();
      try {
        final got = await backup.latest();
        lastSummary = got == null ? const BackupSummary() : await backup.apply(got.$2);
        anyOk = true;
      } catch (e) {
        error = 'Phone backup not read: $e';
      }
      done = total;
      if (anyOk) {
        lastRestoreAt = _clock();
        await db.putSnapshot(lastRestoreKey, lastRestoreAt!.toIso8601String());
        await db.putSnapshot(doneKey, lastRestoreAt!.toIso8601String());
      } else {
        error ??= 'The server could not be reached; this runs again next time the app opens.';
      }
      return anyOk;
    } finally {
      running = false;
      label = '';
      notifyListeners();
    }
  }

  Future<void> maybeDailyBackup() async {
    final last = lastBackupAt;
    if (last != null && _clock().difference(last) < backupEvery) return;
    await backupNow();
  }

  /// Sends this phone's own data to hold. Quiet on failure; the next day tries again.
  Future<bool> backupNow() async {
    if (backingUp) return false;
    backingUp = true;
    notifyListeners();
    try {
      await backup.upload(device: await _deviceId());
      lastBackupAt = _clock();
      await db.putSnapshot(lastBackupKey, lastBackupAt!.toIso8601String());
      return true;
    } catch (_) {
      return false;
    } finally {
      backingUp = false;
      notifyListeners();
    }
  }
}

String _labelOf(String key) => switch (key) {
      'state' => 'today and tasks',
      'signals' => 'signals',
      'dayBlock' => 'your day plan',
      'notifications' => 'notifications',
      'learning' => 'study progress',
      'circle' => 'people',
      'finance' => 'money',
      'journal' => 'journal',
      'calendar' => 'calendar',
      'dates' => 'key dates',
      'rhythm' => 'rhythm',
      'plans' => 'plans',
      'ideas' => 'ideas',
      'decisions' => 'decisions',
      _ => key.replaceAllMapped(RegExp(r'[A-Z]'), (m) => ' ${m[0]!.toLowerCase()}'),
    };

/// BI26121107: the phone's own data, portable to a new device.
///
/// Sconl, 11 Dec 2026: "I need the database managed well, kept secure and kept portable in the sense that I can
/// install isconl in a new device and it would pull all the data, I would not need to start over afresh."
///
/// Most of what the app shows already lives on the server and comes back with the first full sync (every snapshot in
/// Store.syncSet, module progress, notes per module, the analytics days of every phone). What does NOT is the data the
/// phone keeps only for itself: preferences, playlists, readiness kits and trips, the chat history, reading positions,
/// study sessions. This file bundles exactly that into one JSON document, kept in hold under Sconl's tenant (private,
/// behind guard), and merges it back on a new phone.
///
/// Security: the bundle never carries the sign-in, the passcode, tokens or any secret (those live in secure storage
/// and are not read here), nor device-only state (this phone's analytics id, SMS high-water mark, caches, cursors).
/// Only keys listed in [kPortableKeys] and tables in [kPortableTables] leave the phone.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import 'db.dart';
import 'hold_data.dart';

/// Where the bundles live in hold (tenant-relative). One file per backup, newest name wins on restore.
const kBackupFolder = 'sconl/Crate/Apps/isconl/phone-backups';

/// Preference and user-data keys in the snapshot table that belong to Sconl, not to this one phone. A new on-device
/// store that holds his own data (habits, focus sessions, plans) adds its key here so a new phone gets it back.
const kPortableKeys = <String>[
  'channels.tools.v1',
  'chat.pane.v1',
  'close.feed.prefs.v1',
  'console.mode',
  'console.playlists',
  'course.standard.show_list.v1',
  'dayclose.prefs.v1',
  'inbox.snooze.v1',
  'keydates.stopped',
  'notify.prefs',
  'prefetch.settings.v1',
  'reader.prefs.v1',
  'readiness.kits.v1',
  'readiness.trips.v1',
  'review.schedule.v1',
  'space.nav.v1',
  'study.search.recent.v1',
  'weather.place',
  'widget.settings.v1',
  'worldclock.pins',
  // Other spaces' on-device stores (BI26121102 habits and focus, BI26121103 notes); absent keys are skipped.
  'rhythm.habits.v1',
  'rhythm.checkins.v1',
  'rhythm.focus.v1',
  // BI26121214: the hub Today timer's runs.
  'timer.log.v1',
];

/// Key prefixes kept the same way, for stores that write one key per item.
const kPortablePrefixes = <String>['habit.', 'focus.'];

/// On-device tables merged by key, newest `updated_at` winning, or appended when absent.
const kPortableTables = <String, List<String>>{
  // table: the columns that identify a row
  'lesson_resume': ['course', 'file'],
  'lesson_progress': ['course', 'file'],
  'chat': ['ts', 'role'],
  'study_sessions': ['module', 'started_at'],
};

bool isPortableKey(String key) => kPortableKeys.contains(key) || kPortablePrefixes.any(key.startsWith);

class BackupSummary {
  const BackupSummary({this.keys = 0, this.rows = 0, this.at, this.path = ''});
  final int keys, rows;
  final DateTime? at;
  final String path;
  bool get empty => keys == 0 && rows == 0;
  String get line => empty ? 'nothing to restore' : '$keys setting${keys == 1 ? '' : 's'}, $rows record${rows == 1 ? '' : 's'}';
}

class PortableBackup {
  PortableBackup(this.db, this.hold, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final AppDb db;
  final HoldApi hold;
  final DateTime Function() _clock;

  Database get _raw => db.raw;

  /// The bundle as a map: {v, at, device, kv: {key: value}, tables: {table: [row]}}.
  Future<Map<String, dynamic>> collect({String device = ''}) async {
    final kv = <String, dynamic>{};
    final keys = await _raw.query('snapshots', columns: ['key']);
    for (final r in keys) {
      final k = '${r['key']}';
      if (!isPortableKey(k)) continue;
      final v = (await db.getSnapshot(k))?.$1;
      if (v != null) kv[k] = v;
    }
    final tables = <String, List<Map<String, dynamic>>>{};
    for (final t in kPortableTables.keys) {
      try {
        final rows = await _raw.query(t);
        tables[t] = [
          for (final r in rows) {for (final e in r.entries) if (e.key != 'id') e.key: e.value},
        ];
      } catch (_) {
        // A table this install does not have yet.
      }
    }
    return {'v': 1, 'at': _clock().toUtc().toIso8601String(), 'device': device, 'kv': kv, 'tables': tables};
  }

  /// Merges a bundle in without losing anything on this phone: a key already set here is kept, a row already here
  /// is kept unless the bundle's copy is newer (`updated_at`), and missing rows are added.
  Future<BackupSummary> apply(Map<String, dynamic> bundle) async {
    var keys = 0, rows = 0;
    final kv = bundle['kv'];
    if (kv is Map) {
      for (final e in kv.entries) {
        final k = '${e.key}';
        if (!isPortableKey(k)) continue;
        if (await db.getSnapshot(k) != null) continue;
        await db.putSnapshot(k, e.value);
        keys++;
      }
    }
    final tables = bundle['tables'];
    if (tables is Map) {
      for (final t in kPortableTables.entries) {
        final list = tables[t.key];
        if (list is! List) continue;
        Set<String> cols;
        try {
          cols = (await _raw.rawQuery('PRAGMA table_info(${t.key})')).map((c) => '${c['name']}').toSet();
        } catch (_) {
          continue;
        }
        if (cols.isEmpty) continue;
        for (final raw in list) {
          if (raw is! Map) continue;
          final row = <String, Object?>{
            for (final e in raw.entries)
              if (cols.contains('${e.key}') && e.key != 'id') '${e.key}': e.value,
          };
          if (!t.value.every(row.containsKey)) continue;
          final where = t.value.map((c) => '$c = ?').join(' AND ');
          final args = [for (final c in t.value) row[c]];
          final have = await _raw.query(t.key, where: where, whereArgs: args, limit: 1);
          if (have.isEmpty) {
            await _raw.insert(t.key, row);
            rows++;
          } else if (cols.contains('updated_at')) {
            final mine = (have.first['updated_at'] as num?) ?? 0;
            final theirs = (row['updated_at'] as num?) ?? 0;
            if (theirs > mine) {
              await _raw.update(t.key, row, where: where, whereArgs: args);
              rows++;
            }
          }
        }
      }
    }
    final at = DateTime.tryParse('${bundle['at'] ?? ''}');
    return BackupSummary(keys: keys, rows: rows, at: at);
  }

  /// Writes this phone's bundle to hold as a new dated file. Returns its path.
  Future<String> upload({String device = ''}) async {
    final bundle = await collect(device: device);
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(bundle)));
    final stamp = _clock().toUtc().toIso8601String().replaceAll(RegExp(r'[-:]'), '').split('.').first;
    final dev = device.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    final path = '$kBackupFolder/backup-$stamp${dev.isEmpty ? '' : '-${dev.length > 8 ? dev.substring(0, 8) : dev}'}.json';
    await _ensureFolder();
    final s = await hold.beginUpload(path, bytes.length, sha256.convert(bytes).toString());
    var offset = s.offset;
    const chunk = 256 * 1024;
    while (offset < bytes.length) {
      final end = (offset + chunk).clamp(0, bytes.length);
      offset = await hold.sendChunk(s.id, offset, Uint8List.sublistView(bytes, offset, end));
    }
    await hold.finishUpload(s.id);
    return path;
  }

  /// The newest bundle in hold, or null when there is none yet.
  Future<(String, Map<String, dynamic>)?> latest() async {
    HoldPage page;
    try {
      page = await hold.list(kBackupFolder, sort: HoldSort.name, descending: true, limit: 50);
    } on HoldException {
      return null;
    }
    final files = page.items.where((e) => !e.isFolder && e.name.startsWith('backup-') && e.name.endsWith('.json')).toList()
      ..sort((a, b) => b.name.compareTo(a.name));
    for (final f in files) {
      try {
        final j = jsonDecode(utf8.decode(await hold.read(f.path)));
        if (j is Map<String, dynamic> && j['v'] == 1) return (f.path, j);
      } catch (_) {
        // A damaged bundle: try the next one.
      }
    }
    return null;
  }

  Future<void> _ensureFolder() async {
    final parts = kBackupFolder.split('/');
    for (var i = 2; i <= parts.length; i++) {
      try {
        await hold.mkdir(parts.sublist(0, i).join('/'));
      } catch (_) {
        // Already there.
      }
    }
  }
}

import 'learning_progress.dart' show withLessonStatuses;
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb, visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../features/spark/data/cdm/cdm_cache.dart';
import '../util/big_json.dart';
import 'cursor_safe.dart';
import 'vault_mirror.dart';

/// Local persistence. The vault ENGINE on the server remains the single
/// source of truth for this app's data (constitution 2.7); everything here
/// is cache plus a queue of not-yet-delivered writes -- this contract is
/// unchanged and still correct after BI26083005. What changed is what
/// backs the vault ENGINE itself: it's an encrypted local SQLite file now
/// (`VAULT_STORE_ENGINE=sqlite`), backed up to OneDrive on a schedule --
/// OneDrive is a backup copy, never live-read, never the arbiter of a
/// conflict, not "the vault" this comment means when it says "truth."
class AppDb {
  AppDb._(this._db);
  @visibleForTesting
  /// [progressReady]: the test's lesson_progress table already has the v11 sync columns.
  factory AppDb.forTesting(Database db, {bool progressReady = false}) {
    final a = AppDb._(db);
    if (progressReady) a._progressCols = Future.value();
    return a;
  }
  final Database _db;

  /// BI26121107: the portable backup reads and merges a few on-device tables directly (lib/data/portable_backup.dart).
  Database get raw => _db;

  /// BI26092620: deck documents cached per version, plus their images.
  late final CdmCache cdm = CdmCache(_db);

  /// BI26111899: the start-failed screen's reset. Deletes the local database (offline copies, caches, the outbox's
  /// unsent writes); the sign-in lives in secure storage and is kept. sqflite closes an open handle to the path first.
  static Future<void> deleteLocal() async {
    final path = kIsWeb ? 'isconl.db' : p.join((await getApplicationDocumentsDirectory()).path, 'isconl.db');
    await deleteDatabase(path);
  }

  static Future<AppDb> open() async {
    // Web has no filesystem; ffi-web keys its IndexedDB store off a bare
    // logical name rather than a joined directory path (see main.dart's
    // databaseFactoryFfiWeb wiring).
    final path = kIsWeb
        ? 'isconl.db'
        : p.join((await getApplicationDocumentsDirectory()).path, 'isconl.db');
    final db = await openDatabase(
      path,
      // v6 (BI26092620): added cdm_cache, cdm_images and cdm_meta, the on-device
      // cache of deck documents keyed by doc@version.
      // v5 (BI26092613): added lesson_progress table for local-first
      // module status tracking (Opened/Learning/Done), and added fraction
      // column to lesson_resume for scroll position fraction.
      // v4 (BI26092614): added lesson_notes, local storage for module notes
      // with paragraph/block anchor tracking.
      // v3 (BN26083103): added lesson_resume, an always-on local table for
      // offline-safe scroll-position tracking -- separate from the
      // server-side saveLessonResume() mutation (queueable:false, so an
      // offline write there is simply dropped, not queued). This table is
      // written unconditionally, online or offline, since it's on-device;
      // the server mutation stays best-effort on top of it.
      // v2 (BN26083107): added the vault-mirror tables (real per-collection
      // tables matching a slice of vault's own schema -- see
      // vault_schema.dart) alongside the pre-existing generic snapshot
      // cache, which stays as-is. onUpgrade only needs to ADD the new
      // tables for an existing install; onCreate covers both for a fresh one.
      // v7 (BI26100325): lesson_resume also remembers WHERE by block (index,
      // movement, how many blocks, words left, title), so reading resumes at the
      // same block after a font-size or renderer change, and Today can offer
      // "Continue reading" without opening the module.
      // v9 (BI26111402): lesson_notes knows whether the server has its latest
      // text (synced_at), what module it belongs to by name (title) and when it
      // was first written (created_at). A note with updated_at > synced_at, or no
      // synced_at at all, is still to be sent, so notes written before v8 are all
      // pushed once on the first sync after the update.
      // v11 (BI26122171): lesson_progress knows whether the server has confirmed each change (synced_at), whether it is
      // an undo (forced) and what the last pull said (server_status), so progress syncs from one source.
      version: 11,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE snapshots (
            key TEXT PRIMARY KEY,
            json TEXT NOT NULL,
            fetched_at INTEGER NOT NULL
          )''');
        await db.execute('''
          CREATE TABLE outbox (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            method TEXT NOT NULL,
            path TEXT NOT NULL,
            body TEXT NOT NULL,
            label TEXT NOT NULL,
            view TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            status TEXT NOT NULL DEFAULT 'pending',
            error TEXT
          )''');
        await db.execute('''
          CREATE TABLE chat (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            role TEXT NOT NULL,
            text TEXT NOT NULL,
            meta TEXT,
            ts INTEGER NOT NULL
          )''');
        await db.execute('''
          CREATE TABLE lesson_resume (
            course TEXT NOT NULL,
            file TEXT NOT NULL,
            scroll_pct INTEGER NOT NULL,
            fraction REAL,
            block_index INTEGER,
            movement TEXT,
            blocks_total INTEGER,
            words_left INTEGER,
            title TEXT,
            updated_at INTEGER NOT NULL,
            PRIMARY KEY (course, file)
          )''');
        await db.execute('''
          CREATE TABLE lesson_notes (
            course TEXT NOT NULL,
            file TEXT NOT NULL,
            text TEXT NOT NULL,
            anchor INTEGER,
            updated_at INTEGER NOT NULL,
            synced_at INTEGER,
            title TEXT,
            created_at INTEGER,
            PRIMARY KEY (course, file)
          )''');
        await db.execute('''
          CREATE TABLE lesson_progress (
            course TEXT NOT NULL,
            file TEXT NOT NULL,
            status TEXT NOT NULL,
            updated_at INTEGER NOT NULL,
            synced_at INTEGER DEFAULT 0,
            forced INTEGER DEFAULT 0,
            server_status TEXT,
            PRIMARY KEY (course, file)
          )''');
        await db.execute('''
          CREATE TABLE study_sessions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            module TEXT NOT NULL,
            started_at INTEGER NOT NULL,
            ended_at INTEGER NOT NULL,
            fraction_read REAL NOT NULL,
            finished INTEGER NOT NULL,
            hour INTEGER NOT NULL,
            block_name TEXT,
            energy INTEGER,
            not_now_reason TEXT,
            synced INTEGER NOT NULL DEFAULT 0
          )''');
        await ensureVaultMirrorTables(db);
        await CdmCache.createTables(db);
        await ensureActivityColumns(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) await ensureVaultMirrorTables(db);
        if (oldVersion < 3) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS lesson_resume (
              course TEXT NOT NULL,
              file TEXT NOT NULL,
              scroll_pct INTEGER NOT NULL,
              updated_at INTEGER NOT NULL,
              PRIMARY KEY (course, file)
            )''');
        }
        if (oldVersion < 4) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS lesson_notes (
              course TEXT NOT NULL,
              file TEXT NOT NULL,
              text TEXT NOT NULL,
              anchor INTEGER,
              updated_at INTEGER NOT NULL,
              PRIMARY KEY (course, file)
            )''');
        }
        if (oldVersion < 5) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS lesson_progress (
              course TEXT NOT NULL,
              file TEXT NOT NULL,
              status TEXT NOT NULL,
              updated_at INTEGER NOT NULL,
              PRIMARY KEY (course, file)
            )''');
          try {
            await db.execute('ALTER TABLE lesson_resume ADD COLUMN fraction REAL');
          } catch (_) {}
        }
        if (oldVersion < 6) await CdmCache.createTables(db);
        if (oldVersion < 7) {
          for (final col in const [
            'block_index INTEGER',
            'movement TEXT',
            'blocks_total INTEGER',
            'words_left INTEGER',
            'title TEXT',
          ]) {
            try {
              await db.execute('ALTER TABLE lesson_resume ADD COLUMN $col');
            } catch (_) {}
          }
        }
        if (oldVersion < 8) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS study_sessions (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              module TEXT NOT NULL,
              started_at INTEGER NOT NULL,
              ended_at INTEGER NOT NULL,
              fraction_read REAL NOT NULL,
              finished INTEGER NOT NULL,
              hour INTEGER NOT NULL,
              block_name TEXT,
              energy INTEGER,
              not_now_reason TEXT,
              synced INTEGER NOT NULL DEFAULT 0
            )''');
        }
        if (oldVersion < 9) await ensureLessonNoteColumns(db);
        if (oldVersion < 10) await ensureActivityColumns(db);
        if (oldVersion < 11) await ensureLessonProgressColumns(db);
      },
    );
    // The schema above carries the v11 progress columns, so nothing is altered at run time.
    return AppDb._(db).._progressCols = Future.value();
  }

  // ---- snapshots ----

  /// [json] is [value] already written out, when the caller has it.
  Future<void> putSnapshot(String key, dynamic value, {String? json}) async {
    final row = {
      'key': key,
      'json': json ?? jsonEncode(value),
      'fetched_at': DateTime.now().millisecondsSinceEpoch,
    };
    if (!key.startsWith(_lessonPrefix)) {
      await _db.insert('snapshots', row, conflictAlgorithm: ConflictAlgorithm.replace);
      return;
    }
    await _lessonRevsReady();
    final rev = value is Map ? '${value['rev'] ?? ''}' : '';
    await _db.transaction((t) async {
      await t.insert('snapshots', row, conflictAlgorithm: ConflictAlgorithm.replace);
      await t.insert('lesson_revs', {'key': key, 'rev': rev}, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  static const _lessonPrefix = 'lesson:';
  Future<void>? _lessonRevs;

  /// BI26122666: the revision of every downloaded module, kept beside its body. Before this, every start read and decoded
  /// all of them (1,500 and more) before the first screen could be drawn, only to learn these few letters.
  /// The index lets the save times be read without walking through the bodies.
  Future<void> _lessonRevsReady() => _lessonRevs ??= () async {
        await _db.execute('CREATE TABLE IF NOT EXISTS lesson_revs (key TEXT PRIMARY KEY, rev TEXT NOT NULL)');
        await _db.execute('CREATE INDEX IF NOT EXISTS snapshots_key_time ON snapshots (key, fetched_at)');
      }();

  /// Every downloaded module's key and revision. [onPart] hears what is known so far while bodies saved by an older
  /// version are read, once, a few at a time.
  Future<Map<String, String>> lessonRevs({void Function(Map<String, String> known)? onPart}) async {
    await _lessonRevsReady();
    final rows = await _db.rawQuery('SELECT s.key AS k, r.rev AS v FROM snapshots s LEFT JOIN lesson_revs r ON r.key = s.key '
        "WHERE s.key >= 'lesson:' AND s.key < 'lesson;'");
    final out = {for (final r in rows) if (r['v'] != null) r['k'] as String: r['v'] as String};
    final missing = [for (final r in rows) if (r['v'] == null) r['k'] as String];
    const part = 40;
    for (var i = 0; i < missing.length; i += part) {
      final keys = <String>[], bodies = <String>[];
      for (final k in missing.skip(i).take(part)) {
        final body = await getSnapshotJson(k);
        if (body == null) continue;
        keys.add(k);
        bodies.add(body);
      }
      final revs = await lessonRevsOf(bodies);
      final b = _db.batch();
      for (var j = 0; j < keys.length; j++) {
        out[keys[j]] = revs[j];
        // A copy saved while this ran wrote its own revision, which stands.
        b.insert('lesson_revs', {'key': keys[j], 'rev': revs[j]}, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      await b.commit(noResult: true);
      onPart?.call(out);
    }
    return out;
  }

  /// BI26122501: the server says a stored copy is still the newest, so only its time moves.
  Future<void> touchSnapshot(String key) async {
    await _db.update('snapshots', {'fetched_at': DateTime.now().millisecondsSinceEpoch}, where: 'key = ?', whereArgs: [key]);
  }

  /// A snapshot is a cache, so reading one never throws. BI26111901: the body is read in slices (see cursor_safe.dart)
  /// so a large one, such as the course catalogue, cannot hit Android's 2 MB row limit, and any row that still cannot
  /// be read or decoded is deleted and reported as a miss. The next refresh fetches it again from the server.
  Future<(dynamic, DateTime)?> getSnapshot(String key) async {
    try {
      final meta = await _db.query('snapshots',
          columns: ['fetched_at'], where: 'key = ?', whereArgs: [key], limit: 1);
      if (meta.isEmpty) return null;
      final json = await readTextCursorSafe(_db,
          table: 'snapshots', column: 'json', where: 'key = ?', whereArgs: [key]);
      if (json == null) return null;
      final value = json.length < kBigJson ? jsonDecode(json) : await decodeJson(json);
      final at = DateTime.fromMillisecondsSinceEpoch(meta.first['fetched_at'] as int);
      return (value, at);
    } catch (e) {
      debugPrint('snapshot "$key" unreadable, dropped: $e');
      try {
        await deleteSnapshot(key);
      } catch (_) {}
      return null;
    }
  }

  /// Keys only, for building an index of what is already on the device without
  /// decoding every cached body. The module library uses it to answer "what can
  /// I read offline" in one query.
  /// The stored text of one snapshot, not decoded, for work that decodes it off the screen's thread.
  Future<String?> getSnapshotJson(String key) async {
    try {
      return await readTextCursorSafe(_db, table: 'snapshots', column: 'json', where: 'key = ?', whereArgs: [key]);
    } catch (e) {
      debugPrint('snapshot "$key" unreadable, skipped: $e');
      return null;
    }
  }

  /// Every key with [prefix] and when its copy was saved (ms).
  Future<Map<String, int>> snapshotStampsWithPrefix(String prefix) async {
    final rows = await _db.query('snapshots',
        columns: ['key', 'fetched_at'], where: 'key LIKE ?', whereArgs: ['$prefix%']);
    return {for (final r in rows) r['key'] as String: (r['fetched_at'] as int?) ?? 0};
  }

  Future<List<String>> snapshotKeysWithPrefix(String prefix) async {
    final rows = await _db.query('snapshots',
        columns: ['key'], where: 'key LIKE ?', whereArgs: ['$prefix%']);
    return rows.map((r) => r['key'] as String).toList();
  }

  Future<void> deleteSnapshot(String key) =>
      _db.delete('snapshots', where: 'key = ?', whereArgs: [key]).then((_) {});

  /// Wipes every cached body. Sign-out only.
  ///
  /// NOTE: this takes the downloaded learning modules with it, which is correct
  /// on sign-out (the mirror belongs to a session) and would be wrong anywhere
  /// else. Nothing but sign-out may call it - a downloaded module stays until
  /// its content changes or ARCHITECT forgets it deliberately.
  Future<void> deleteSnapshots() => _db.delete('snapshots').then((_) {});

  // ---- outbox ----

  Future<int> enqueue({
    required String method,
    required String path,
    required Map<String, dynamic> body,
    required String label,
    required String view,
  }) {
    return _db.insert('outbox', {
      'method': method,
      'path': path,
      'body': jsonEncode(body),
      'label': label,
      'view': view,
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'status': 'pending',
    });
  }

  Future<List<Map<String, dynamic>>> pendingOutbox() async {
    final rows = await _db.query('outbox',
        where: "status = 'pending'",
        orderBy: 'id ASC');
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  Future<int> pendingCount() async {
    final rows = await _db.rawQuery(
        "SELECT COUNT(*) AS n FROM outbox WHERE status = 'pending'");
    return (rows.first['n'] as int?) ?? 0;
  }

  /// BI26122684: pending writes that carry [note], the server having no part running for them.
  Future<int> heldCount(String note) async {
    final rows = await _db.rawQuery("SELECT COUNT(*) AS n FROM outbox WHERE status = 'pending' AND error = ?", [note]);
    return (rows.first['n'] as int?) ?? 0;
  }

  /// BI26111402: writes the server refused. Kept for the Outbox view and a manual retry, never retried on their own.
  Future<int> failedCount() async {
    final rows = await _db.rawQuery(
        "SELECT COUNT(*) AS n FROM outbox WHERE status = 'failed'");
    return (rows.first['n'] as int?) ?? 0;
  }

  /// BI26121235: writes set aside after a final refusal.
  Future<int> droppedCount() async {
    final rows = await _db.rawQuery(
        "SELECT COUNT(*) AS n FROM outbox WHERE status = 'dropped'");
    return (rows.first['n'] as int?) ?? 0;
  }

  /// BI26111402: once, after the update that stopped retrying refusals: every refused write gets one more try, so a
  /// write that only met a blip (a host move, a timeout) goes through and only real refusals stay refused.
  Future<int> retryFailedOnce(String marker) async {
    final done = await _db.query('snapshots', columns: ['key'], where: 'key = ?', whereArgs: [marker], limit: 1);
    if (done.isNotEmpty) return 0;
    final n = await _db.rawUpdate("UPDATE outbox SET status = 'pending' WHERE status = 'failed'");
    await _db.insert('snapshots', {'key': marker, 'json': 'true', 'fetched_at': DateTime.now().millisecondsSinceEpoch},
        conflictAlgorithm: ConflictAlgorithm.replace);
    return n;
  }

  Future<void> markOutbox(int id, String status, [String? error]) async {
    await _db.update('outbox', {'status': status, 'error': error},
        where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteOutbox(int id) async {
    await _db.delete('outbox', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> pruneSentOutbox() async {
    // Keep the last 50 delivered actions for the activity trail.
    await _db.rawDelete('''
      DELETE FROM outbox WHERE status = 'sent' AND id NOT IN
        (SELECT id FROM outbox WHERE status = 'sent' ORDER BY id DESC LIMIT 50)
    ''');
    // BI26121235: set-aside writes are kept 30 days for the Outbox, then go.
    await _db.rawDelete("DELETE FROM outbox WHERE status = 'dropped' AND created_at < ?",
        [DateTime.now().subtract(const Duration(days: 30)).millisecondsSinceEpoch]);
  }

  Future<List<Map<String, dynamic>>> outboxHistory({int limit = 80}) async {
    final rows =
        await _db.query('outbox', orderBy: 'id DESC', limit: limit);
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  // ---- chat ----

  Future<void> addChat(String role, String text,
      {Map<String, dynamic>? meta}) async {
    await _db.insert('chat', {
      'role': role,
      'text': text,
      'meta': meta == null ? null : jsonEncode(meta),
      'ts': DateTime.now().millisecondsSinceEpoch,
    });
    await _db.rawDelete('''
      DELETE FROM chat WHERE id NOT IN
        (SELECT id FROM chat ORDER BY id DESC LIMIT 200)
    ''');
  }

  Future<List<Map<String, dynamic>>> chatHistory({int limit = 100}) async {
    final rows = await _db.query('chat', orderBy: 'id DESC', limit: limit);
    return rows.reversed.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  Future<void> clearChat() => _db.delete('chat').then((_) {});

  // ---- lesson resume (BN26083103, BI26092613) ----

  /// Always-on, offline-safe scroll-position write -- unconditional, online
  /// or offline, since it's purely on-device. This is the real "absolutely
  /// aware" local source of truth; the server-side saveLessonResume()
  /// mutation is best-effort on top of it, not a replacement for it.
  ///
  /// BI26092613: "For scroll position the newest timestamp wins."
  /// Saved locally as a fraction 0 to 1 and scroll_pct.
  Future<void> saveLessonResumeLocal({
    required String course,
    required String file,
    required int scrollPct,
    double? fraction,
    int? updatedAt,
    ReadingAnchor? anchor,
  }) async {
    final now = updatedAt ?? DateTime.now().millisecondsSinceEpoch;
    final existing = await _db.query(
      'lesson_resume',
      columns: ['updated_at'],
      where: 'course = ? AND file = ?',
      whereArgs: [course, file],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      final prevUpdated = existing.first['updated_at'] as int?;
      if (prevUpdated != null && prevUpdated > now) {
        return;
      }
    }
    final effectiveFraction = fraction ?? (scrollPct / 100.0).clamp(0.0, 1.0);
    final data = <String, dynamic>{
      'course': course,
      'file': file,
      'scroll_pct': scrollPct,
      'updated_at': now,
    };
    try {
      await _db.insert(
        'lesson_resume',
        {
          ...data,
          'fraction': effectiveFraction,
          if (anchor != null) ...anchor.toColumns(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      await _db.insert(
        'lesson_resume',
        data,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  /// The saved scroll percentage (0-100) for one lesson, or null if this
  /// lesson has never had a position saved on this device.
  Future<int?> lessonResumeLocal({
    required String course,
    required String file,
  }) async {
    final rows = await _db.query(
      'lesson_resume',
      columns: ['scroll_pct'],
      where: 'course = ? AND file = ?',
      whereArgs: [course, file],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['scroll_pct'] as int?;
  }

  /// The saved block anchor for one lesson, or null when none was saved
  /// (positions saved before v7 only have a fraction).
  Future<ReadingAnchor?> lessonAnchorLocal({
    required String course,
    required String file,
  }) async {
    try {
      final rows = await _db.query('lesson_resume',
          where: 'course = ? AND file = ?', whereArgs: [course, file], limit: 1);
      if (rows.isEmpty) return null;
      return ReadingAnchor.fromRow(rows.first);
    } catch (_) {
      return null;
    }
  }

  /// BI26100325: the most recently read module that is not finished, for the
  /// Today "Continue reading" card. Finished modules (status done) drop off.
  Future<ReadingAnchor?> latestUnfinishedReading() async {
    try {
      final rows = await _db.rawQuery('''
        SELECT r.* FROM lesson_resume r
        LEFT JOIN lesson_progress p ON p.course = r.course AND p.file = r.file
        WHERE r.block_index IS NOT NULL
          AND COALESCE(lower(p.status), '') != 'done'
        ORDER BY r.updated_at DESC LIMIT 1''');
      if (rows.isEmpty) return null;
      return ReadingAnchor.fromRow(rows.first);
    } catch (_) {
      return null;
    }
  }

  /// The saved scroll fraction (0.0 to 1.0) for one lesson, or null if none saved.
  Future<double?> lessonResumeFractionLocal({
    required String course,
    required String file,
  }) async {
    try {
      final rows = await _db.query(
        'lesson_resume',
        columns: ['scroll_pct', 'fraction'],
        where: 'course = ? AND file = ?',
        whereArgs: [course, file],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final row = rows.first;
      if (row['fraction'] != null) {
        return (row['fraction'] as num).toDouble();
      }
      final pct = row['scroll_pct'] as int?;
      return pct != null ? pct / 100.0 : null;
    } catch (_) {
      final pct = await lessonResumeLocal(course: course, file: file);
      return pct != null ? pct / 100.0 : null;
    }
  }

  // ---- lesson progress (BI26092613) ----

  /// Rank for status: done (3) > learning (2) > opened (1) > new (0).
  static int statusRank(String? status) {
    switch (status?.toLowerCase().trim()) {
      case 'done':
        return 3;
      case 'learning':
        return 2;
      case 'opened':
        return 1;
      case 'new':
      default:
        return 0;
    }
  }

  /// Merges two statuses by rank, never downgrading automatically.
  static String mergeStatus(String? a, String? b) {
    final rankA = statusRank(a);
    final rankB = statusRank(b);
    return rankA >= rankB
        ? (a?.toLowerCase().trim() ?? 'new')
        : (b?.toLowerCase().trim() ?? 'new');
  }

  /// Local-first module status save.
  /// Status merges by rank (done > learning > opened > new) and never
  /// downgrades automatically unless [force] is true (explicit user undo).
  ///
  /// BI26122171: a change is saved as waiting (`synced_at` empty) until the server confirms it, so the next sync
  /// sends it from whichever phone made it; saving the status it already has changes nothing.
  Future<void> saveLessonStatusLocal({
    required String course,
    required String file,
    required String status,
    bool force = false,
    int? updatedAt,
  }) async {
    await _progressReady();
    final normStatus = status.toLowerCase().trim();
    final now = updatedAt ?? DateTime.now().millisecondsSinceEpoch;
    final existing = await _db.query(
      'lesson_progress',
      columns: ['status', 'server_status'],
      where: 'course = ? AND file = ?',
      whereArgs: [course, file],
      limit: 1,
    );
    String? serverStatus;
    if (existing.isNotEmpty) {
      final prevStatus = existing.first['status'] as String?;
      serverStatus = existing.first['server_status'] as String?;
      if (!force && statusRank(prevStatus) >= statusRank(normStatus)) return;
      if (force && prevStatus?.toLowerCase().trim() == normStatus) return;
    }
    await _db.insert(
      'lesson_progress',
      {
        'course': course,
        'file': file,
        'status': normStatus,
        'updated_at': now,
        'synced_at': null,
        'forced': force ? 1 : 0,
        'server_status': serverStatus,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// BI26122171: the sync columns on lesson_progress. `synced_at`: null is a change the server has not confirmed
  /// (sent on the next sync), 0 is a row from before this (checked against the next pull), a time is confirmed.
  /// `server_status` is what the last pull said. Safe to run twice.
  static Future<void> ensureLessonProgressColumns(DatabaseExecutor db) async {
    for (final col in const ['synced_at INTEGER DEFAULT 0', 'forced INTEGER DEFAULT 0', 'server_status TEXT']) {
      try {
        await db.execute('ALTER TABLE lesson_progress ADD COLUMN $col');
      } catch (_) {}
    }
  }

  Future<void>? _progressCols;
  Future<void> _progressReady() => _progressCols ??= ensureLessonProgressColumns(_db);

  /// The changes this phone made that the server has not confirmed yet, oldest first.
  Future<List<Map<String, Object?>>> waitingLessonStatuses({int limit = 200}) async {
    await _progressReady();
    return _db.query('lesson_progress', where: 'synced_at IS NULL', orderBy: 'updated_at ASC', limit: limit);
  }

  /// The server has [status] for this module (as sent, or already at least that). Only marks the row if it still
  /// holds [status], so a newer change made while the send was out stays waiting.
  Future<void> markLessonStatusSynced({required String course, required String file, required String status, String? serverStatus}) async {
    await _progressReady();
    await _db.update(
      'lesson_progress',
      {
        'status': serverStatus ?? status,
        'synced_at': DateTime.now().millisecondsSinceEpoch,
        'forced': 0,
        'server_status': serverStatus ?? status,
      },
      where: 'course = ? AND file = ? AND status = ?',
      whereArgs: [course, file, status],
    );
  }

  Future<String?> lessonStatusLocal({
    required String course,
    required String file,
  }) async {
    final rows = await _db.query(
      'lesson_progress',
      columns: ['status'],
      where: 'course = ? AND file = ?',
      whereArgs: [course, file],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['status'] as String?;
  }

  Future<Map<String, String>> allLessonStatusesLocal([String? course]) async {
    final rows = course == null
        ? await _db.query('lesson_progress')
        : await _db.query(
            'lesson_progress',
            where: 'course = ?',
            whereArgs: [course],
          );
    final out = <String, String>{};
    for (final r in rows) {
      final c = r['course'] as String? ?? '';
      final f = r['file'] as String? ?? '';
      final s = r['status'] as String? ?? '';
      out['$c/$f'] = s;
    }
    return out;
  }

  // ---- lesson notes (BI26092614) ----

  /// BI26111402: adds the sync columns to an older lesson_notes table. Safe to
  /// run twice: a column that is already there is skipped.
  static Future<void> ensureLessonNoteColumns(DatabaseExecutor db) async {
    for (final col in const [
      'synced_at INTEGER',
      'title TEXT',
      'created_at INTEGER',
    ]) {
      try {
        await db.execute('ALTER TABLE lesson_notes ADD COLUMN $col');
      } catch (_) {}
    }
  }

  /// BI26112913: what a reading or listening session needs for the learning analytics.
  static Future<void> ensureActivityColumns(DatabaseExecutor db) async {
    for (final col in const [
      'active_ms INTEGER NOT NULL DEFAULT 0',
      'course TEXT',
      'title TEXT',
      'kind TEXT',
      'words INTEGER',
      'scrolls INTEGER NOT NULL DEFAULT 0',
    ]) {
      try {
        await db.execute('ALTER TABLE study_sessions ADD COLUMN $col');
      } catch (_) {}
    }
  }

  Future<void>? _noteCols;
  Future<void> _notesReady() => _noteCols ??= ensureLessonNoteColumns(_db);

  /// Saves a lesson note on the phone. The note stays unsynced until
  /// [markLessonNoteSynced] records that the server has this exact version.
  /// Returns the updated_at it was stored with.
  Future<int> saveLessonNoteLocal({
    required String course,
    required String file,
    required String text,
    int? anchor,
    String? title,
  }) async {
    await _notesReady();
    final now = DateTime.now().millisecondsSinceEpoch;
    final prior = await lessonNoteLocal(course: course, file: file);
    // Keep updated_at strictly increasing so a save in the same millisecond as
    // a sync still reads as newer than what was sent.
    final priorAt = (prior?['updated_at'] as int?) ?? 0;
    final at = now > priorAt ? now : priorAt + 1;
    await _db.insert(
      'lesson_notes',
      {
        'course': course,
        'file': file,
        'text': text,
        'anchor': anchor ?? prior?['anchor'],
        'updated_at': at,
        'synced_at': prior?['synced_at'],
        'title': (title != null && title.trim().isNotEmpty)
            ? title.trim()
            : prior?['title'],
        'created_at': prior?['created_at'] ?? at,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return at;
  }

  /// BI26122540: what is overwritten in this database is zeroed on disk from here on, so a note's words do not linger in free
  /// pages once it is locked.
  Future<void> eraseOverwritten() async {
    try {
      await _db.rawQuery('PRAGMA secure_delete = ON');
    } catch (_) {}
  }

  /// Takes a note that came from the server into the phone, already synced.
  Future<void> adoptLessonNoteFromServer({
    required String course,
    required String file,
    required String text,
  }) async {
    await _notesReady();
    final prior = await lessonNoteLocal(course: course, file: file);
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.insert(
      'lesson_notes',
      {
        'course': course,
        'file': file,
        'text': text,
        'anchor': prior?['anchor'],
        'updated_at': now,
        'synced_at': now,
        'title': prior?['title'],
        'created_at': prior?['created_at'] ?? now,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Records that the server holds the version saved at [version]. A newer
  /// edit made while the send was in flight stays unsynced.
  Future<void> markLessonNoteSynced({
    required String course,
    required String file,
    required int version,
  }) async {
    await _notesReady();
    await _db.rawUpdate(
      'UPDATE lesson_notes SET synced_at = ? '
      'WHERE course = ? AND file = ? AND updated_at = ?',
      [version, course, file, version],
    );
  }

  /// The locally-saved note for one lesson, or null if none saved yet.
  Future<Map<String, dynamic>?> lessonNoteLocal({
    required String course,
    required String file,
  }) async {
    await _notesReady();
    final rows = await _db.query(
      'lesson_notes',
      where: 'course = ? AND file = ?',
      whereArgs: [course, file],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Map<String, dynamic>.from(rows.first);
  }

  /// Every note on the phone, newest edit first.
  Future<List<Map<String, dynamic>>> allLessonNotes() async {
    await _notesReady();
    final rows = await _db.query('lesson_notes', orderBy: 'updated_at DESC');
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  /// Notes the server does not have yet, oldest edit first.
  Future<List<Map<String, dynamic>>> unsyncedLessonNotes() async {
    await _notesReady();
    final rows = await _db.query(
      'lesson_notes',
      where: 'synced_at IS NULL OR updated_at > synced_at',
      orderBy: 'updated_at ASC',
    );
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  // ---- vault mirror (BN26083107, BI26092608) ----

  /// Extracts and upserts whatever `kMirrorSources` declares for this
  /// snapshot key -- a no-op for the (still-majority) snapshot keys with no
  /// mirror source declared yet. When [isFullPull] is true, prunes local rows
  /// not present in the server response. Called from `Snapshot.refresh()`.
  Future<Map<String, int>> mirrorSnapshot(
    String snapshotKey,
    dynamic responseJson, {
    bool isFullPull = false,
    Iterable<String>? pendingOutboxIds,
  }) =>
      mirrorSnapshotIntoVaultTables(
        _db,
        snapshotKey,
        responseJson,
        isFullPull: isFullPull,
        pendingOutboxIds: pendingOutboxIds,
      );

  /// Deletes local rows in [table] whose ID is not in [keepIds], protecting
  /// pending writes in outbox.
  Future<int> pruneVault(
    String table,
    Iterable<String> keepIds, [
    Iterable<String>? pendingOutboxIds,
  ]) =>
      pruneVaultRows(_db, table, keepIds, pendingOutboxIds);

  /// Every row currently mirrored into `table` (see `vault_schema.dart`'s
  /// `kVaultTables` for the declared columns), same shape a server-side
  /// `vault.read()` would return.
  Future<List<VaultRow>> vaultRows(String table) => readVaultRows(_db, table);

  /// Returns `base` (a decoded API response, or the cached blob) with its
  /// mirrored fields refreshed from the live per-collection tables --
  /// same JSON shape, per-row merge, never a blind replace. See
  /// `overlayVaultMirror`'s own doc comment for why. A no-op for a
  /// snapshot key with no mirror source declared.
  ///
  /// BI26092613: Also overlays local `lesson_progress` so local module
  /// status is merged by rank and never downgraded on sync.
  ///
  /// [fresh] is true when [base] is what the server just answered (not the stored copy): only then does the server's
  /// word settle the phone's own progress rows (BI26122171).
  Future<dynamic> overlayVaultMirror(String snapshotKey, dynamic base, {bool fresh = false}) async {
    final baseWithMirror =
        await overlayVaultMirrorTables(_db, snapshotKey, base);
    if (snapshotKey != 'learning' && !snapshotKey.startsWith('lesson:')) return baseWithMirror;
    await _progressReady();
    return overlayLessonProgressLocal(_db, snapshotKey, baseWithMirror, fresh: fresh);
  }

  // ---- study sessions (BI26101606) ----
  Future<int> insertStudySession(Map<String, dynamic> row) => _db.insert('study_sessions', row);
  Future<List<Map<String, dynamic>>> getStudySessions({int limit = 100}) =>
      _db.query('study_sessions', orderBy: 'id DESC', limit: limit);

  /// BI26112913: a running session is written every half minute, so the dashboard is current while reading.
  Future<int> updateStudySession(int id, Map<String, dynamic> row) =>
      _db.update('study_sessions', row, where: 'id = ?', whereArgs: [id]);

  /// Every session since [sinceMs], oldest first.
  Future<List<Map<String, dynamic>>> studySessionsSince(int sinceMs) =>
      _db.query('study_sessions', where: 'started_at >= ?', whereArgs: [sinceMs], orderBy: 'started_at ASC');
  Future<int> getStudySessionCount() async {
    final r = await _db.rawQuery('SELECT COUNT(*) as c FROM study_sessions');
    return (r.first['c'] as num?)?.toInt() ?? 0;
  }
}

/// Overlays local `lesson_progress` onto `learning` and `lesson:*` snapshots.
///
/// BI26122171 (Sconl, 21 Dec 2026: "they should be reading from the same source and updating to the same source"):
/// the server's progress is the one source. Only this phone's changes the server has not confirmed yet (waiting, or
/// from before this and not yet checked) are laid over it, by rank (an undo exactly). A confirmed row follows the
/// server, so a step taken on another phone shows here, and an undo made elsewhere is not pushed back up.
/// With [fresh] (a server answer, not the stored copy), each row learns what the server holds: a waiting change the
/// server already has is marked confirmed, an unchecked row the server is behind on becomes waiting (sent next sync).
Future<dynamic> overlayLessonProgressLocal(
  DatabaseExecutor db,
  String snapshotKey,
  dynamic base, {
  bool fresh = false,
}) async {
  if (base == null) return base;
  try {
    if (snapshotKey == 'learning') {
      if (base is! Map) return base;
      final merged = Map<String, dynamic>.from(base);
      final courses = merged['courses'];
      if (courses is! List) return merged;

      final localRows = await db.query('lesson_progress');
      if (localRows.isEmpty) return merged;

      final server = fresh ? serverLessonStatuses(merged) : const <String, String>{};
      final raise = <String, String>{};
      final exact = <String, String>{};
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final r in localRows) {
        final c = r['course']?.toString() ?? '';
        final f = r['file']?.toString() ?? '';
        final s = (r['status']?.toString() ?? '').toLowerCase().trim();
        if (c.isEmpty || f.isEmpty || s.isEmpty) continue;
        final key = '$c/$f';
        final synced = r['synced_at'] as int?;
        final forced = (r['forced'] as int? ?? 0) == 1;
        final srv = server[key];
        if (srv != null) {
          final serverHasIt = forced ? srv == s : AppDb.statusRank(srv) >= AppDb.statusRank(s);
          if (synced != null && synced > 0) {
            // Confirmed before: the server's word stands, including a step back made on another phone.
            if (srv != s || r['server_status'] != srv) {
              await db.update('lesson_progress', {'status': srv, 'server_status': srv, 'forced': 0},
                  where: 'course = ? AND file = ?', whereArgs: [c, f]);
            }
            continue;
          }
          if (serverHasIt) {
            await db.update('lesson_progress', {'status': srv, 'server_status': srv, 'synced_at': now, 'forced': 0},
                where: 'course = ? AND file = ?', whereArgs: [c, f]);
            continue;
          }
          // The server is behind this phone: keep the row waiting so the next sync sends it.
          await db.update('lesson_progress', {'server_status': srv, 'synced_at': null},
              where: 'course = ? AND file = ?', whereArgs: [c, f]);
        } else if (synced != null && synced > 0) {
          continue;
        }
        (forced ? exact : raise)[key] = s;
      }

      // 28 Nov 2026: the same step moves the course and track totals, so the bars agree with the statuses.
      final raised = withLessonStatuses(merged, raise);
      return exact.isEmpty ? raised : withLessonStatuses(raised, exact, force: true);
    } else if (snapshotKey.startsWith('lesson:')) {
      if (base is! Map) return base;
      final parts = snapshotKey.substring('lesson:'.length).split('/');
      if (parts.length >= 2) {
        final course = parts[0];
        final file = parts.sublist(1).join('/');
        final rows = await db.query(
          'lesson_progress',
          columns: ['status', 'synced_at', 'forced'],
          where: 'course = ? AND file = ?',
          whereArgs: [course, file],
          limit: 1,
        );
        if (rows.isNotEmpty) {
          final synced = rows.first['synced_at'] as int?;
          if (synced != null && synced > 0) return base;
          final localStatus = rows.first['status'] as String?;
          final merged = Map<String, dynamic>.from(base);
          final serverStatus = merged['status']?.toString() ?? 'new';
          merged['status'] = (rows.first['forced'] as int? ?? 0) == 1
              ? (localStatus ?? serverStatus)
              : AppDb.mergeStatus(localStatus, serverStatus);
          return merged;
        }
      }
    }
  } catch (_) {}
  return base;
}

/// `course/file` to status, as the server's library payload states it.
Map<String, String> serverLessonStatuses(dynamic learning) {
  final out = <String, String>{};
  if (learning is! Map) return out;
  final courses = learning['courses'];
  if (courses is! List) return out;
  for (final c in courses) {
    if (c is! Map) continue;
    final id = '${c['ID'] ?? c['id'] ?? ''}';
    final lessons = c['lessons'];
    if (id.isEmpty || lessons is! List) continue;
    for (final l in lessons) {
      if (l is! Map) continue;
      final f = '${l['file'] ?? ''}';
      if (f.isEmpty) continue;
      final st = '${l['status'] ?? ''}'.toLowerCase().trim();
      out['$id/$f'] = st.isEmpty ? 'new' : st;
    }
  }
  return out;
}


/// Where a reader stopped in a module, by block (BI26100325).
class ReadingAnchor {
  const ReadingAnchor({
    this.course = '',
    this.file = '',
    required this.block,
    required this.movement,
    required this.blocksTotal,
    required this.wordsLeft,
    this.title = '',
    this.updatedAt = 0,
  });

  final String course;
  final String file;

  /// Index of the first visible block.
  final int block;
  final String movement;
  final int blocksTotal;
  final int wordsLeft;
  final String title;
  final int updatedAt;

  /// About how many minutes of reading remain, at 200 words a minute (min 1 when any words are left).
  int get minutesLeft => wordsLeft <= 0 ? 0 : (wordsLeft / 200).ceil();

  Map<String, Object?> toColumns() => {
        'block_index': block,
        'movement': movement,
        'blocks_total': blocksTotal,
        'words_left': wordsLeft,
        'title': title,
      };

  static ReadingAnchor? fromRow(Map<String, Object?> r) {
    final b = r['block_index'];
    if (b is! int) return null;
    return ReadingAnchor(
      course: (r['course'] ?? '').toString(),
      file: (r['file'] ?? '').toString(),
      block: b,
      movement: (r['movement'] ?? '').toString(),
      blocksTotal: (r['blocks_total'] as int?) ?? 0,
      wordsLeft: (r['words_left'] as int?) ?? 0,
      title: (r['title'] ?? '').toString(),
      updatedAt: (r['updated_at'] as int?) ?? 0,
    );
  }
}

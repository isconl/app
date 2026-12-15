/// BI26121520 (Sconl, 15 Dec 2026): "an important metric to start tracking is time spent taking notes... per note,
/// per space, analytics per day, cycle etc".
///
/// Active writing time per note page. Each keystroke adds the gap since the previous one, capped at [idleCap], so a
/// card left open while he reads does not count. Kept on the phone as snapshot `notes.time.v1`
/// ({entryId: milliseconds}); the notes analytics read it.
library;

import 'dart:async';

import 'db.dart';

class NoteTime {
  NoteTime._();
  static final instance = NoteTime._();

  static const key = 'notes.time.v1';
  static const idleCap = Duration(seconds: 45);

  /// The key a new page's time is kept under until the page has an id.
  static const pendingId = '_pending';

  final Map<String, int> _ms = {};
  bool _loaded = false;
  String? _lastId;
  DateTime? _lastAt;
  int _ticks = 0;
  AppDb? _db;

  Map<String, int> get all => Map.unmodifiable(_ms);

  Future<Map<String, int>> load(AppDb db) async {
    _db = db;
    if (_loaded) return all;
    final snap = await db.getSnapshot(key);
    final v = snap?.$1;
    if (v is Map) {
      v.forEach((k, ms) {
        if (ms is num) _ms['$k'] = (_ms['$k'] ?? 0) + ms.toInt();
      });
    }
    _loaded = true;
    return all;
  }

  /// A keystroke on page [entryId] at [now]. Pure apart from the debounced save.
  void tick(String? entryId, DateTime now, {AppDb? db}) {
    if (db != null) _db = db;
    if (entryId == null) {
      _lastAt = now;
      return;
    }
    if (_lastAt != null && _lastId == entryId) {
      final gap = now.difference(_lastAt!);
      if (gap > Duration.zero) {
        final add = gap > idleCap ? idleCap : gap;
        _ms[entryId] = (_ms[entryId] ?? 0) + add.inMilliseconds;
      }
    }
    _lastId = entryId;
    _lastAt = now;
    // Saved every 40 keystrokes and when the card closes; no timer, so nothing outlives the card.
    if (++_ticks % 40 == 0) unawaited(save());
  }

  /// A pending page got its id: its time moves across.
  void rename(String from, String to) {
    final v = _ms.remove(from);
    if (v != null) _ms[to] = (_ms[to] ?? 0) + v;
    if (_lastId == from) _lastId = to;
  }

  /// The card closed: the next keystroke starts a fresh run.
  void pause() {
    _lastId = null;
    _lastAt = null;
    unawaited(save());
  }

  Future<void> save() async {
    final db = _db;
    _ms.remove(pendingId);
    if (db == null || _ms.isEmpty) return;
    try {
      if (!_loaded) {
        final kept = Map<String, int>.of(_ms);
        _ms.clear();
        await load(db);
        kept.forEach((k, v) => _ms[k] = (_ms[k] ?? 0) + v);
      }
      await db.putSnapshot(key, _ms);
    } catch (_) {
      // A cache: losing a few seconds of timing never matters more than the note.
    }
  }

  /// Tests only.
  void resetForTest() {
    _ms.clear();
    _loaded = false;
    _lastId = null;
    _lastAt = null;
  }
}

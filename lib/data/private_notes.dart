import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

import '../api/client.dart';
import '../services/platform.dart';
import '../util/fmt.dart' as fmt;
import 'db.dart';
import 'note_entries.dart';

/// BI26122540 (Sconl, 24 Dec 2026: a padlock on notes, opened by fingerprint). A locked note's words are kept apart from
/// everything else on the phone: encrypted under a key held in Android's keystore, never in the notes database, the module's
/// note text, the search, a list, a notification or a log. The module keeps only a stub (`locked=1`, "[private note]"), so
/// whatever reads notes has no words to show. On the server they go to hub's private notes, inside vault, and nowhere else.
class PrivateNote {
  const PrivateNote({required this.id, required this.at, required this.text, this.course = '', this.file = '', this.quote = '', this.where = '', this.tags = const [], this.attachments = const []});
  final String id, text, course, file, quote, where;

  /// When it was last changed, ms: the newest copy wins between phones.
  final int at;
  final List<String> tags, attachments;

  PrivateNote copyWith({String? text, int? at, List<String>? tags, List<String>? attachments}) => PrivateNote(
      id: id, at: at ?? this.at, text: text ?? this.text, course: course, file: file, quote: quote, where: where,
      tags: tags ?? this.tags, attachments: attachments ?? this.attachments);

  Map<String, dynamic> toJson() => {'id': id, 'at': at, 'text': text, 'course': course, 'file': file, 'quote': quote, 'where': where, 'tags': tags, 'att': attachments};

  static PrivateNote of(Map<String, dynamic> m) => PrivateNote(
      id: fmt.s(m['id']), at: m['at'] is num ? (m['at'] as num).toInt() : 0, text: fmt.s(m['text']), course: fmt.s(m['course']), file: fmt.s(m['file']),
      quote: fmt.s(m['quote']), where: fmt.s(m['where']),
      tags: [for (final t in (m['tags'] as List? ?? const [])) '$t'], attachments: [for (final t in (m['att'] as List? ?? const [])) '$t']);
}

/// What came of asking for the fingerprint.
enum UnlockResult { ok, refused, noScreenLock }

/// Where the words sit on the phone. The real one is Android's keystore-backed storage; tests hand in a map.
abstract class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class KeystoreSecretStore implements SecretStore {
  static const _s = FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));
  @override
  Future<String?> read(String key) => _s.read(key: key);
  @override
  Future<void> write(String key, String value) => _s.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _s.delete(key: key);
}

class PrivateNotes {
  PrivateNotes({required this.apiOf, this.db, SecretStore? store, Future<UnlockResult> Function()? unlock, Future<void> Function(bool)? hideScreen})
      : store = store ?? KeystoreSecretStore(),
        unlock = unlock ?? _fingerprint,
        hideScreen = hideScreen ?? PlatformBridge.instance.hideScreen;

  /// The app's own; set at start ([AppServices.boot]) and by tests.
  static PrivateNotes? instance;

  final ApiClient Function() apiOf;
  final AppDb? db;
  final SecretStore store;

  /// Fingerprint, or the phone's own PIN when the sensor cannot be used. Every opening asks.
  final Future<UnlockResult> Function() unlock;

  /// No screenshots, and a blank card in recent apps, while a private note is on screen.
  final Future<void> Function(bool on) hideScreen;

  static const _indexKey = 'pnotes.index';
  static String _key(String id) => 'pnote.$id';

  static Future<UnlockResult> _fingerprint() async {
    try {
      final auth = LocalAuthentication();
      if (!await auth.isDeviceSupported()) return UnlockResult.noScreenLock;
      final ok = await auth.authenticate(localizedReason: 'Open a private note', options: const AuthenticationOptions(stickyAuth: true, sensitiveTransaction: true));
      return ok ? UnlockResult.ok : UnlockResult.refused;
    } catch (_) {
      return UnlockResult.refused;
    }
  }

  Future<void> _tail = Future.value();
  Future<T> _serial<T>(Future<T> Function() f) {
    final r = _tail.then((_) => f());
    _tail = r.then((_) {}, onError: (_) {});
    return r;
  }

  /// `{id: {at, sent}}`: which notes this phone holds and which the server has.
  Future<Map<String, dynamic>> _index() async {
    try {
      return fmt.m(jsonDecode(await store.read(_indexKey) ?? '{}'));
    } catch (_) {
      return {};
    }
  }

  Future<void> _setIndex(String id, Map<String, dynamic>? v) async {
    final all = await _index();
    v == null ? all.remove(id) : all[id] = v;
    await store.write(_indexKey, jsonEncode(all));
  }

  Future<PrivateNote?> _local(String id) async {
    final raw = await store.read(_key(id));
    if (raw == null) return null;
    try {
      return PrivateNote.of(fmt.m(jsonDecode(raw)));
    } catch (_) {
      return null;
    }
  }

  /// Keeps a note on the phone and checks it reads back, before its caller lets go of any other copy. Throws if it cannot.
  Future<void> save(PrivateNote n) => _serial(() async {
        try {
          await store.write(_key(n.id), jsonEncode(n.toJson()));
          final back = await _local(n.id);
          if (back == null || back.text != n.text) throw StateError('the private note could not be kept on this phone');
          await _setIndex(n.id, {'at': n.at, 'sent': false});
        } catch (_) {
          // The phone's own store failed: the server's private store is the only other place these words may go.
          final res = fmt.m(await apiOf().postJson('/api/notes/private', n.toJson(), queueIfOffline: false));
          if (res['ok'] != true) rethrow;
        }
      });

  /// The words, from this phone or else from the server. Only call after [unlock] said ok.
  Future<PrivateNote?> open(String id) async {
    final mine = await _local(id);
    if (mine != null) return mine;
    return _fetch(id);
  }

  Future<PrivateNote?> _fetch(String id) async {
    final n = PrivateNote.of({...fmt.m(await apiOf().getJson('/api/notes/private?id=${Uri.encodeQueryComponent(id)}', stored: false)), 'id': id});
    if (n.text.isEmpty) return null;
    await _serial(() async {
      await store.write(_key(id), jsonEncode(n.toJson()));
      await _setIndex(id, {'at': n.at, 'sent': true});
    });
    return n;
  }

  /// The note is open again (its words are back in the module's note), so this phone's private copy goes. The server learns
  /// it from the note itself, which carries `locked=0` once.
  Future<void> forget(String id) => _serial(() async {
        await store.delete(_key(id));
        await _setIndex(id, null);
      });

  /// Sends what the server does not have. [mark] is off in Android's background task, which must not write the index the open
  /// app may be writing; a note sent twice changes nothing.
  Future<int> pushAll({bool mark = true}) async {
    var sent = 0;
    final all = await _index();
    for (final id in all.keys.toList()) {
      if (fmt.m(all[id])['sent'] == true) continue;
      final n = await _local(id);
      if (n == null) continue;
      try {
        final res = fmt.m(await apiOf().postJson('/api/notes/private', n.toJson(), queueIfOffline: false));
        if (res['ok'] != true) continue;
        sent++;
        if (!mark) continue;
        if (res['kept'] == 'newer') {
          await _fetch(id);
        } else {
          await _serial(() async {
            // An edit made while this was on its way stays to be sent.
            if (fmt.m((await _index())[id])['at'] == n.at) await _setIndex(id, {'at': n.at, 'sent': true});
          });
        }
      } on OfflineException {
        break;
      } catch (_) {
        // The next sync tries again; the words are safe here meanwhile.
      }
    }
    return sent;
  }

  /// One round with the server: send ours, take newer ones, and lock any note here that was locked on another phone.
  Future<int> sync() async {
    final sent = await pushAll();
    final Map<String, dynamic> res;
    try {
      res = fmt.m(await apiOf().getJson('/api/notes/private', stored: false));
    } catch (_) {
      return sent;
    }
    final index = await _index();
    final ids = <String>{};
    for (final n in fmt.lm(res['notes'])) {
      final id = fmt.s(n['id']), at = n['at'] is num ? (n['at'] as num).toInt() : 0;
      if (id.isEmpty) continue;
      ids.add(id);
      final mine = fmt.m(index[id]);
      if (mine.isNotEmpty && (mine['sent'] != true || (mine['at'] as num? ?? 0) >= at)) continue;
      try {
        await _fetch(id);
      } catch (_) {}
    }
    await _lockHere(ids);
    return sent;
  }

  Future<void> _lockHere(Set<String> ids) async {
    final d = db;
    if (d == null || ids.isEmpty) return;
    await d.eraseOverwritten();
    for (final row in await d.allLessonNotes()) {
      // A note still to be sent goes up as it is; hub keeps its words apart and the stub comes back with the next read.
      final synced = row['synced_at'] as int?, updated = row['updated_at'] as int? ?? 0;
      if (synced == null || updated > synced) continue;
      final entries = parseNoteEntries(fmt.s(row['text']));
      if (!entries.any((e) => ids.contains(e.id) && !e.locked)) continue;
      final held = <String>{for (final e in entries) if (ids.contains(e.id) && await _local(e.id) != null) e.id};
      await d.adoptLessonNoteFromServer(
          course: fmt.s(row['course']), file: fmt.s(row['file']), text: serializeNoteEntries([for (final e in entries) held.contains(e.id) ? e.toLocked() : e]));
    }
  }
}

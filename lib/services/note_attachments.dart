/// BI26121516 (Sconl, 15 Dec 2026): "In the squircle buttons here, provision for one for adding attachments and one for
/// taking images, both items to be sent to a well architected database ... efficient ... secure and one that is
/// portable enough to travel with the app into whatever device I am logged into isconl".
///
/// The store is hold, the estate's file service: every attachment is uploaded through hold's resumable queue to
/// `notes/attachments/<yyyy>/<mm>/<id>_<name>` in his own tenant, so it follows his login to any device. Until the upload
/// lands, the file is kept in the app's private storage (Android encrypts app data at rest; no other app can read it),
/// which is also the fast path when the note is read again on this phone. A photo is shrunk before it leaves the phone.
/// The note marker carries only the hold paths (`att="..."`, note_entries.dart).
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../data/db.dart';
import '../data/hold_data.dart';
import '../data/hold_offline.dart';
import '../data/hold_uploads.dart';

class NoteAttachments extends ChangeNotifier {
  NoteAttachments._();
  static final instance = NoteAttachments._();

  HoldApi? _api;
  UploadQueue? _queue;
  Directory? _dir;

  bool get ready => _api != null;
  UploadQueue? get queue => _queue;

  Future<void> init(HoldApi api, UploadStore store) async {
    if (_api != null) return;
    _api = api;
    _queue = UploadQueue(api, store);
    _queue!.addListener(notifyListeners);
    try {
      _dir = await _localDir();
      await _queue!.restore();
      // A restart left jobs waiting for their bytes: give them the phone's copy back.
      for (final j in _queue!.jobs.where((j) => j.state != UploadState.done)) {
        final f = File('${_dir!.path}/${j.name}');
        if (await f.exists()) _queue!.attach(j.id, BytesSource(await f.readAsBytes()));
      }
    } catch (_) {}
  }

  static Future<Directory> _localDir() async {
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}/note_attachments');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// The hold folder for a moment, and a file name kept unique by [id].
  static String holdPathFor(DateTime at, String id, String name) {
    final safe = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    final clipped = safe.length > 60 ? safe.substring(safe.length - 60) : safe;
    return 'notes/attachments/${at.year}/${at.month.toString().padLeft(2, '0')}/${id}_$clipped';
  }

  static bool isImage(String path) => RegExp(r'\.(jpe?g|png|webp|gif|heic)$', caseSensitive: false).hasMatch(path);

  /// BI26121602: a voice note recorded in the composer (and any audio file attached).
  static bool isAudio(String path) => RegExp(r'\.(m4a|aac|mp3|wav|ogg|opus)$', caseSensitive: false).hasMatch(path);

  /// Keeps [bytes] on the phone and queues them for hold. Returns the hold path the note keeps.
  Future<String> add(Uint8List bytes, String name, {DateTime? at}) async {
    final when = at ?? DateTime.now();
    final id = when.microsecondsSinceEpoch.toRadixString(36);
    final path = holdPathFor(when, id, name);
    final fileName = path.split('/').last;
    try {
      _dir ??= await _localDir();
      await File('${_dir!.path}/$fileName').writeAsBytes(bytes, flush: true);
    } catch (_) {}
    final q = _queue;
    if (q != null) {
      final folder = path.substring(0, path.lastIndexOf('/'));
      try {
        await _api?.mkdir(folder);
      } catch (_) {
        // Offline or it exists: the upload creates what it needs or waits.
      }
      q.add(folder, fileName, BytesSource(bytes));
    }
    notifyListeners();
    return path;
  }

  /// Whether [path] is still on its way to hold.
  bool pending(String path) {
    final q = _queue;
    if (q == null) return false;
    return q.jobs.any((j) => j.destination == path && j.state != UploadState.done);
  }

  /// The attachment's bytes: the phone's copy first, else hold (through its offline cache).
  Future<Uint8List?> bytesOf(String path) async {
    try {
      _dir ??= await _localDir();
      final f = File('${_dir!.path}/${path.split('/').last}');
      if (await f.exists()) return await f.readAsBytes();
    } catch (_) {}
    try {
      return await _api?.read(path);
    } catch (_) {
      return null;
    }
  }

  /// Wires the store to the app's hold client and database (called once by the shell).
  static Future<void> wire(HoldApi http, AppDb db) =>
      instance.init(OfflineHoldApi(http, HoldOfflineStore.instance), _NotesUploadStore(db));
}

class _NotesUploadStore implements UploadStore {
  _NotesUploadStore(this.db);
  final AppDb db;
  static const _key = 'notes.uploads.v1';

  @override
  Future<String?> read() async {
    try {
      final v = (await db.getSnapshot(_key))?.$1;
      return v is Map ? v['jobs'] as String? : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String json) async {
    try {
      await db.putSnapshot(_key, {'jobs': json});
    } catch (_) {}
  }
}

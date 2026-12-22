import '../api/client.dart';
import 'db.dart';

/// BI26122171 (Sconl, 21 Dec 2026, note nhpa5sr40go): "ensure that progress on any device shows up on all devices
/// upon sync, they should be reading from the same source and updating to the same source even with offline".
///
/// The server's module progress is the one source. A phone keeps its own changes as waiting rows in
/// `lesson_progress` until the server confirms them, and sends them on every sync (this pusher), online or after a
/// spell offline. The server only moves a module's progress up unless the write is an undo (`force`), so a late or
/// stale send can never lower what another phone recorded. What the pull brings back settles the rows
/// (`overlayLessonProgressLocal`), so a step taken on another phone shows here too.
class ProgressSync {
  ProgressSync({required this.apiOf, required this.db});

  final ApiClient Function() apiOf;
  final AppDb db;
  bool _pushing = false;

  /// Sends one change and marks it confirmed. Returns the server's answer, or null when it did not take it now
  /// (offline, or a fault that may pass), in which case the row stays waiting for the next sync.
  static Future<dynamic> send(
    ApiClient api,
    AppDb db, {
    required String course,
    required String file,
    required String status,
    bool force = false,
  }) async {
    try {
      final res = await api.postJson(
        '/api/learning/progress',
        {'course': course, 'lesson': file, 'status': status, if (force) 'force': true},
        queueIfOffline: false,
      );
      final stored = res is Map && res['status'] is String ? (res['status'] as String) : status;
      await db.markLessonStatusSynced(course: course, file: file, status: status, serverStatus: stored);
      return res ?? const {'success': true};
    } on OfflineException {
      return null;
    } on ApiException catch (e) {
      // A refusal that will not pass by waiting (a module the server no longer has) stays waiting on the phone,
      // never marked confirmed, so the pull cannot overwrite the phone's progress with a value the server never
      // took; pushAll goes on to the next row.
      if (!e.transient) return refused;
      return null;
    } catch (_) {
      return null;
    }
  }

  /// [send]'s answer for a write the server refused outright (not a reach problem).
  static const Object refused = Object();

  /// Every waiting change, oldest first. Stops at the first sign the server is out of reach. Returns how many the
  /// server took.
  Future<int> pushAll() async {
    if (_pushing) return 0;
    _pushing = true;
    var n = 0;
    try {
      for (final r in await db.waitingLessonStatuses()) {
        final course = '${r['course'] ?? ''}';
        final file = '${r['file'] ?? ''}';
        final status = '${r['status'] ?? ''}';
        if (course.isEmpty || file.isEmpty || status.isEmpty) continue;
        final forced = (r['forced'] as int? ?? 0) == 1;
        final server = r['server_status'] as String?;
        // The last pull already showed the server at or past this step: nothing to send.
        if (!forced && server != null && AppDb.statusRank(server) >= AppDb.statusRank(status)) {
          await db.markLessonStatusSynced(course: course, file: file, status: status, serverStatus: server);
          continue;
        }
        final res = await send(apiOf(), db, course: course, file: file, status: status, force: forced);
        if (res == null) break;
        if (identical(res, refused)) continue;
        n++;
      }
    } finally {
      _pushing = false;
    }
    return n;
  }
}

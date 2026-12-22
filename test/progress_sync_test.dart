import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/api/client.dart';
import 'package:isconl/data/db.dart';
import 'package:isconl/data/progress_sync.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'console/test_services.dart' show initSqfliteForTests;

/// BI26122171 (note nhpa5sr40go): module progress from any phone shows on every phone, from one source, offline-safe.
class _Api extends ApiClient {
  _Api() : super(baseUrl: 'http://test', token: 'test');
  final List<Map<String, dynamic>> posts = [];
  bool offline = false;
  String? answer;

  @override
  Future<dynamic> postJson(String path, Map<String, dynamic> body, {bool cold = false, bool queueIfOffline = true}) async {
    if (offline) throw OfflineException();
    posts.add({'path': path, ...body});
    return {'success': true, if (answer != null) 'status': answer};
  }
}

Map<String, dynamic> library(Map<String, String> statuses) => {
      'courses': [
        {
          'ID': 'c1',
          'modulesDone': statuses.values.where((s) => s == 'done').length,
          'lessons': [
            for (final e in statuses.entries) {'file': e.key, 'status': e.value},
          ],
        },
      ],
    };

String statusOf(dynamic learning, String file) =>
    ((learning['courses'][0]['lessons'] as List).firstWhere((l) => l['file'] == file) as Map)['status'] as String;

void main() {
  setUpAll(initSqfliteForTests);

  late Database raw;
  late AppDb db;
  setUp(() async {
    raw = await databaseFactory.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (d, _) => d.execute('''
            CREATE TABLE lesson_progress (
              course TEXT NOT NULL, file TEXT NOT NULL, status TEXT NOT NULL, updated_at INTEGER NOT NULL,
              PRIMARY KEY (course, file))'''),
        ));
    db = AppDb.forTesting(raw);
  });
  tearDown(() => raw.close());

  test('a change made offline waits on the phone and goes up on the next sync, once', () async {
    final api = _Api()..offline = true;
    final sync = ProgressSync(apiOf: () => api, db: db);
    await db.saveLessonStatusLocal(course: 'c1', file: 'a.md', status: 'done');
    expect(await sync.pushAll(), 0);
    expect((await db.waitingLessonStatuses()).length, 1, reason: 'still waiting while offline');
    api.offline = false;
    expect(await sync.pushAll(), 1);
    expect(api.posts.single['status'], 'done');
    expect(await db.waitingLessonStatuses(), isEmpty);
    expect(await sync.pushAll(), 0, reason: 'not sent twice');
  });

  test('a step taken on another phone shows here after the pull', () async {
    final api = _Api();
    await db.saveLessonStatusLocal(course: 'c1', file: 'a.md', status: 'opened');
    await ProgressSync(apiOf: () => api, db: db).pushAll();
    final shown = await db.overlayVaultMirror('learning', library({'a.md': 'done'}), fresh: true);
    expect(statusOf(shown, 'a.md'), 'done');
    expect(await db.lessonStatusLocal(course: 'c1', file: 'a.md'), 'done');
  });

  test('a waiting change is laid over a server that has not heard of it yet', () async {
    await db.saveLessonStatusLocal(course: 'c1', file: 'a.md', status: 'done');
    final shown = await db.overlayVaultMirror('learning', library({'a.md': 'learning'}), fresh: true);
    expect(statusOf(shown, 'a.md'), 'done');
    expect((await db.waitingLessonStatuses()).length, 1);
  });

  test('an undo made on another phone is not pushed back up by this one', () async {
    final api = _Api();
    await db.saveLessonStatusLocal(course: 'c1', file: 'a.md', status: 'done');
    await ProgressSync(apiOf: () => api, db: db).pushAll();
    final shown = await db.overlayVaultMirror('learning', library({'a.md': 'learning'}), fresh: true);
    expect(statusOf(shown, 'a.md'), 'learning');
    expect(await db.waitingLessonStatuses(), isEmpty);
  });

  test('rows from before this are checked against the next pull: sent only where the server is behind', () async {
    await raw.insert('lesson_progress', {'course': 'c1', 'file': 'a.md', 'status': 'done', 'updated_at': 1});
    await raw.insert('lesson_progress', {'course': 'c1', 'file': 'b.md', 'status': 'opened', 'updated_at': 1});
    final api = _Api();
    final sync = ProgressSync(apiOf: () => api, db: db);
    expect(await sync.pushAll(), 0, reason: 'nothing sent before the server has been read');
    final shown = await db.overlayVaultMirror('learning', library({'a.md': 'learning', 'b.md': 'done'}), fresh: true);
    expect(statusOf(shown, 'a.md'), 'done');
    expect(statusOf(shown, 'b.md'), 'done', reason: 'the server is ahead on b');
    expect(await sync.pushAll(), 1);
    expect(api.posts.single['lesson'], 'a.md');
  });

  test('the reader undo goes up as an undo', () async {
    final api = _Api();
    await db.saveLessonStatusLocal(course: 'c1', file: 'a.md', status: 'done');
    await ProgressSync(apiOf: () => api, db: db).pushAll();
    await db.saveLessonStatusLocal(course: 'c1', file: 'a.md', status: 'learning', force: true);
    await ProgressSync(apiOf: () => api, db: db).pushAll();
    expect(api.posts.last['force'], true);
    expect(api.posts.last['status'], 'learning');
  });
}

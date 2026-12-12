import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/api/client.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/data/db.dart';
import 'package:isconl/data/lesson_notes.dart';
import 'package:isconl/data/modules.dart';
import 'package:isconl/data/mutations.dart';
import 'package:isconl/data/outbox.dart';
import 'package:isconl/data/store.dart';
import 'package:isconl/data/sync.dart';
import 'package:isconl/data/vault_mirror.dart';
import 'package:isconl/services/narration.dart';
import 'package:isconl/services/session.dart';
import 'package:isconl/services/sms_ingest.dart';
import 'package:isconl/services/updater.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/ui/shell.dart';
import 'package:isconl/ui/widgets/global_fab.dart';
import 'package:isconl/ui/widgets/nav_bar.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class NavVisApiClient extends ApiClient {
  NavVisApiClient() : super(baseUrl: 'http://test', token: 'test');

  @override
  Future<dynamic> getJson(String path, {bool cold = false, bool stored = true}) async {
    if (path.contains('/api/state')) {
      return {
        'tasks': [
          {'ID': '1', 'TITLE': 'Task 1', 'STATUS': 'today'},
          {'ID': '2', 'TITLE': 'Task 2', 'STATUS': 'today'},
          {'ID': '3', 'TITLE': 'Task 3', 'STATUS': 'done'},
        ],
        'feed': [
          {'ID': 'm1', 'STATUS': 'new', 'TITLE': 'Msg 1', 'RECEIVED': '2026-09-27T08:00:00Z'},
          {'ID': 'm2', 'STATUS': 'new', 'TITLE': 'Msg 2', 'RECEIVED': '2026-09-27T08:05:00Z'},
          {'ID': 'm3', 'STATUS': 'new', 'TITLE': 'Msg 3', 'RECEIVED': '2026-09-27T08:10:00Z'},
          {'ID': 'm4', 'STATUS': 'read', 'TITLE': 'Msg 4', 'RECEIVED': '2026-09-27T08:15:00Z'},
        ],
      };
    }
    if (path.contains('/api/portfolio')) {
      return {
        'items': [
          {'title': 'Resume 2026', 'url': 'https://example.com/resume'},
          {'title': 'CV Tech Lead', 'url': 'https://example.com/cv'},
        ],
      };
    }
    if (path.contains('/api/hub') || path.contains('/api/blocks')) {
      return {
        'blocks': [
          {'id': 'b1', 'title': 'Deep Work'},
          {'id': 'b2', 'title': 'Review'},
          {'id': 'b3', 'title': 'Planning'},
        ],
      };
    }
    if (path.contains('/api/teams')) return {'teams': []};
    if (path.contains('/api/circle')) return {'people': []};
    if (path.contains('/api/jira')) return {'issues': []};
    if (path.contains('/api/buffer')) return {'profile': {}, 'updates': {}};
    return {};
  }

  @override
  Future<dynamic> postJson(String path, Map<String, dynamic> body, {bool cold = false, bool queueIfOffline = true}) async {
    return {'ok': true};
  }
}

class NavVisSessionService extends SessionService {
  NavVisSessionService(this._api);
  final NavVisApiClient _api;
  @override
  ApiClient get api => _api;
}

class NavVisSyncEngine extends SyncEngine {
  NavVisSyncEngine(super.store, super.outbox, super.apiOf);

  @override
  void start() {
    // Avoid running periodic timer in fakeAsync
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<AppServices> buildTestServices() async {
    final rawDb = await databaseFactory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        singleInstance: false,
        version: 4,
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
            CREATE TABLE lesson_notes (
              course TEXT NOT NULL,
              file TEXT NOT NULL,
              text TEXT NOT NULL,
              anchor INTEGER,
              updated_at INTEGER NOT NULL,
              PRIMARY KEY (course, file)
            )''');
          await ensureVaultMirrorTables(db);
        },
      ),
    );

    final db = AppDb.forTesting(rawDb);
    final api = NavVisApiClient();
    final session = NavVisSessionService(api);
    ApiClient apiOf() => session.api;
    final store = Store(db, apiOf);
    final outbox = OutboxService(db, apiOf);
    final sync = NavVisSyncEngine(store, outbox, apiOf);
    sync.online = false;
    final mutations = Mutations(store, outbox, sync, apiOf);
    final modules = ModuleLibrary(db, store, apiOf);
    final narrator = Narrator(apiOf);
    final sms = SmsIngest(apiOf);
    final updater = UpdateService(apiOf);
    final lessonNotes = LessonNotesRepository(apiOf: apiOf, mutations: mutations, db: db);

    return AppServices.forTesting(
      db: db,
      session: session,
      store: store,
      modules: modules,
      narrator: narrator,
      sms: sms,
      outbox: outbox,
      sync: sync,
      mutations: mutations,
      updater: updater,
      lessonNotes: lessonNotes,
    );
  }

  testWidgets(timeout: const Timeout(Duration(seconds: 90)), 'BI26121236: bottom nav and sub-tabs stay on screen in every tab', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final services = (await tester.runAsync(() => buildTestServices()))!;
    await tester.pumpWidget(MaterialApp(
      builder: GlobalFab.wrap,
      home: AppScope(services: services, child: const Shell(initialTab: 0)),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    Future<void> shot(String n) async {
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('_nav_$n.png'));
    }
    void navVisible(String where) {
      final bar = find.byType(PillNavBar);
      expect(bar, findsOneWidget, reason: where);
      final r = tester.getRect(bar);
      expect(r.height, greaterThan(40), reason: '$where: bar height ${r.height}');
      expect(r.bottom, lessThanOrEqualTo(2400 / 2.625 + 0.5), reason: '$where: bar bottom ${r.bottom}');
    }
    navVisible('Command');

    for (final t in ['Inbox', 'Life', 'Work', 'Systems']) {
      await tester.tap(find.bySemanticsLabel(t).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      navVisible(t);
    }
    // Life, QFloat (the note was taken there), with the logo's fan opened then a tab switched: nav, sub-tabs and the
    // space rail all still on screen.
    await tester.tap(find.bySemanticsLabel('Life').first);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('QFloat').first);
    await tester.pump(const Duration(milliseconds: 600));
    navVisible('QFloat');
    await tester.tap(find.byKey(const Key('gfab-logo')));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.bySemanticsLabel('Work').first);
    await tester.pump(const Duration(milliseconds: 600));
    navVisible('Work after the fan');
    expect(GlobalFab.instance.fanOpen.value, isFalse, reason: 'a tab switch folds the fan, so the rail comes back');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });
}

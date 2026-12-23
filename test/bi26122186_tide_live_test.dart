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
import 'package:isconl/ui/views/tide/tide_home.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class TideLiveApiClient extends ApiClient {
  TideLiveApiClient() : super(baseUrl: 'http://test', token: 'test');

  @override
  Future<dynamic> getJson(String path, {bool cold = false, bool stored = true}) async {
    if (path.contains('get_conversation')) {
      return {
        'person': {'id': 'p1', 'first': 'Ada', 'last': 'Lark', 'company': 'Lark Ltd'},
        'deal': {'stage': 'call'},
        'items': [
          {'kind': 'linkedin', 'direction': 'out', 'at': '2026-12-22 09:15', 'summary': 'Hello Ada', 'by_name': 'Sconl'},
          {'kind': 'linkedin', 'direction': 'in', 'at': '2026-12-23 10:20', 'summary': 'Happy to talk'},
        ],
        'calls': [{'id': 'c1', 'at': '2026-12-21 11:00', 'title': 'First call', 'summary': 'Went well'}],
        'drafts': [{'id': 'd1', 'channel': 'linkedin', 'status': 'draft', 'text': 'Shall we say Tuesday?'}],
        'campaigns': [{'name': 'Pilot'}],
      };
    }
    if (path.contains('list_conversations')) {
      return {
        'conversations': [
          {'id': 'p1', 'first': 'Ada', 'last': 'Lark', 'at': '2026-12-23 10:20', 'direction': 'in', 'summary': 'Happy to talk', 'state': 'yours', 'days': 0},
          {'id': 'p2', 'first': 'Ben', 'last': 'Moor', 'at': '2026-12-20 10:20', 'direction': 'out', 'summary': 'Any thoughts?', 'state': 'waiting', 'days': 3},
        ],
        'counts': {'yours': 1, 'draft': 0, 'waiting': 1, 'all': 2},
      };
    }
    if (path.contains('/activity')) {
      return {
        'days': [
          {'day': '2026-12-23', 'summary': {'in': 1}, 'items': [{'t': '10:20', 'type': 'in', 'contact': 'p1', 'name': 'Ada Lark', 'text': 'Happy to talk'}]},
        ],
      };
    }
    if (path.contains('/campaigns')) {
      return {
        'campaigns': [{'id': 'c', 'name': 'Pilot', 'status': 'active', 'goal': 'Ten yeses', 'counts': {'people': 14, 'contacted': 5, 'replied': 1, 'won': 0}}],
      };
    }
    if (path.contains('/warmest')) {
      return {'people': [{'id': 'p1', 'first': 'Ada', 'last': 'Lark', 'score': 82, 'why': ['stage call', 'wrote today']}]};
    }
    return {};
  }

  @override
  Future<dynamic> postJson(String path, Map<String, dynamic> body, {bool cold = false, bool queueIfOffline = true}) async {
    return {'ok': true};
  }
}

class TideLiveSessionService extends SessionService {
  TideLiveSessionService(this._api);
  final TideLiveApiClient _api;
  @override
  ApiClient get api => _api;
}

class TideLiveSyncEngine extends SyncEngine {
  TideLiveSyncEngine(super.store, super.outbox, super.apiOf);

  @override
  void start() {
    // Avoid running periodic timer in fakeAsync
  }
}

/// The stores read a real database, so let real time pass between frames.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump(const Duration(milliseconds: 60));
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
    final api = TideLiveApiClient();
    final session = TideLiveSessionService(api);
    ApiClient apiOf() => session.api;
    final store = Store(db, apiOf);
    final outbox = OutboxService(db, apiOf);
    final sync = TideLiveSyncEngine(store, outbox, apiOf);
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

  Future<void> show(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final services = (await tester.runAsync(() => buildTestServices()))!;
    await tester.pumpWidget(AppScope(services: services, child: MaterialApp(home: Scaffold(body: child))));
    await settle(tester);
  }

  testWidgets('BI26122186: a conversation reads as a chat, with its draft marked as waiting', (tester) async {
    await show(tester, const TideConversation(id: 'p1'));
    expect(find.byKey(const Key('tide-thread')), findsOneWidget);
    expect(find.byKey(const Key('tide-draft-d1')), findsOneWidget);
    expect(find.textContaining('waiting for a yes'), findsOneWidget);
    expect(tester.getCenter(find.text('Hello Ada')).dx, greaterThan(tester.getCenter(find.text('Happy to talk')).dx));
    expect(tester.takeException(), isNull);
  });

  testWidgets('BI26122186: activity shows whose move it is, filters, and turns to days', (tester) async {
    await show(tester, const TideActivity());
    expect(find.text('your move'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('tide-state-waiting')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('tide-state-waiting')));
    await settle(tester);
    expect(find.text('Ada Lark'), findsNothing);
    expect(find.text('3d waiting'), findsOneWidget);
    await tester.tap(find.byKey(const Key('tide-view-days')));
    await settle(tester);
    expect(find.text('1 received'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('BI26122186: campaigns and the warmest people draw', (tester) async {
    await show(tester, const Column(children: [TideWarmest(), Expanded(child: TideCampaigns())]));
    expect(find.text('82'), findsOneWidget);
    expect(find.text('Pilot'), findsOneWidget);
    expect(find.text('replied, 20%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

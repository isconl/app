import 'dart:io' show Directory;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'api/client.dart';
import 'data/progress_sync.dart';
import 'data/analytics.dart';
import 'data/db.dart';
import 'data/lesson_notes.dart';
import 'data/private_notes.dart';
import 'data/modules.dart';
import 'data/mutations.dart';
import 'data/outbox.dart';
import 'data/response_cache.dart';
import 'data/store.dart';
import 'data/tile_layouts.dart';
import 'data/sync.dart';
import 'util/fmt.dart' as fmt;
import 'services/audio_downloads.dart';
import 'services/narration.dart';
import 'services/narration_store.dart';
import 'services/session.dart';
import 'services/sms_ingest.dart';
import 'services/updater.dart';

/// Composition root: one instance of every service, built in main().
class AppServices {
  AppServices._({
    required this.db,
    required this.session,
    required this.store,
    required this.modules,
    required this.narrator,
    required this.sms,
    required this.outbox,
    required this.sync,
    required this.mutations,
    required this.updater,
    required this.lessonNotes,
  });

  @visibleForTesting
  factory AppServices.forTesting({
    required AppDb db,
    required SessionService session,
    required Store store,
    required ModuleLibrary modules,
    required Narrator narrator,
    required SmsIngest sms,
    required OutboxService outbox,
    required SyncEngine sync,
    required Mutations mutations,
    required UpdateService updater,
    required LessonNotesRepository lessonNotes,
  }) =>
      AppServices._(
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

  final AppDb db;
  final SessionService session;
  final Store store;

  /// The local module library. Downloaded modules stay downloaded until their
  /// content changes - see lib/data/modules.dart.
  final ModuleLibrary modules;

  /// Course audio: the device voice by default, the agent's narration on
  /// request. See services/narration.dart.
  final Narrator narrator;

  /// Automatic M-Pesa context from his SMS. See services/sms_ingest.dart.
  final SmsIngest sms;
  final OutboxService outbox;
  final SyncEngine sync;
  final Mutations mutations;
  final UpdateService updater;

  /// Isolated lesson notes storage (Study-on-Canvas contract).
  final LessonNotesRepository lessonNotes;

  ApiClient get api => session.api;

  Future<void>? _warm;

  /// BI26122666: what used to hold the first screen back, done behind it: what waits to be sent, the course library, the
  /// courses and the installed version. Each tells its listeners when it is in. The first sync waits for this.
  Future<void> warm() => _warm ??= () async {
        for (final step in <Future<void> Function()>[
          outbox.refreshCount,
          lessonNotes.refreshWaiting,
          updater.loadInstalled,
          store.learning.hydrate,
          modules.load,
        ]) {
          try {
            await step();
          } catch (_) {
            // One unreadable store must not keep the others, or the sync, waiting.
          }
        }
      }();

  static Future<AppServices> boot() async {
    final session = SessionService();
    final (db, _) = await (AppDb.open(), session.load()).wait;
    ApiClient apiOf() => session.api;
    final store = Store(db, apiOf);
    final outbox = OutboxService(db, apiOf);
    final sync = SyncEngine(store, outbox, apiOf);
    // Every GET answer is kept on the phone and served when the server cannot be reached; the shell's
    // offline strip listens to sync, which re-announces the client's reachability.
    session.api
      ..cache = DbResponseCache(db)
      ..onReachabilityChanged = sync.reachabilityChanged
      // BI26112928: a write made offline anywhere in the app waits in the outbox and goes out on reconnect.
      ..offlineQueue = (path, body) => outbox.enqueue(path: path, body: body, label: offlineLabel(path), view: 'offline');
    final mutations = Mutations(store, outbox, sync, apiOf, db);
    final modules = ModuleLibrary(db, store, apiOf);
    // Narration kept on the phone for offline listening (BI26101397). Not on the web build.
    AudioDownloads? downloads;
    if (!kIsWeb) {
      try {
        final docs = await getApplicationDocumentsDirectory();
        downloads = AudioDownloads(
          root: Directory('${docs.path}/narration'),
          apiProvider: apiOf,
          isOnWifi: () async {
            final r = await Connectivity().checkConnectivity();
            return r.contains(ConnectivityResult.wifi) || r.contains(ConnectivityResult.ethernet);
          },
        );
      } catch (_) {
        // No storage: narration still streams and the device voice still reads.
      }
    }
    final narrator = Narrator(apiOf, store: DbNarrationStore(db), downloads: downloads);
    final sms = SmsIngest(apiOf);
    final updater = UpdateService(apiOf);
    final lessonNotes = LessonNotesRepository(apiOf: apiOf, mutations: mutations, db: db);
    // BI26122540: the padlocked notes travel on their own, before the module notes that only carry their stubs.
    final privateNotes = PrivateNotes.instance = PrivateNotes(apiOf: apiOf, db: db);
    sync.pushers.add(privateNotes.sync);
    sync.pushers.add(lessonNotes.pushAll);
    // BI26122171: module progress made on this phone goes up on every sync until the server confirms it.
    sync.pushers.add(ProgressSync(apiOf: apiOf, db: db).pushAll);
    // BI26121220: after every full pull, refresh the course library (new modules from any phone) and bring the
    // other phones' activity over, so a second phone matches the first without a fresh install.
    sync.afterPull.add(() => modules.check());
    // BI26121332: every dossier on file comes down with the pull, so each one reads offline.
    sync.afterPull.add(() async {
      for (final p in fmt.lm(fmt.m(store.circle.value)['people'])) {
        if (!fmt.b(p['hasDia'])) continue;
        final id = fmt.s(p['ID']);
        if (id.isEmpty) continue;
        try {
          await store.detail('dia', id, '/api/circle/dia?id=$id').refresh();
        } catch (_) {}
      }
    });
    sync.afterPull.add(() async {
      await Analytics.instance.sync(
        get: (p) => session.api.getJson(p, stored: false),
        post: (p, b) => session.api.postJson(p, b, queueIfOffline: false),
      );
    });
    // Only what the first screen is drawn from is waited for; the rest is [warm]'s, once that screen is up.
    await TileLayouts.instance.attach(db: db, remote: store.tileLayouts, apiOf: apiOf); // BI26122411
    return AppServices._(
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
}

class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.services, required super.child});

  final AppServices services;

  static AppServices? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()?.services;

  static AppServices of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<AppScope>()!
      .services;

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      services != oldWidget.services;
}


/// BI26112928: a readable outbox line for a write queued offline, from its path (`/api/slate/rows/sconl/BI1/claim`
/// becomes `slate: claim BI1`).
String offlineLabel(String path) {
  final parts = path.split('?').first.split('/').where((p) => p.isNotEmpty && p != 'api').toList();
  if (parts.isEmpty) return 'Saved offline';
  final service = parts.first;
  final rest = parts.skip(1).where((p) => p != 'rows').toList();
  final action = rest.isEmpty ? 'update' : rest.last;
  final target = rest.length > 1 ? ' ${Uri.decodeComponent(rest[rest.length - 2])}' : '';
  return '$service: $action$target';
}

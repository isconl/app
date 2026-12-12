// BI26121107: a new phone gets Sconl's own data back from hold, and the first-run restore pulls every step.
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/data/db.dart';
import 'package:isconl/data/hold_data.dart';
import 'package:isconl/data/portable_backup.dart';
import 'package:isconl/services/restore.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<AppDb> _db() async {
  final raw = await databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(
      singleInstance: false,
      version: 1,
      onCreate: (db, _) async {
        await db.execute('CREATE TABLE snapshots (key TEXT PRIMARY KEY, json TEXT NOT NULL, fetched_at INTEGER NOT NULL)');
        await db.execute('CREATE TABLE chat (id INTEGER PRIMARY KEY AUTOINCREMENT, role TEXT NOT NULL, text TEXT NOT NULL, meta TEXT, ts INTEGER NOT NULL)');
        await db.execute(
            'CREATE TABLE lesson_resume (course TEXT NOT NULL, file TEXT NOT NULL, scroll_pct INTEGER NOT NULL, fraction REAL, updated_at INTEGER NOT NULL, PRIMARY KEY (course, file))');
        await db.execute(
            'CREATE TABLE lesson_progress (course TEXT NOT NULL, file TEXT NOT NULL, status TEXT NOT NULL, updated_at INTEGER NOT NULL, PRIMARY KEY (course, file))');
      },
    ),
  );
  return AppDb.forTesting(raw);
}

void main() {
  setUpAll(sqfliteFfiInit);

  test('collect carries only portable keys and tables, never device or secret state', () async {
    final db = await _db();
    await db.putSnapshot('console.playlists', [
      {'name': 'Focus'}
    ]);
    await db.putSnapshot('analytics.device', 'phone-a');
    await db.putSnapshot('isconl.sms.highwater', 99);
    await db.putSnapshot('habit.wake5', {'on': true});
    await db.raw.insert('chat', {'role': 'user', 'text': 'hi', 'ts': 1});
    final b = await PortableBackup(db, FakeHoldApi()).collect(device: 'phone-a');
    final kv = b['kv'] as Map;
    expect(kv.keys, containsAll(['console.playlists', 'habit.wake5']));
    expect(kv.containsKey('analytics.device'), isFalse);
    expect(kv.containsKey('isconl.sms.highwater'), isFalse);
    expect((b['tables'] as Map)['chat'], hasLength(1));
    expect(((b['tables'] as Map)['chat'] as List).first.containsKey('id'), isFalse);
  });

  test('upload then latest then apply restores onto a fresh phone without overwriting', () async {
    final hold = FakeHoldApi();
    final oldPhone = await _db();
    await oldPhone.putSnapshot('worldclock.pins', ['Dubai']);
    await oldPhone.raw.insert('lesson_resume', {'course': 'c', 'file': 'm1', 'scroll_pct': 40, 'updated_at': 200});
    await oldPhone.raw.insert('lesson_progress', {'course': 'c', 'file': 'm1', 'status': 'done', 'updated_at': 200});
    final path = await PortableBackup(oldPhone, hold, clock: () => DateTime.utc(2026, 12, 11, 20)).upload(device: 'phone-a');
    expect(path, startsWith('$kBackupFolder/backup-20261211T200000'));

    final newPhone = await _db();
    await newPhone.raw.insert('lesson_resume', {'course': 'c', 'file': 'm1', 'scroll_pct': 10, 'updated_at': 100});
    await newPhone.putSnapshot('worldclock.pins', ['Nairobi']);
    final pb = PortableBackup(newPhone, hold);
    final got = await pb.latest();
    expect(got, isNotNull);
    final s = await pb.apply(got!.$2);
    // The newer resume replaces the older one; the progress row is added; a key already set stays.
    expect(s.rows, 2);
    expect(s.keys, 0);
    expect((await newPhone.raw.query('lesson_resume')).single['scroll_pct'], 40);
    expect((await newPhone.getSnapshot('worldclock.pins'))!.$1, ['Nairobi']);
    // Applying again changes nothing.
    expect((await pb.apply(got.$2)).empty, isTrue);
  });

  test('first run on a fresh install runs every step, merges the backup and marks itself done', () async {
    final hold = FakeHoldApi();
    final oldPhone = await _db();
    await oldPhone.putSnapshot('notify.prefs', {'clock': false});
    await PortableBackup(oldPhone, hold).upload();

    final db = await _db();
    final ran = <String>[];
    final r = RestoreService(
      db: db,
      backup: PortableBackup(db, hold),
      steps: () => [
        (label: 'a', run: () async {
          ran.add('a');
          return true;
        }),
        (label: 'b', run: () async => false),
      ],
    );
    expect(await r.isFreshInstall(), isTrue);
    final said = <String>[];
    await r.maybeFirstRun(say: said.add);
    expect(ran, ['a']);
    expect(r.done, r.total);
    expect((await db.getSnapshot('notify.prefs'))!.$1, {'clock': false});
    expect(await db.getSnapshot(RestoreService.doneKey), isNotNull);
    expect(said.first, contains('New phone'));
    // A second start does not restore again.
    ran.clear();
    await r.maybeFirstRun();
    expect(ran, isEmpty);
  });

  test('a phone that already has data is not restored over, only backed up', () async {
    final hold = FakeHoldApi();
    final db = await _db();
    await db.raw.insert('chat', {'role': 'user', 'text': 'x', 'ts': 5});
    var ran = 0;
    final r = RestoreService(
      db: db,
      backup: PortableBackup(db, hold),
      steps: () => [(label: 'a', run: () async => ++ran > 0)],
    );
    await r.maybeFirstRun();
    await pumpEventQueue(times: 100);
    expect(ran, 0);
    expect(await db.getSnapshot(RestoreService.doneKey), isNotNull);
    expect((await hold.list(kBackupFolder)).items, isNotEmpty);
  });
}

// BI26122540: a padlock on notes. Every note here is invented. What is checked: the words of a locked note are in no text the
// app stores or sends as a module note, no list, no search, no analytics, no day handed to the AI service; a refused
// fingerprint shows nothing; leaving the app shuts the page.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/api/client.dart';
import 'package:isconl/data/lesson_notes.dart';
import 'package:isconl/data/mutations.dart' show MutationResult;
import 'package:isconl/data/note_entries.dart';
import 'package:isconl/data/private_notes.dart';
import 'package:isconl/ui/views/ai_service_view.dart' show notesOfDay;
import 'package:isconl/ui/widgets/compass_week.dart' show notesDigest;
import 'package:isconl/ui/widgets/note_card.dart';
import 'package:isconl/ui/widgets/notes_analytics.dart' show notePointsOf;

const words = 'The blue teapot is hidden in the shed';

class _FakeNotes implements LessonNotesRepository {
  String text = '';
  final seen = <String>[];
  @override
  Future<LessonNote?> getLocalNote({required String course, required String file}) async =>
      text.isEmpty ? null : LessonNote(course: course, file: file, text: text);
  @override
  Future<LessonNote?> getNote({required String course, required String file}) => getLocalNote(course: course, file: file);
  @override
  Future<void> saveDraft({required String course, required String file, required String text, int? anchor, String? title}) async => seen.add(this.text = text);
  @override
  Future<MutationResult> saveNote({required String course, required String file, required String text, int? anchor, String? title}) async {
    seen.add(this.text = text);
    return MutationResult.sent();
  }

  @override
  Future<MutationResult> pushOne({required String course, required String file}) async => MutationResult.sent();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Mem implements SecretStore {
  final m = <String, String>{};
  bool broken = false;
  @override
  Future<String?> read(String key) async => m[key];
  @override
  Future<void> write(String key, String value) async => broken ? throw StateError('no keystore') : m[key] = value;
  @override
  Future<void> delete(String key) async => m.remove(key);
}

/// hub's private notes, offline until told otherwise.
class _Api implements ApiClient {
  bool online = false;
  final held = <String, Map<String, dynamic>>{};
  @override
  Future<dynamic> getJson(String path, {bool cold = false, bool stored = true}) async {
    if (!online) throw OfflineException('no network');
    expect(stored, isFalse, reason: 'a private answer is never kept in the answer cache');
    final id = Uri.parse(path).queryParameters['id'];
    return id == null ? {'notes': [for (final n in held.values) {'id': n['id'], 'at': n['at']}]} : held[id];
  }

  @override
  Future<dynamic> postJson(String path, Map<String, dynamic> body, {bool cold = false, bool queueIfOffline = true}) async {
    expect(queueIfOffline, isFalse, reason: 'private words never sit in the outbox');
    if (!online) throw OfflineException('no network');
    held[body['id'] as String] = jsonDecode(jsonEncode(body)) as Map<String, dynamic>;
    return {'ok': true, 'id': body['id'], 'at': body['at']};
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  final clock = DateTime.utc(2026, 12, 1, 18, 30);
  late _FakeNotes repo;
  late _Mem mem;
  late _Api api;
  late PrivateNotes private;
  // Made inside each test: a future born outside a widget test's clock never comes back in it.
  late PrivateNotes Function() make;
  var answer = UnlockResult.ok;
  var asked = 0;
  final hidden = <bool>[];

  setUp(() {
    repo = _FakeNotes();
    mem = _Mem();
    api = _Api();
    answer = UnlockResult.ok;
    asked = 0;
    hidden.clear();
    make = () => PrivateNotes(apiOf: () => api, store: mem, unlock: () async {
      asked++;
      return answer;
    }, hideScreen: (on) async => hidden.add(on));
  });

  Future<void> open(WidgetTester t, {String? id}) async {
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(MaterialApp(home: Material(child: NoteCard(key: UniqueKey(), course: 'c', file: 'm.md', title: 'Module 9', anchor: 2, quote: 'shed door', entryId: id, repository: repo, privateNotes: private, now: () => clock))));
    await t.pumpAndSettle();
  }

  final field = find.byKey(const Key('note-field'));
  bool leaked() => repo.seen.any((s) => s.contains('teapot') || s.contains('shed'));

  Future<void> writeLocked(WidgetTester t) async {
    private = make();
    await open(t);
    await t.tap(find.byKey(const Key('note-lock')));
    await t.pump();
    await t.enterText(field, words);
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byKey(const Key('note-save')));
    await t.pumpAndSettle();
  }

  test('a locked entry is written as its stub, whatever it holds, and reads back locked', () {
    final e = NoteEntry(id: 'n1', text: words, quote: 'shed door', where: 'Garden', lat: 1, lon: 2, attachments: const ['notes/a.jpg'], tags: const ['ideas'], anchor: 3, created: clock, locked: true);
    final s = serializeNoteEntries([e]);
    expect(s, '<!-- note id=n1 anchor=3 created=2026-12-01T18:30:00Z locked=1 -->\n[private note]');
    final back = parseNoteEntries(s).single;
    expect((back.locked, back.text, back.anchor), (true, privateNoteStub, 3));
    expect(readableNoteText(s), isNot(contains('teapot')));
    expect(serializeNoteEntries([NoteEntry(id: 'n2', text: 'open', created: clock, released: true)]), contains(' locked=0 -->'));
  });

  testWidgets('the padlock comes first on the tag row; a note written with it on leaves no words in the module note', (t) async {
    private = make();
    await open(t);
    expect(t.getCenter(find.byKey(const Key('note-lock'))).dx, lessThan(t.getCenter(find.byKey(const Key('note-tag-slate'))).dx));
    expect(find.byIcon(Icons.lock_open_rounded), findsOneWidget, reason: 'off by default');
    await writeLocked(t);
    expect(repo.seen, isNotEmpty);
    expect(leaked(), isFalse);
    expect(parseNoteEntries(repo.text).single.locked, isTrue);
    expect(mem.m.values.any((v) => v.contains('teapot')), isTrue, reason: 'kept, in the keystore-backed store');
    expect(hidden.first, isTrue);
    await t.pumpWidget(const SizedBox());
    expect(hidden.last, isFalse);
  });

  testWidgets('a refused fingerprint shows only the padlock; an accepted one shows the words; leaving the app shuts it', (t) async {
    await writeLocked(t);
    final id = parseNoteEntries(repo.text).single.id;
    answer = UnlockResult.refused;
    await open(t, id: id);
    expect(asked, 1);
    expect(find.byKey(const Key('note-shut')), findsOneWidget);
    expect(find.textContaining('teapot'), findsNothing);
    expect(field, findsNothing);
    answer = UnlockResult.ok;
    await t.tap(find.byKey(const Key('note-open-private')));
    await t.pumpAndSettle();
    expect(find.textContaining('teapot'), findsOneWidget);
    await t.enterText(field, '$words, second shelf');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('note-shut')), findsOneWidget);
    expect(find.textContaining('teapot'), findsNothing);
    expect((await private.open(id))!.text, contains('second shelf'), reason: 'what he typed was kept first');
    expect(leaked(), isFalse);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a saved note can be locked later and unlocked again, words, tags and files intact', (t) async {
    private = make();
    repo.text = serializeNoteEntries([NoteEntry(id: 'n1', text: words, anchor: 2, quote: 'shed door', created: clock, tags: const ['ideas'])]);
    await open(t, id: 'n1');
    await t.tap(find.byKey(const Key('note-lock')));
    await t.pumpAndSettle();
    expect(leaked(), isFalse);
    expect(find.textContaining('teapot'), findsOneWidget, reason: 'he is still in it');
    await t.tap(find.byKey(const Key('note-lock')));
    await t.pumpAndSettle();
    final e = parseNoteEntries(repo.text).single;
    expect((e.text, e.quote, e.tags.single, e.released), (words, 'shed door', 'ideas', true));
    expect(mem.m.keys.where((k) => k == 'pnote.n1'), isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('if the phone cannot keep the private copy, the note it came from is not written over', (t) async {
    private = make();
    final before = repo.text = serializeNoteEntries([NoteEntry(id: 'n1', text: words, anchor: 2, created: clock)]);
    await open(t, id: 'n1');
    mem.broken = true;
    await t.tap(find.byKey(const Key('note-lock')));
    await t.pumpAndSettle();
    expect(repo.text, before);
    expect(find.textContaining('could not keep'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pumpAndSettle();
    expect(repo.text, before);
  });

  test('no list of notes for the AI service, the plan or the analytics carries a locked note', () {
    final text = serializeNoteEntries([
      NoteEntry(id: 'n1', text: words, created: clock, locked: true),
      NoteEntry(id: 'n2', text: 'Buy string', created: clock),
    ]);
    final note = LessonNote(course: 'c', file: 'm.md', text: text, updatedAt: clock);
    expect(notesOfDay([note], clock.toLocal()).map((n) => n['id']), ['n2']);
    expect(notesDigest([text]).pending.map((e) => e.id), ['n2']);
    final p = notePointsOf([note]).firstWhere((p) => p.id == 'n1');
    expect((p.words, p.preview), (0, 'Private note'));
  });

  test('written offline, a private note waits here, then goes to the private store alone; a newer one comes back', () async {
    private = make();
    await private.save(PrivateNote(id: 'n1', at: 10, text: words));
    expect(await private.pushAll(), 0);
    api.online = true;
    expect(await private.sync(), 1);
    expect(api.held['n1']!['text'], words);
    expect(await private.sync(), 0, reason: 'sent once');
    api.held['n1'] = {...api.held['n1']!, 'at': 20, 'text': 'changed on another phone'};
    await private.sync();
    expect((await private.open('n1'))!.text, 'changed on another phone');
  });
}

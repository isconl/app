// BI26120902 and BI26120903 (Sconl's notes of 9 Dec 2026): a note card opened from the Hub starts the day fresh,
// earlier days stay under All notes; a module ends on the notes taken in it; a module's shown number is its own.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/data/lesson_notes.dart';
import 'package:isconl/data/mutations.dart' show MutationResult;
import 'package:isconl/ui/note_spot.dart';
import 'package:isconl/features/spark/data/module_order.dart' show moduleNumberOf;
import 'package:isconl/features/spark/widgets/module_notes_section.dart';
import 'package:isconl/ui/widgets/note_card.dart';

class _FakeNotes extends ChangeNotifier implements LessonNotesRepository {
  _FakeNotes(this.text);
  String text;

  @override
  Future<LessonNote?> getNote({required String course, required String file}) async =>
      text.isEmpty ? null : LessonNote(course: course, file: file, text: text);

  @override
  Future<void> saveDraft({required String course, required String file, required String text, int? anchor, String? title}) async =>
      this.text = text;

  @override
  Future<MutationResult> saveNote({required String course, required String file, required String text, int? anchor, String? title}) async {
    this.text = text;
    return MutationResult.sent();
  }

  @override
  Future<MutationResult> pushOne({required String course, required String file}) async => MutationResult.sent();

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Widget _host(Widget child) => MaterialApp(
      home: MediaQuery(data: const MediaQueryData(size: Size(400, 800)), child: Material(child: child)),
    );

const _hub = '<!-- note id=old1 created=2026-12-06T15:55:56Z where="Hub" -->\nan old idea from Saturday\n\n'
    '<!-- note id=new1 created=2026-12-09T09:47:44Z where="Hub" -->\ntoday\'s first note';

void main() {
  testWidgets('a Hub note card shows only today\'s pages; an earlier one opens when asked for', (t) async {
    final clock = DateTime(2026, 12, 9, 14);
    final repo = _FakeNotes(_hub);
    await t.pumpWidget(_host(NoteCard(spot: const NoteSpot(space: 'Hub'), repository: repo, now: () => clock)));
    await t.pumpAndSettle();
    expect(find.text("today's first note"), findsOneWidget);
    expect(find.textContaining('an old idea'), findsNothing);
    expect(find.byKey(const Key('note-page')), findsNothing, reason: 'one page today, so no pager');

    await t.pumpWidget(_host(NoteCard(spot: const NoteSpot(space: 'Hub'), repository: repo, now: () => clock, entryId: 'old1', key: UniqueKey())));
    await t.pumpAndSettle();
    expect(find.text('an old idea from Saturday'), findsOneWidget);
  });

  testWidgets('the next day the Hub card opens on a fresh page', (t) async {
    final repo = _FakeNotes(_hub);
    await t.pumpWidget(_host(NoteCard(spot: const NoteSpot(space: 'Hub'), repository: repo, now: () => DateTime(2026, 12, 10, 8))));
    await t.pumpAndSettle();
    expect(find.textContaining("today's first note"), findsNothing);
    expect(find.textContaining('an old idea'), findsNothing);
  });

  testWidgets('a module ends on its own notes, with paragraph and quote', (t) async {
    final repo = _FakeNotes('<!-- note id=a1 anchor=2 created=2026-12-09T10:06:00Z quote="Friendly Warning" distilled=acted -->\nwrite the script\n\n'
        '<!-- note id=a2 created=2026-12-09T10:10:00Z -->\nabout the whole module');
    await t.pumpWidget(_host(SingleChildScrollView(
        child: ModuleNotesSection(course: 'sconl-real-talk', file: 'x_module_07_hand_over_v5_0_0.md', repository: repo))));
    await t.pumpAndSettle();
    expect(find.text('YOUR NOTES ON THIS MODULE · 2'), findsOneWidget);
    expect(find.text('write the script'), findsOneWidget);
    expect(find.textContaining('Paragraph 03'), findsOneWidget);
    expect(find.textContaining('Whole module'), findsOneWidget);
    // BI26121001: a distilled/pending chip on each note, and every note collapsed to one line until opened.
    expect(find.text('Distilled · acted'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('"Friendly Warning"'), findsNothing);
    expect(t.widget<Text>(find.byKey(const Key('module-note-text-a1'))).maxLines, 1);
    await t.tap(find.byKey(const Key('module-note-toggle-a1')));
    await t.pumpAndSettle();
    expect(find.text('"Friendly Warning"'), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('module-note-text-a1'))).maxLines, isNull);
  });

  testWidgets('a module with no notes says so', (t) async {
    await t.pumpWidget(_host(SingleChildScrollView(child: ModuleNotesSection(course: 'c', file: 'm.md', repository: _FakeNotes('')))));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('module-notes-empty')), findsOneWidget);
  });

  test('a module\'s number is the one in its file name', () {
    expect(moduleNumberOf('20261206_identity_self_sconl_real_talk_module_07_hand_over_v5_0_0.md'), 7);
    expect(moduleNumberOf('20261201_identity_self_sconl_real_talk_module_00_tired_is_allowed_v5_0_0.md'), 0);
    expect(moduleNumberOf('notes.md'), isNull);
  });
}

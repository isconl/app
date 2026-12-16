// BI26112301: the note card floats above the keyboard with its actions in sight, keeps two paragraphs' notes apart,
// and stamps each entry with its time.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/data/lesson_notes.dart';
import 'package:isconl/data/mutations.dart' show MutationResult;
import 'package:isconl/data/note_entries.dart';
import 'package:isconl/ui/widgets/note_card.dart';

class _FakeNotes implements LessonNotesRepository {
  String text = '';
  int sends = 0;

  @override
  Future<LessonNote?> getNote({required String course, required String file}) async =>
      text.isEmpty ? null : LessonNote(course: course, file: file, text: text);

  @override
  Future<void> saveDraft({required String course, required String file, required String text, int? anchor, String? title}) async =>
      this.text = text;

  @override
  Future<MutationResult> saveNote({required String course, required String file, required String text, int? anchor, String? title}) async {
    this.text = text;
    sends++;
    return MutationResult.sent();
  }

  @override
  Future<MutationResult> pushOne({required String course, required String file}) async => MutationResult.sent();

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Widget _host(Widget child, {double keyboard = 0}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: const Size(400, 800), viewInsets: EdgeInsets.only(bottom: keyboard)),
        child: Material(child: child),
      ),
    );

void main() {
  final clock = DateTime.utc(2026, 11, 26, 18, 30);

  testWidgets('with the keyboard up the card sits just above it; Add, All notes and Save & close share the bottom row, sync stays on top', (t) async {
    t.view.physicalSize = const Size(400, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final repo = _FakeNotes();
    await t.pumpWidget(_host(NoteCard(course: 'c', file: 'm.md', title: 'Module 9', anchor: 2, quote: 'The base', repository: repo, now: () => clock), keyboard: 300));
    await t.pumpAndSettle();
    final card = t.getRect(find.byKey(const Key('note-card')));
    expect(card.bottom, lessThanOrEqualTo(800 - 300));
    expect(card.bottom, greaterThan(800 - 300 - 40), reason: 'the lower edge rides just above the keyboard');
    final ys = ['note-save', 'note-new', 'note-all'].map((k) => t.getCenter(find.byKey(Key(k))).dy).toSet();
    expect(ys.length, 1, reason: 'the three actions share one row (BI26112940)');
    final field = t.getRect(find.byKey(const Key('note-field')));
    expect(ys.single, greaterThan(field.bottom), reason: 'the actions sit below the text, within thumb reach');
    expect(t.getCenter(find.byKey(const Key('note-sync'))).dy, lessThan(field.top), reason: 'only the sync status stays on top');
    expect(t.getCenter(find.byKey(const Key('note-new'))).dx, lessThan(t.getCenter(find.byKey(const Key('note-save'))).dx),
        reason: 'Add on the left, Save & close on the right');
    // BI26121215: Save & close is a squircle check now, Add a plus.
    expect(find.byTooltip('Save and close'), findsOneWidget);
    expect(find.byIcon(Icons.add_rounded), findsOneWidget);
  });

  testWidgets('two paragraphs keep separate notes, each entry timed', (t) async {
    final repo = _FakeNotes();
    await t.pumpWidget(_host(NoteCard(course: 'c', file: 'm.md', anchor: 1, quote: 'first para', repository: repo, now: () => clock)));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('note-field')), 'note on one');
    await t.tap(find.byKey(const Key('note-save')));
    await t.pumpAndSettle();
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(_host(NoteCard(course: 'c', file: 'm.md', anchor: 4, quote: 'fourth para', repository: repo, now: () => clock)));
    await t.pumpAndSettle();
    expect(find.text('note on one'), findsNothing, reason: 'paragraph 5 starts empty');
    await t.enterText(find.byKey(const Key('note-field')), 'note on four');
    await t.tap(find.byKey(const Key('note-save')));
    await t.pumpAndSettle();
    final es = parseNoteEntries(repo.text);
    expect(es.map((e) => (e.anchor, e.text)), [(1, 'note on one'), (4, 'note on four')]);
    expect(es.every((e) => e.created == clock), isTrue);
    await t.pumpWidget(const SizedBox());
  });

  // 5 Dec 2026 (Sconl: "when I tap the add button ... it should open a fresh page"): Add turns to a blank page; the
  // earlier one is a page back, and the stamp line carries the date, time and paragraph.
  testWidgets('Add opens a fresh page; the earlier note is one page back', (t) async {
    final repo = _FakeNotes()
      ..text = serializeNoteEntries([NoteEntry(id: 'a', text: 'earlier thought', anchor: 1, created: clock)]);
    await t.pumpWidget(_host(NoteCard(course: 'c', file: 'm.md', title: 'Module 00: Layers by permanence', anchor: 1, repository: repo, now: () => clock)));
    await t.pumpAndSettle();
    expect(find.text('iSpark: Layers By Permanence'), findsOneWidget);
    expect(find.textContaining('Paragraph 02'), findsOneWidget);
    await t.tap(find.byKey(const Key('note-new')));
    await t.pumpAndSettle();
    expect(find.text('earlier thought'), findsNothing, reason: 'a fresh page, not another box under the last one');
    final field = t.widget<TextField>(find.byKey(const Key('note-field')));
    expect(field.focusNode!.hasFocus, isTrue, reason: 'BI26121215: Add opens the page with the keyboard up');
    expect(t.getCenter(find.byKey(const Key('note-page'))).dy, closeTo(t.getCenter(find.byKey(const Key('note-heading'))).dy, 12),
        reason: 'BI26121602: the page chevrons sit beside the heading');
    await t.enterText(find.byKey(const Key('note-field')), 'later thought');
    await t.pump(const Duration(seconds: 1));
    expect(find.text('2 words'), findsOneWidget);
    await t.tap(find.byKey(const Key('note-prev')));
    await t.pumpAndSettle();
    expect(find.text('earlier thought'), findsOneWidget);
    await t.tap(find.byKey(const Key('note-save')));
    await t.pumpAndSettle();
    expect(parseNoteEntries(repo.text).map((e) => e.text), ['earlier thought', 'later thought']);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the formatting row wraps the selection in markdown', (t) async {
    final repo = _FakeNotes();
    await t.pumpWidget(_host(NoteCard(course: 'c', file: 'm.md', anchor: 0, repository: repo, now: () => clock)));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('note-field')), 'key point');
    final field = t.widget<TextField>(find.byKey(const Key('note-field')));
    field.controller!.selection = const TextSelection(baseOffset: 0, extentOffset: 9);
    await t.tap(find.byKey(const Key('note-tool-bold')));
    await t.pump();
    expect(field.controller!.text, '**key point**');
    await t.tap(find.byKey(const Key('note-tool-bullets')));
    await t.pump();
    expect(field.controller!.text, '- **key point**');
    await t.pumpWidget(const SizedBox());
  });

  // BI26121405 (Sconl, 14 Dec 2026): the card opens on the phone's copy at once, and Save and close never waits.
  testWidgets('BI26121405: opens on the phone copy without waiting on the server; save and close does not wait for the send', (t) async {
    final repo = _SlowNotes()..text = serializeNoteEntries([NoteEntry(id: 'a', text: 'kept on the phone', anchor: 1, created: clock)]);
    await t.pumpWidget(_host(NoteCard(course: 'c', file: 'm.md', anchor: 1, repository: repo, now: () => clock)));
    await t.pump();
    await t.pump();
    expect(find.text('kept on the phone'), findsOneWidget, reason: 'shown before the slow server answer');
    final field = t.widget<TextField>(find.byKey(const Key('note-field')));
    expect(field.focusNode!.hasFocus, isTrue);
    await t.enterText(find.byKey(const Key('note-field')), 'kept on the phone, and more');
    await t.tap(find.byKey(const Key('note-save')));
    await t.pump();
    expect(repo.saves, 1, reason: 'the save started on the tap');
    await t.pump(const Duration(seconds: 5));
    await t.pumpWidget(const SizedBox());
  });
}

class _SlowNotes extends _FakeNotes {
  int saves = 0;

  @override
  Future<LessonNote?> getLocalNote({required String course, required String file}) async =>
      text.isEmpty ? null : LessonNote(course: course, file: file, text: text);

  @override
  Future<LessonNote?> getNote({required String course, required String file}) async {
    await Future<void>.delayed(const Duration(seconds: 3));
    return super.getNote(course: course, file: file);
  }

  @override
  Future<MutationResult> saveNote({required String course, required String file, required String text, int? anchor, String? title}) {
    saves++;
    this.text = text;
    return Future<MutationResult>.delayed(const Duration(seconds: 2), MutationResult.sent);
  }
}

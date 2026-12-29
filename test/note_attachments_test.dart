import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/data/note_entries.dart';
import 'package:isconl/services/note_attachments.dart';

void main() {
  test('a page keeps its attachments through the marker', () {
    final e = NoteEntry(id: 'n1', text: 'Photo', created: DateTime.utc(2026, 12, 15, 11),
        attachments: const ['notes/attachments/2026/12/abc_photo_1.jpg', 'notes/attachments/2026/12/abd_brief.pdf']);
    final back = parseNoteEntries(serializeNoteEntries([e])).single;
    expect(back.attachments, e.attachments);
    expect(back.text, 'Photo');
  });

  test('hold paths sort by month and keep a safe name', () {
    expect(NoteAttachments.holdPathFor(DateTime(2026, 12, 15), 'x1', 'My scan (1).PDF'), 'notes/attachments/2026/12/x1_My_scan_1_.PDF');
    expect(NoteAttachments.isImage('a/b/x_photo.JPG'), isTrue);
    expect(NoteAttachments.isImage('a/b/x_brief.pdf'), isFalse);
  });
}

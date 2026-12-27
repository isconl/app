import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/data/note_entries.dart';
import 'package:isconl/ui/views/inbox_threads.dart';
import 'package:isconl/ui/widgets/gap_column.dart';
import 'package:isconl/features/spark/data/study_search.dart';

// BI26122351, BI26122359, BI26122363 (Sconl, 23 Dec 2026).
void main() {
  test('note tags travel on the marker and come back', () {
    final e = NoteEntry(id: 'n1', text: 'hello', tags: const ['slate', 'ideas']);
    final back = parseNoteEntries(serializeNoteEntries([e, const NoteEntry(id: 'n2', text: 'two')]));
    expect(back.first.tags, ['slate', 'ideas']);
    expect(back.last.tags, isEmpty);
  });

  test('a bubble names the other person without their address', () {
    expect(senderName({'SENDER': 'Salome <s@x.com>'}), 'Salome');
    expect(senderName({'SENDER': '', 'PERSON': 'Joel'}), 'Joel');
    expect(senderName(const {}), 'Them');
  });

  testWidgets('GapColumn puts one even gap between showing cards and none around hidden ones', (t) async {
    await t.pumpWidget(const Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 300,
          child: GapColumn(gap: 12, children: [
            SizedBox(key: Key('a'), height: 40),
            SizedBox.shrink(),
            SizedBox(key: Key('b'), height: 40),
            SizedBox.shrink(),
          ]),
        ),
      ),
    ));
    expect(t.getTopLeft(find.byKey(const Key('b'))).dy, 52);
    expect(t.getSize(find.byType(GapColumn)).height, 92);
  });

  test('a kept word answers a bare jargon marker offline', () {
    glossaryFallback = (term) => term.toLowerCase() == 'liquidity' ? GlossTerm('liquidity', 'cash on hand') : null;
    addTearDown(() => glossaryFallback = null);
    expect(glossaryLookup('liquidity', docs: null)?.definition, 'cash on hand');
  });
}

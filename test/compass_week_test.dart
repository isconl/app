// BI26121005: the week's three are tied to the ISO week, and Friday turns planning into checking.
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/widgets/compass_week.dart';

void main() {
  test('ISO week keys, including the year edges', () {
    expect(isoWeekKey(DateTime(2026, 12, 10)), '2026-W50');
    expect(isoWeekKey(DateTime(2027, 1, 1)), '2026-W53');
    expect(isoWeekKey(DateTime(2025, 12, 29)), '2026-W01');
  });

  test("this week's three come from notes tagged with the week, oldest first", () {
    final now = DateTime(2026, 12, 10);
    final plans = [
      {'ID': 'b', 'TITLE': 'Second', 'NOTE': 'week:2026-W50 (one)', 'CREATED_AT': '2026-12-09'},
      {'ID': 'a', 'TITLE': 'First', 'NOTE': 'week:2026-W50', 'CREATED_AT': '2026-12-08'},
      {'ID': 'c', 'TITLE': 'Last week', 'NOTE': 'week:2026-W49', 'CREATED_AT': '2026-12-01'},
      {'ID': 'd', 'TITLE': 'A cycle goal', 'NOTE': '-', 'CREATED_AT': '2026-12-01'},
    ];
    expect(weekThree(plans, now).map((p) => p['ID']), ['a', 'b']);
  });

  test('Friday on is check time', () {
    expect(isCheckDay(DateTime(2026, 12, 10)), isFalse); // Thursday
    expect(isCheckDay(DateTime(2026, 12, 11)), isTrue); // Friday
  });

  test('notes digest: pending newest first with a count, and filed notes carry their row (BI26121010)', () {
    const a = '<!-- note id=a1 created=2026-12-01T10:00:00Z -->\nold pending\n\n<!-- note id=a2 created=2026-12-09T10:00:00Z distilled=filed row=BI26120910 -->\nfiled one';
    const b = '<!-- note id=b1 created=2026-12-10T08:00:00Z -->\nnew pending\n\n<!-- note id=b2 created=2026-12-08T08:00:00Z distilled=read -->\nread only';
    final d = notesDigest([a, b]);
    expect(d.pendingCount, 2);
    expect(d.pending.map((e) => e.text), ['new pending', 'old pending']);
    expect(d.filed.map((e) => e.row), ['BI26120910']);
  });
}

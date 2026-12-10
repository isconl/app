import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/widgets/sync_sheet.dart';

void main() {
  test('BI26112941: the sync sheet groups waiting and refused changes by view, and skips sent ones', () {
    final g = groupWaiting([
      {'id': 1, 'view': 'ledger', 'label': 'Add expense', 'status': 'pending'},
      {'id': 2, 'view': 'ledger', 'label': 'Edit budget', 'status': 'failed', 'error': 'confirm it is you'},
      {'id': 3, 'view': 'tasks', 'label': 'Done', 'status': 'sent'},
      {'id': 4, 'view': '', 'label': 'Note', 'status': 'pending'},
    ]);
    expect(g.keys, ['ledger', 'other']);
    expect(g['ledger']!.length, 2);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/views/equicycle_grid_view.dart';
import 'package:isconl/util/key_dates.dart';

void main() {
  group('BI26112935 iSignal controls and key dates', () {
    test('sprints are named I and II, whatever the data spells them as', () {
      expect(eqSprintName('A'), 'I');
      expect(eqSprintName('b'), 'II');
      expect(eqSprintName(2), 'II');
    });

    test('a date says what it is: its own note first, else the written line for a major date', () {
      expect(keyDateDescription({'TITLE': 'Jamhuri Day', 'NOTE': '-'}), contains('12 December 1963'));
      expect(keyDateDescription({'TITLE': 'Jamhuri Day', 'NOTE': 'Our flag day'}), 'Our flag day');
      expect(keyDateDescription({'TITLE': "Olive's birthday"}), '');
    });

    test('a stopped date is hidden at once, stays hidden after a restart, and is forgotten once the server drops it', () async {
      String? saved;
      Future<String?> read() async => saved;
      Future<void> write(String v) async => saved = v;
      final dates = [
        {'ID': 'D001', 'TITLE': 'Jamhuri Day'},
        {'ID': 'D002', 'TITLE': 'Madaraka Day'},
      ];
      final a = StoppedKeyDates(read, write);
      await a.load();
      await a.stop('D001');
      expect(a.visible(dates).map((d) => d['ID']), ['D002']);

      final afterRestart = StoppedKeyDates(read, write);
      await afterRestart.load();
      expect(afterRestart.visible(dates).map((d) => d['ID']), ['D002'], reason: 'the server still lists it, it stays hidden');

      afterRestart.visible([dates[1]]);
      final later = StoppedKeyDates(read, write);
      await later.load();
      expect(later.ids, isEmpty, reason: 'the server no longer has it, so the phone forgets it');
    });
  });
}

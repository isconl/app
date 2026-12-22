import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/cycle_word.dart';
import 'package:isconl/util/cycle_theme.dart';

void main() {
  group('BI26112932 the app bar reads the word Compass shows', () {
    test('the key is the one compass_home builds', () {
      expect(compassCycleKey({'year': 2026, 'cycle': 5}), 'eq2:26-C05');
      expect(compassCycleKey({'year': 26, 'cycle': 12}), 'eq2:26-C12');
      expect(compassCycleKey({'stillweek': true, 'year': 2026}), isNull);
      expect(compassCycleKey('nope'), isNull);
    });

    test('the resolved mix primary wins over the theme field', () {
      final w = compassWord({'mix': {'primary': 'Scale', 'secondary': 'Dig'}, 'theme': 'Dig', 'source': 'queued'})!;
      expect(w.word, 'Scale');
      expect(w.source, CycleWordSource.compass);
      expect(compassWord({'theme': 'Reap'})!.word, 'Reap');
      expect(compassWord({'mix': {'primary': ''}}), isNull);
    });

    test('the app bar line takes that word', () {
      expect(withCycleWord('Cycle 5 · Day 12 · Dig', const CycleWord('Scale', CycleWordSource.compass)), 'Cycle 5 · Day 12 · Scale');
    });
  });
}

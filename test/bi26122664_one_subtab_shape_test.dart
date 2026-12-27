// BI26122664 (Sconl, 25 Dec 2026): "The subtabs ... let us use the standard one ... let us have all such occurances
// consistent". One corner, Sz.rButton, from the theme and the shared widgets; no view draws its own.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/ui/widgets/calendar_header.dart';
import 'package:isconl/ui/widgets/common.dart';

void main() {
  test('the theme and the shared choice use the button corner', () {
    final t = buildTheme();
    expect(t.chipTheme.shape, Sz.buttonShape);
    expect(t.segmentedButtonTheme.style!.shape!.resolve({}), Sz.buttonShape);
    expect(Pill.radius, Sz.buttonShape.borderRadius);
    expect(EqIconToggle.shape.borderRadius, Sz.buttonShape.borderRadius);
  });

  test('no view draws its own subtab shape', () {
    final wrong = <String>[];
    // The rail of icons down a space's side is a rail, not a row of subtabs, and keeps its round ends.
    const rail = 'lib/ui/widgets/space_header.dart';
    // The now-playing face's three queues sit inside the player's own card and are underlined, not boxed.
    const player = 'lib/ui/widgets/console_faces.dart';
    // The bottom bar and the desktop's side bar are navigation of their own, not subtabs.
    const bars = ['nav_bar.dart', 'sidebar_rail.dart'];
    for (final f in [...Directory('lib/ui').listSync(recursive: true), ...Directory('lib/features').listSync(recursive: true)].whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final s = f.readAsStringSync();
      if (f.path != rail && s.contains('StadiumBorder(')) wrong.add('${f.path}: a pill of its own; use Pill or Sz.buttonShape');
      if (f.path != player && !f.path.endsWith('sub_tabs.dart') && RegExp(r'(?<!sub)\bTabBar\(').hasMatch(s)) wrong.add('${f.path}: a tab bar of its own; use subTabBar');
      for (final m in RegExp(r'(SegmentedButton<\w+>|ChoiceChip|FilterChip|InputChip)\(').allMatches(s)) {
        var depth = 0, end = m.end - 1;
        do {
          if (s[end] == '(') depth++;
          if (s[end] == ')') depth--;
          end++;
        } while (depth > 0 && end < s.length);
        if (RegExp(r'\bshape:|visualDensity:').hasMatch(s.substring(m.start, end))) wrong.add('${f.path}: ${m[1]} with its own shape or height');
      }
      // A box whose fill says it is chosen, in a corner of its own.
      if (bars.any(f.path.endsWith)) continue;
      for (final m in RegExp(r'color: (?:selected|on|isSelected|sel|active) \?[^\n]*\n\s*borderRadius: BorderRadius\.circular\((\d+|Sz\.rSm|Sz\.rMd)\)').allMatches(s)) {
        wrong.add('${f.path}: a chosen box with corner ${m[1]}; use Pill');
      }
    }
    expect(wrong, isEmpty, reason: wrong.join('\n'));
  });
}

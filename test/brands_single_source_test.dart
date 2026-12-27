import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kit_apps/kit_apps.dart';

/// BI26122709: a product's colour is written once, in sail's registry. tool/gen_brands.py brings it here.
void main() {
  test('no product hex is written by hand', () {
    String hex(int v) => v.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase();
    // Black and white are not brand marks: they are anyone's text colour.
    final ours = {for (final b in kitBrands.values) for (final c in [b.accent, b.hi, b.lo]) hex(c.toARGB32())};
    final found = <String>[];
    for (final root in ['lib', 'packages']) {
      for (final f in Directory(root).listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart') || f.path.endsWith('.g.dart') || f.path.contains('/test/') || f.path.contains('/.dart_tool/')) continue;
        final s = f.readAsStringSync();
        for (final m in RegExp(r'0x[0-9A-Fa-f]{2}([0-9A-Fa-f]{6})').allMatches(s)) {
          if (ours.contains(m.group(1)!.toUpperCase())) found.add('${f.path}: ${m.group(0)}');
        }
      }
    }
    expect(found, isEmpty);
  });

  test('the product modal: three rows of three, each in its own gradient, Beau and Aria sold apart', () {
    expect([for (final (head, ids) in kitAppRows) (head, [for (final a in kitAppsOf(ids)) a.label].join(' '))], [
      ('Win the work', 'QSail QTide QDeck'),
      ('Run the work', 'QMint QTrue xCove'),
      ('xKeel', 'QSlate xHold xRope'),
    ]);
    for (final (_, ids) in kitAppRows) {
      for (final a in kitAppsOf(ids)) {
        expect(a.brand, isNotNull, reason: a.name);
      }
    }
  });

  test('every product has its colours', () {
    for (final a in [...gridApps(), ...gridApps(owner: true)]) {
      if (!['Chest', 'Link'].contains(a.name)) expect(a.brand, isNotNull, reason: a.name);
    }
  });
}

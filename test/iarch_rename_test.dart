// BI26121224 (Sconl, 12 Dec 2026): iArchitect is iArch everywhere a person reads it.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('no user-facing iArchitect string is left in lib/', () {
    final hits = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i].trimLeft();
        if (l.startsWith('//')) continue;
        if (RegExp(r"""['"][^'"]*iArchitect[^'"]*['"]""").hasMatch(l)) hits.add('${f.path}:${i + 1}');
      }
    }
    expect(hits, isEmpty);
  });
}

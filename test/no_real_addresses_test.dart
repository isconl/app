import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// BI26122693: this repo is public, so no real email address belongs in it. Use example.com, example.org or example.net.
void main() {
  test('no address at a mail provider or one of our own domains is written in the code', () {
    final real = RegExp(r'[\w.+-]+@(?:gmail|googlemail|outlook|hotmail|live|yahoo|icloud|proton|protonmail|acexoft|qprow|sconl|wabba)\.\w+', caseSensitive: false);
    final found = <String>[
      for (final dir in ['lib', 'test', 'packages'])
        for (final f in Directory(dir).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')))
          for (final (i, line) in f.readAsLinesSync().indexed)
            if (real.hasMatch(line)) '${f.path}:${i + 1}',
    ];
    expect(found, isEmpty);
  });
}

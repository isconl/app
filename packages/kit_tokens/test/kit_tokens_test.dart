import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kit_tokens/kit_tokens.dart';

/// The kit's own folder, found by walking up from wherever the test runs to the workspace pubspec.
Directory _kitRoot() {
  var dir = Directory.current.absolute;
  while (true) {
    final pubspec = File('${dir.path}/pubspec.yaml');
    if (pubspec.existsSync() && pubspec.readAsStringSync().contains('name: kit_flutter_workspace')) return dir;
    final parent = dir.parent;
    if (parent.path == dir.path) fail('the kit workspace root was not found above ${Directory.current.path}');
    dir = parent;
  }
}

void main() {
  test('the colours are the values in tokens.json', () {
    expect(TokenColors.bg, const Color(0xFF0D1117));
    expect(TokenColors.green, const Color(0xFF3FB950));
    expect(TokenColors.text, const Color(0xFFE6EDF3));
    expect(TokenColors.red, const Color(0xFFF85149));
  });

  test('the theme is built from the tokens and nothing else', () {
    final theme = buildKitTheme();
    expect(theme.brightness, Brightness.dark);
    expect(theme.scaffoldBackgroundColor, TokenColors.bg);
    expect(theme.colorScheme.primary, TokenColors.green);
    expect(theme.colorScheme.onPrimary, TokenColors.textInverse);
    expect(theme.colorScheme.error, TokenColors.red);
    expect(theme.appBarTheme.backgroundColor, TokenColors.panel);
    expect(theme.inputDecorationTheme.fillColor, TokenColors.bg);
  });

  test('type styles use the token fonts and sizes', () {
    expect(TokenType.body.fontFamily, TokenFonts.ui);
    expect(TokenType.mono.fontFamily, TokenFonts.mono);
    expect(TokenType.headline.fontSize, 19.0);
    expect(TokenType.label.letterSpacing, 1.2);
  });

  test('the desktop breakpoint is stable', () {
    expect(kKitDesktopMinWidth, 900.0);
  });

  test('no first-app name appears anywhere in the kit', () {
    // The name is assembled at run time so this file does not contain it.
    const banned = 'is${'conl'}';
    final root = _kitRoot();
    final offenders = <String>[];
    for (final entity in root.listSync(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (path.contains('/.dart_tool/') || path.contains('/build/') || path.endsWith('.lock')) continue;
      if (!(path.endsWith('.dart') || path.endsWith('.yaml') || path.endsWith('.md') || path.endsWith('.arb'))) continue;
      if (entity.readAsStringSync().toLowerCase().contains(banned)) offenders.add(path);
    }
    expect(offenders, isEmpty, reason: 'the kit must carry no names or data from the app it was extracted from');
  });
}
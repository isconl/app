import 'package:flutter_test/flutter_test.dart';
import 'package:kit_l10n/kit_l10n.dart';

void main() {
  test('every language carries every English key, and no extras', () {
    final en = kitStrings[KitLang.en]!.keys.toSet();
    for (final lang in KitLang.values) {
      expect(kitStrings[lang]!.keys.toSet(), en, reason: '$lang');
    }
  });

  test('no value is empty and Swahili differs from English', () {
    for (final lang in KitLang.values) {
      for (final v in kitStrings[lang]!.values) {
        expect(v.trim(), isNotEmpty);
      }
    }
    expect(const KitL10n(KitLang.sw).t('auth.signIn'), 'Ingia');
  });

  test('a missing key returns the key so the gap shows', () {
    expect(const KitL10n(KitLang.sw).t('nope.key'), 'nope.key');
  });

  test('language tags parse; unknown is English', () {
    expect(KitL10n.parse('sw-KE'), KitLang.sw);
    expect(KitL10n.parse('SW'), KitLang.sw);
    expect(KitL10n.parse('en_GB'), KitLang.en);
    expect(KitL10n.parse('fr'), KitLang.en);
    expect(KitL10n.parse(null), KitLang.en);
  });
}
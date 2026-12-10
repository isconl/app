import 'dart:convert';

import 'package:crypto/crypto.dart' show Hmac, sha256;
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/passcode.dart';

class _MemStore implements PasscodeStorage {
  final m = <String, String>{};
  @override
  Future<String?> read(String key) async => m[key];
  @override
  Future<void> write(String key, String value) async => m[key] = value;
  @override
  Future<void> delete(String key) async => m.remove(key);
}

void main() {
  test('pbkdf2 matches RFC 7914 test vector (PBKDF2-HMAC-SHA256, c=1)', () {
    final out = PasscodeService.pbkdf2(utf8.encode('passwd'), utf8.encode('salt'), 1);
    expect(
        out.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
        '55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc');
    // Sanity: the one-iteration case is a single HMAC.
    expect(Hmac(sha256, utf8.encode('passwd')).convert([...utf8.encode('salt'), 0, 0, 0, 1]).bytes, out);
  });

  test('set, verify, wrong, lockout, never stores the passcode itself', () async {
    final store = _MemStore();
    final p = PasscodeService(store, iterations: 10);
    expect(await p.isSet, isFalse);
    expect(await p.verify('1234'), PasscodeResult.notSet);
    expect(await p.set('12'), isNotNull);
    expect(await p.set('2468'), isNull);
    expect(await p.isSet, isTrue);
    expect(store.m.values.any((v) => v.contains('2468')), isFalse);
    expect(await p.verify('2468'), PasscodeResult.ok);
    for (var i = 1; i < PasscodeService.maxAttempts; i++) {
      expect(await p.verify('0000'), PasscodeResult.wrong);
    }
    expect(await p.attemptsLeft, 1);
    expect(await p.verify('0000'), PasscodeResult.lockedOut);
    await p.resetAttempts();
    expect(await p.verify('2468'), PasscodeResult.ok);
    await p.clear();
    expect(await p.isSet, isFalse);
  });
}

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show Hmac, sha256;

/// BI26112910: the app's own passcode, the everyday way back in with the fingerprint.
///
/// Sconl, 29 Nov 2026: "set up passphrase in the app, it should be the default, i dont want to be entering pins or
/// access codes or the auth codes ... let me be able to set up a passcode, to just log in using my fingerprint".
///
/// The passcode never leaves the phone and is never stored: only a salted PBKDF2-HMAC-SHA256 hash is kept, in the
/// same encrypted storage as the session token. It unlocks the signed-in session on this device (fingerprint first,
/// passcode when the sensor is not there or fails). It is not a server credential: when the server session itself
/// ends, QAce ID is the one tap back in, and the passcode carries on guarding the app.
///
/// Five wrong passcodes in a row sign the session out, so a picked-up phone cannot guess its way in.
abstract class PasscodeStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

enum PasscodeResult { ok, wrong, lockedOut, notSet }

class PasscodeService {
  PasscodeService(this._store, {Random? random, this.iterations = defaultIterations})
      : _rnd = random ?? Random.secure();

  final PasscodeStorage _store;
  final Random _rnd;
  final int iterations;

  static const defaultIterations = 60000;
  static const maxAttempts = 5;
  static const minLength = 4;
  static const _kHash = 'passcodeHash';
  static const _kSalt = 'passcodeSalt';
  static const _kIter = 'passcodeIter';
  static const _kFails = 'passcodeFails';
  static const _kOffered = 'passcodeOffered';

  Future<bool> get isSet async => ((await _store.read(_kHash)) ?? '').isNotEmpty;

  /// Whether the "set a passcode" card has been shown once already (so it is offered, never nagged).
  Future<bool> get offered async => (await _store.read(_kOffered)) == '1';
  Future<void> markOffered() => _store.write(_kOffered, '1');

  /// Returns null on success, or a plain reason.
  Future<String?> set(String passcode) async {
    final p = passcode.trim();
    if (p.length < minLength) return 'Use at least $minLength characters.';
    final salt = Uint8List.fromList(List<int>.generate(16, (_) => _rnd.nextInt(256)));
    final hash = pbkdf2(utf8.encode(p), salt, iterations);
    await _store.write(_kSalt, base64Encode(salt));
    await _store.write(_kIter, '$iterations');
    await _store.write(_kHash, base64Encode(hash));
    await _store.write(_kFails, '0');
    await markOffered();
    return null;
  }

  Future<void> clear() async {
    await _store.delete(_kHash);
    await _store.delete(_kSalt);
    await _store.delete(_kIter);
    await _store.delete(_kFails);
  }

  Future<int> get attemptsLeft async {
    final fails = int.tryParse((await _store.read(_kFails)) ?? '0') ?? 0;
    return max(0, maxAttempts - fails);
  }

  Future<PasscodeResult> verify(String passcode) async {
    final stored = await _store.read(_kHash);
    final saltB64 = await _store.read(_kSalt);
    if (stored == null || stored.isEmpty || saltB64 == null) return PasscodeResult.notSet;
    final iter = int.tryParse((await _store.read(_kIter)) ?? '') ?? iterations;
    final got = pbkdf2(utf8.encode(passcode.trim()), base64Decode(saltB64), iter);
    if (_constantTimeEquals(got, base64Decode(stored))) {
      await _store.write(_kFails, '0');
      return PasscodeResult.ok;
    }
    final fails = (int.tryParse((await _store.read(_kFails)) ?? '0') ?? 0) + 1;
    await _store.write(_kFails, '$fails');
    return fails >= maxAttempts ? PasscodeResult.lockedOut : PasscodeResult.wrong;
  }

  /// A successful fingerprint resets the wrong-passcode count too.
  Future<void> resetAttempts() => _store.write(_kFails, '0');

  /// PBKDF2-HMAC-SHA256, one 32-byte block (RFC 8018 section 5.2).
  static Uint8List pbkdf2(List<int> password, List<int> salt, int iterations) {
    final hmac = Hmac(sha256, password);
    var u = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
    final out = Uint8List.fromList(u);
    for (var i = 1; i < iterations; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < out.length; j++) {
        out[j] ^= u[j];
      }
    }
    return out;
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}

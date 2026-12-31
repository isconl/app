import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_scope.dart';
import '../services/session.dart' show SessionService;
import '../main.dart' show BrandMark;
import 'widgets/brand.dart' show BrandMotion;
import '../theme.dart';
import 'widgets/common.dart';

/// Token gate, mirroring the web overlay: probes /api/auth/methods,
/// prefers TOTP (6 digits, auto-submit, rotation countdown), falls back to
/// the static token. Also owns the "waking the server" first-contact UX.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.onAuthenticated});
  final VoidCallback? onAuthenticated;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _totp = TextEditingController();
  final _token = TextEditingController();
  final _pin = TextEditingController();
  final _server = TextEditingController();

  bool _probing = true;
  bool _waking = false;
  bool _submitting = false;
  bool? _totpAvailable;
  bool _useToken = false;
  bool _usePin = false;
  bool _editServer = false;
  // BI26100204: the server has a passkey and this phone can use it, so the button is offered first.
  bool _passkeyOffered = false;
  // PI26111401: the server signs in with QAce ID and this is a phone, so that comes first.
  bool _acexoftOffered = false;
  // BI26112910: with QAce ID on offer, the code forms stay folded behind three buttons until one is picked.
  bool _manual = false;
  String? _error;
  Timer? _tick;
  int _secondsLeft = 30;

  // The PIN door is hidden behind three taps on the wordmark, exactly as it is
  // on the web (/?pin, or tapping the wordmark three times). It is the weaker
  // credential, so it should take knowing about it to find.
  int _brandTaps = 0;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final left = 30 - (now % 30);
      if (left != _secondsLeft && mounted) {
        setState(() => _secondsLeft = left);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _probe());
  }

  @override
  void dispose() {
    _tick?.cancel();
    _totp.dispose();
    _token.dispose();
    _pin.dispose();
    _server.dispose();
    super.dispose();
  }

  Future<void> _probe() async {
    final services = AppScope.of(context);
    _server.text = services.session.serverUrl;
    setState(() {
      _probing = true;
      _waking = true;
      _error = null;
    });
    try {
      final methods = await services.session.authMethods();
      final passkey = await services.session.passkeyOffered(methods);
      if (!mounted) return;
      setState(() {
        _passkeyOffered = passkey;
        _acexoftOffered = methods['guard'] == true && SessionService.acexoftSupported;
        _totpAvailable = methods['totp'] == true;
        _useToken = methods['totp'] != true;
        _waking = false;
        _probing = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _totpAvailable = null;
        _waking = false;
        _probing = false;
        _error = 'Could not reach the agent. It may be waking up - retry in '
            'a few seconds, or check the server URL.';
      });
    }
  }

  Future<void> _submitTotp(String code) async {
    if (_submitting || code.length != 6) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final services = AppScope.of(context);
    final err = await services.session.loginTotp(code);
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _error = err;
    });
    if (err == null) {
      widget.onAuthenticated?.call();
    } else {
      _totp.clear();
      HapticFeedback.heavyImpact();
    }
  }

  Future<void> _submitPin() async {
    final pin = _pin.text.trim();
    if (_submitting || pin.length < 4) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final services = AppScope.of(context);
    final err = await services.session.loginPin(pin);
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _error = err;
    });
    if (err == null) {
      widget.onAuthenticated?.call();
    } else {
      _pin.clear();
      HapticFeedback.heavyImpact();
    }
  }

  /// Any failure opens the PIN field with a plain message, so a phone whose passkey does not work is never stuck.
  Future<void> _submitPasskey() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final err = await AppScope.of(context).session.loginPasskey();
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _error = err;
      if (err != null) {
        _usePin = true;
        _manual = true;
      }
    });
    if (err == null) {
      widget.onAuthenticated?.call();
    } else {
      HapticFeedback.heavyImpact();
    }
  }

  /// PI26111401: one tap when the phone's browser is already signed in to the estate; otherwise QAce ID's own
  /// sign-in. A failure leaves every other way in on screen with a plain message.
  Future<void> _submitAcexoft() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final err = await AppScope.of(context).session.loginAcexoft();
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _error = err;
    });
    if (err == null) {
      widget.onAuthenticated?.call();
    } else {
      HapticFeedback.heavyImpact();
    }
  }

  Future<void> _submitToken() async {
    final token = _token.text.trim();
    if (_submitting || token.isEmpty) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final services = AppScope.of(context);
    final err = await services.session.loginToken(token);
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _error = err;
    });
    if (err == null) {
      widget.onAuthenticated?.call();
    } else {
      HapticFeedback.heavyImpact();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.bg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // The first thing seen on a cold launch, so it draws itself:
                  // the node travels one revolution and the loop appears behind
                  // it. One gesture, 1100ms, ending where it started.
                  const Center(
                      child: BrandMark(size: 52, motion: BrandMotion.drawing)),
                  const SizedBox(height: 18),
                  Center(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _tapBrand,
                      child: Text('iSconl',
                          style: T.headline.copyWith(
                              fontSize: 24, letterSpacing: -0.8)),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Center(
                    child: Text('Enter the Architect...',
                        style: T.small.copyWith(color: C.text3)),
                  ),
                  const SizedBox(height: 30),
                  if (_probing) ...[
                    const Center(child: MiniSpinner(size: 20)),
                    const SizedBox(height: 12),
                    Center(
                      child: Text(
                        _waking
                            ? 'Reaching the agent… free tier can take up to a minute to wake.'
                            : 'Checking…',
                        style: T.small.copyWith(color: C.text3),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ] else ...[
                    if (_acexoftOffered) ...[
                      SizedBox(
                        height: 50,
                        child: FilledButton.icon(
                          key: const Key('login-acexoft'),
                          onPressed: _submitting ? null : _submitAcexoft,
                          icon: const Icon(Icons.verified_user_rounded, size: 18),
                          label: _submitting ? const MiniSpinner() : const Text('Continue with QAce ID'),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Uses the account you are already signed in with across the estate.',
                        style: T.tiny.copyWith(color: C.text3),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (_passkeyOffered) ...[
                      FilledButton.icon(
                        key: const Key('login-passkey'),
                        onPressed: _submitting ? null : _submitPasskey,
                        icon: const Icon(Icons.fingerprint_rounded, size: 18),
                        label: _submitting ? const MiniSpinner() : const Text('Sign in with passkey'),
                      ),
                      const SizedBox(height: 16),
                    ],
                    _methodButtons(),
                    if (!_acexoftOffered || _manual) ...[
                      const SizedBox(height: 16),
                      if (_usePin)
                        _pinForm()
                      else if (_totpAvailable == true && !_useToken)
                        _totpForm()
                      else
                        _tokenForm(),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!,
                          style: T.small.copyWith(color: C.red),
                          textAlign: TextAlign.center),
                      if (_totpAvailable == null)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: OutlinedButton(
                              onPressed: _probe, child: const Text('Retry')),
                        ),
                    ],
                    const SizedBox(height: 20),
                  ],
                  const SizedBox(height: 8),
                  _serverRow(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// BI26112910: the three other ways in, always on screen as equal buttons: PIN, access code and auth code.
  Widget _methodButtons() {
    final pinOn = (_manual || !_acexoftOffered) && _usePin;
    final tokenOn = (_manual || !_acexoftOffered) && !_usePin && (_useToken || _totpAvailable != true);
    final totpOn = (_manual || !_acexoftOffered) && !_usePin && !_useToken && _totpAvailable == true;
    Widget b(String key, String label, bool on, VoidCallback tap) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: OutlinedButton(
              key: Key(key),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 12),
                backgroundColor: on ? C.greenBg : null,
                side: BorderSide(color: on ? C.greenDim : C.border),
              ),
              onPressed: _submitting ? null : tap,
              child: Text(label, style: T.small.copyWith(color: on ? C.greenBright : C.text2)),
            ),
          ),
        );
    return Row(children: [
      b('login-pin', 'PIN', pinOn, () => setState(() {
            _manual = true;
            _usePin = true;
            _error = null;
          })),
      b('login-token', 'Access code', tokenOn, () => setState(() {
            _manual = true;
            _usePin = false;
            _useToken = true;
            _error = null;
          })),
      if (_totpAvailable == true)
        b('login-totp', 'Auth code', totpOn, () => setState(() {
              _manual = true;
              _usePin = false;
              _useToken = false;
              _error = null;
            })),
    ]);
  }

  Widget _totpForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('AUTHENTICATOR CODE', style: T.label),
        const SizedBox(height: 8),
        TextField(
          controller: _totp,
          autofocus: true,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          maxLength: 6,
          style: const TextStyle(
            fontFamily: 'JetBrains Mono',
            fontSize: 26,
            letterSpacing: 10,
            color: C.text,
          ),
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(counterText: '', hintText: '······'),
          onChanged: (v) {
            if (v.length == 6) _submitTotp(v);
          },
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_submitting)
              const MiniSpinner()
            else ...[
              SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  value: _secondsLeft / 30,
                  strokeWidth: 2,
                  color: _secondsLeft <= 5 ? C.amber : C.green,
                  backgroundColor: C.surface,
                ),
              ),
              const SizedBox(width: 8),
              Text('code rotates in ${_secondsLeft}s',
                  style: T.monoSmall),
            ],
          ],
        ),
        const SizedBox(height: 14),
        // The promise, made where he is being asked to do the work. Typing a
        // rotating code is a small cost he will pay happily once and resent
        // every morning, so the screen should say which one this is.
        Text(
          'Once only. After this the session stays signed in and your '
          'fingerprint is all it asks for.',
          textAlign: TextAlign.center,
          style: T.tiny.copyWith(color: C.text3, height: 1.5),
        ),
      ],
    );
  }

  /// Three taps on the wordmark opens the PIN door. Reachable the same way
  /// the token form already is even when the server probe never succeeded
  /// (no server set yet, agent asleep, offline) - submitting still fails
  /// cleanly with the usual "No connection" message in that case, same as
  /// the token form does, rather than the gesture silently doing nothing.
  void _tapBrand() {
    if (_usePin) return;
    _brandTaps++;
    if (_brandTaps < 3) return;
    _brandTaps = 0;
    HapticFeedback.mediumImpact();
    setState(() {
      _usePin = true;
      _manual = true;
      _error = null;
    });
  }

  Widget _pinForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('QUICK PIN', style: T.label),
        const SizedBox(height: 8),
        TextField(
          controller: _pin,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          maxLength: 12,
          style: const TextStyle(
            fontFamily: 'JetBrains Mono',
            fontSize: 26,
            letterSpacing: 10,
            color: C.text,
          ),
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(counterText: '', hintText: '····'),
          onSubmitted: (_) => _submitPin(),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _submitting ? null : _submitPin,
          child: _submitting
              ? const SizedBox(width: 16, height: 16, child: MiniSpinner())
              : const Text('Unlock'),
        ),
        const SizedBox(height: 10),
        Text(
          'A weaker proof, so it buys a shorter day. Your authenticator code '
          'is unaffected by PIN lockouts.',
          style: T.tiny,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _tokenForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('ACCESS TOKEN', style: T.label),
        const SizedBox(height: 8),
        TextField(
          controller: _token,
          autofocus: true,
          obscureText: true,
          style: T.mono.copyWith(color: C.text, fontSize: 13),
          decoration: const InputDecoration(hintText: 'paste token'),
          onSubmitted: (_) => _submitToken(),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _submitting ? null : _submitToken,
          child: _submitting
              ? const SizedBox(
                  width: 16, height: 16, child: MiniSpinner())
              : const Text('Unlock'),
        ),
      ],
    );
  }

  Widget _serverRow() {
    final services = AppScope.of(context);
    if (!_editServer) {
      return Center(
        child: TextButton(
          onPressed: () => setState(() => _editServer = true),
          child: Text(
            services.session.serverUrl
                .replaceFirst(RegExp(r'^https?://'), ''),
            style: T.monoSmall.copyWith(color: C.text3),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Field(
          label: 'Server URL',
          controller: _server,
          // The hint teaches - it now points at the real production domain
          // rather than a LAN example, matching `Session.defaultServer`.
          hint: 'https://isconl.acexoft.com',
          keyboardType: TextInputType.url,
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed: () => setState(() => _editServer = false),
              child: Text('Cancel', style: T.small.copyWith(color: C.text3)),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () async {
                await services.session.setServer(_server.text);
                if (!mounted) return;
                setState(() => _editServer = false);
                _probe();
              },
              child: const Text('Save & retry'),
            ),
          ],
        ),
      ],
    );
  }
}

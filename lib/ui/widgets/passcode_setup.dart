import 'package:flutter/material.dart';

import '../../services/passcode.dart';
import '../../services/session.dart';
import '../../theme.dart';

/// BI26112910: set or change the app passcode on a centred card (Sconl prefers centred cards to bottom sheets).
/// [firstTime] is the one offer made after a sign-in; it can be skipped and is not shown again.
Future<bool> showPasscodeSetup(BuildContext context, SessionService session, {bool firstTime = false}) async {
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: !firstTime,
    builder: (_) => _PasscodeSetupCard(session: session, firstTime: firstTime),
  );
  return ok == true;
}

class _PasscodeSetupCard extends StatefulWidget {
  const _PasscodeSetupCard({required this.session, required this.firstTime});
  final SessionService session;
  final bool firstTime;

  @override
  State<_PasscodeSetupCard> createState() => _PasscodeSetupCardState();
}

class _PasscodeSetupCardState extends State<_PasscodeSetupCard> {
  final _a = TextEditingController();
  final _b = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_a.text.trim().length < PasscodeService.minLength) {
      setState(() => _error = 'Use at least ${PasscodeService.minLength} characters.');
      return;
    }
    if (_a.text.trim() != _b.text.trim()) {
      setState(() => _error = 'The two entries differ.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final err = await widget.session.setPasscode(_a.text);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _saving = false;
        _error = err;
      });
      return;
    }
    Navigator.of(context).pop(true);
  }

  InputDecoration _dec(String hint) => InputDecoration(hintText: hint);

  @override
  Widget build(BuildContext context) {
    final changing = widget.session.hasPasscode;
    return Dialog(
      backgroundColor: C.panel,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: C.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.fingerprint_rounded, size: 34, color: C.greenBright),
              const SizedBox(height: 12),
              Text(changing ? 'Change your passcode' : 'Set a passcode',
                  style: T.title, textAlign: TextAlign.center),
              const SizedBox(height: 6),
              Text(
                'From now on the app opens with your fingerprint, and this passcode when the sensor cannot. '
                'No codes to type each day.',
                style: T.small.copyWith(color: C.text3, height: 1.45),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 18),
              TextField(
                key: const Key('passcode-new'),
                controller: _a,
                autofocus: true,
                obscureText: true,
                decoration: _dec('passcode'),
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('passcode-repeat'),
                controller: _b,
                obscureText: true,
                decoration: _dec('again'),
                onSubmitted: (_) => _save(),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: T.small.copyWith(color: C.red), textAlign: TextAlign.center),
              ],
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('passcode-save'),
                onPressed: _saving ? null : _save,
                child: Text(changing ? 'Save passcode' : 'Set passcode'),
              ),
              TextButton(
                onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                child: Text(widget.firstTime ? 'Not now' : 'Cancel', style: T.small.copyWith(color: C.text3)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

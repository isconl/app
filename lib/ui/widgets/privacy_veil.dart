import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../theme.dart';

/// BI26121327 (Sconl, 13 Dec 2026): "the amounts are to be kept invisible, like blurred, only made visible by long
/// pressing on the primary fab, this is to also be enabled for views that are to be private, like my notes".
///
/// One switch for the whole app. A long press on the logo button reveals every [Veiled] view; they veil again after
/// [revealFor], when a veiled view is left, or on a second long press.
class PrivacyVeil extends ChangeNotifier with WidgetsBindingObserver {
  PrivacyVeil._();
  static final instance = PrivacyVeil._();

  bool _watching = false;

  /// Architecture 13 Dec, section 8: the screen going off (the app leaving the foreground) veils at once.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden || state == AppLifecycleState.inactive) veil();
  }

  static const revealFor = Duration(seconds: 60);

  bool _revealed = false;
  bool get revealed => _revealed;
  Timer? _timer;

  void reveal() {
    if (!_watching) {
      _watching = true;
      WidgetsBinding.instance.addObserver(this);
    }
    _timer?.cancel();
    _timer = Timer(revealFor, veil);
    if (_revealed) return;
    _revealed = true;
    notifyListeners();
  }

  void veil() {
    _timer?.cancel();
    _timer = null;
    if (!_revealed) return;
    _revealed = false;
    notifyListeners();
  }

  /// The logo's long press: reveal when veiled, veil when revealed.
  void toggle() => _revealed ? veil() : reveal();
}

/// A private view or figure: blurred until [PrivacyVeil] is revealed. Taps still reach the content underneath, so a
/// veiled list can be scrolled; only what it shows is hidden.
class Veiled extends StatefulWidget {
  const Veiled({super.key, required this.child, this.hint = true});
  final Widget child;

  /// Shows the small "Hold the logo to show" pill over the blur.
  final bool hint;

  @override
  State<Veiled> createState() => _VeiledState();
}

class _VeiledState extends State<Veiled> {
  @override
  void dispose() {
    // Leaving a private view hides it again for the next one.
    PrivacyVeil.instance.veil();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PrivacyVeil.instance,
      builder: (context, child) {
        if (PrivacyVeil.instance.revealed) return child!;
        return Stack(
          children: [
            ImageFiltered(
              key: const Key('veil-blur'),
              imageFilter: ImageFilter.blur(sigmaX: 9, sigmaY: 9, tileMode: TileMode.decal),
              child: child,
            ),
            if (widget.hint)
              Positioned(
                top: 10,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: C.surface.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: C.border),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.visibility_off_outlined, size: 13, color: C.text3),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text('Hold the logo to show',
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text3)),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
      child: widget.child,
    );
  }
}

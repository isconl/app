import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../data/db.dart';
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

  static const revealFor = Duration(seconds: 180); // BI26121605: three times as long (was 60 s)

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

/// BI26121503 (Sconl, 14 Dec 2026): "the tip for hold logo... the default is to have the tips disabled", with a
/// Settings toggle to bring them back. Kept on the phone.
class UiTips extends ChangeNotifier {
  UiTips._();
  static final UiTips instance = UiTips._();

  @visibleForTesting
  UiTips.forTesting();

  static const _key = 'ui.tips.v1';
  bool show = false;
  bool _loaded = false;

  Future<void> ensureLoaded(AppDb db) async {
    if (_loaded) return;
    _loaded = true;
    try {
      final v = (await db.getSnapshot(_key))?.$1;
      if (v is Map && v['show'] == true) {
        show = true;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> set(bool v, {AppDb? db}) async {
    show = v;
    notifyListeners();
    if (db != null) {
      try {
        await db.putSnapshot(_key, {'show': v});
      } catch (_) {}
    }
  }
}

/// Marks a private space. Since BI26121503 (Sconl, 14 Dec 2026: "instead of blurring the whole page, let us have the
/// individual values in the cards being blurred") the page itself stays readable: only the figures and private text
/// drawn through [VeilValue] or [VeilText] inside it blur, until [PrivacyVeil] is revealed. Leaving the space veils
/// again. [hint] shows the "Hold the logo to show" pill, only while tips are on ([UiTips]).
class Veiled extends StatefulWidget {
  const Veiled({super.key, required this.child, this.hint = true});
  final Widget child;
  final bool hint;

  @override
  State<Veiled> createState() => _VeiledState();
}

/// Says "this subtree is private" to the [VeilValue]s under it.
class VeilScope extends InheritedWidget {
  const VeilScope({super.key, required super.child});

  static bool active(BuildContext context) => context.dependOnInheritedWidgetOfExactType<VeilScope>() != null;

  @override
  bool updateShouldNotify(VeilScope oldWidget) => false;
}

/// One private figure or line: blurred inside a [Veiled] space while the veil is down, drawn plainly everywhere else.
class VeilValue extends StatelessWidget {
  const VeilValue({super.key, required this.child, this.sigma = 6});
  final Widget child;
  final double sigma;

  @override
  Widget build(BuildContext context) {
    if (!VeilScope.active(context)) return child;
    return ListenableBuilder(
      listenable: PrivacyVeil.instance,
      builder: (context, child) => PrivacyVeil.instance.revealed
          ? child!
          : ImageFiltered(
              key: const Key('veil-blur'),
              imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.decal),
              child: child,
            ),
      child: child,
    );
  }
}

/// [Text] that veils itself inside a private space.
class VeilText extends StatelessWidget {
  const VeilText(this.data, {super.key, this.style, this.textAlign, this.maxLines, this.overflow, this.softWrap});
  final String data;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool? softWrap;

  @override
  Widget build(BuildContext context) => VeilValue(
        child: Text(data, style: style, textAlign: textAlign, maxLines: maxLines, overflow: overflow, softWrap: softWrap),
      );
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
    final scoped = VeilScope(child: widget.child);
    if (!widget.hint) return scoped;
    return ListenableBuilder(
      listenable: Listenable.merge([PrivacyVeil.instance, UiTips.instance]),
      builder: (context, child) {
        if (PrivacyVeil.instance.revealed || !UiTips.instance.show) return child!;
        return Stack(
          children: [
            child!,
            Positioned(
              top: 10,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: Container(
                    key: const Key('veil-hint'),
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
      child: scoped,
    );
  }
}

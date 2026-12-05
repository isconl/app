import 'package:flutter/material.dart';

import '../../theme.dart';

/// BI26112905: Sconl, 29 Nov 2026: "through the whole app, prefer centered modals/cards instead of bottom sheets or
/// bottom drawers, have the cards always designed well and elegant."
///
/// Every place that used to call `showModalBottomSheet` calls this instead, with the same arguments. The sheet-only
/// ones (shape, drag handle, scroll control) are accepted and ignored, so a call site moves over by its name alone.
/// The card: centred, at most 560 wide and 86% of the screen tall, 20 px corners, a hairline border, a soft shadow,
/// a fade and a slight scale on the way in, and it moves up with the keyboard.
Future<R?> showCenteredCard<R>({
  required BuildContext context,
  required WidgetBuilder builder,
  Color? backgroundColor,
  bool isScrollControlled = false,
  ShapeBorder? shape,
  bool showDragHandle = false,
  bool useSafeArea = true,
  bool isDismissible = true,
  bool enableDrag = true,
  BoxConstraints? constraints,
  bool useRootNavigator = false,
  Color? barrierColor,
}) {
  return showGeneralDialog<R>(
    context: context,
    useRootNavigator: useRootNavigator,
    barrierDismissible: isDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: barrierColor ?? Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (ctx, _, _) => CenteredCard(
      backgroundColor: backgroundColor,
      maxWidth: constraints?.maxWidth,
      child: Builder(builder: builder),
    ),
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(scale: Tween<double>(begin: 0.96, end: 1).animate(curved), child: child),
      );
    },
  );
}

/// The card itself, for screens that build their own route.
class CenteredCard extends StatelessWidget {
  const CenteredCard({super.key, required this.child, this.backgroundColor, this.maxWidth});
  final Widget child;
  final Color? backgroundColor;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final width = (maxWidth == null || maxWidth!.isInfinite) ? 560.0 : maxWidth!.clamp(280.0, 560.0);
    return AnimatedPadding(
      duration: const Duration(milliseconds: 120),
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: width,
                maxHeight: (mq.size.height - mq.viewInsets.bottom - mq.padding.vertical) * 0.86,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: backgroundColor ?? C.panel,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: C.border),
                  boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 32, offset: Offset(0, 12))],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Material(
                    type: MaterialType.transparency,
                    // A sheet's body measured against the bottom inset; the card already sits above the keyboard.
                    child: MediaQuery.removeViewInsets(context: context, removeBottom: true, child: child),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

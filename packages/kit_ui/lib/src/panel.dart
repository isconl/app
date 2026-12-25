import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kit_tokens/kit_tokens.dart';

/// A 1px-bordered card: the base surface of a dashboard.
class KitPanel extends StatelessWidget {
  const KitPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(TokenSize.pad),
    this.onTap,
    this.onLongPress,
    this.color = TokenColors.panel,
    this.borderColor = TokenColors.border,
    this.margin = EdgeInsets.zero,
    this.semanticLabel,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color color;
  final Color borderColor;

  /// Read aloud for a tappable panel. A tappable panel without one has nothing for a screen
  /// reader to say, so the semantics test asks for it.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final body = Padding(padding: padding, child: child);
    final tappable = onTap != null || onLongPress != null;
    final card = Container(
      margin: margin,
      decoration: BoxDecoration(
        color: color,
        border: Border.all(color: borderColor),
        borderRadius: BorderRadius.circular(TokenSize.rMd),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x66000000), blurRadius: 3, offset: Offset(0, 1)),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: tappable
          ? Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onTap == null
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        onTap!();
                      },
                onLongPress: onLongPress,
                child: body,
              ),
            )
          : body,
    );
    if (!tappable) return card;
    return Semantics(button: true, label: semanticLabel, container: true, child: card);
  }
}
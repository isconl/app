import 'package:flutter/material.dart';
import 'package:kit_tokens/kit_tokens.dart';

/// A small uppercase section label.
class KitLabel extends StatelessWidget {
  const KitLabel(this.text, {super.key, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Text(
        text.toUpperCase(),
        style: TokenType.label.copyWith(color: color ?? TokenColors.text3),
      );
}

/// A rounded status pill: a tinted background with a matching foreground.
class KitPill extends StatelessWidget {
  const KitPill(this.text, {super.key, this.color = TokenColors.green, this.background});
  final String text;
  final Color color;
  final Color? background;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: background ?? color.withAlpha(0x1F),
          borderRadius: BorderRadius.circular(TokenSize.rSm),
        ),
        child: Text(text, style: TokenType.tiny.copyWith(color: color, fontWeight: TokenWeights.semibold)),
      );
}

/// A mono identifier badge, such as a row id.
class KitIdBadge extends StatelessWidget {
  const KitIdBadge(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: TokenColors.greenBg,
          borderRadius: BorderRadius.circular(TokenSize.rSm),
        ),
        child: Text(id, style: TokenType.idBadge),
      );
}
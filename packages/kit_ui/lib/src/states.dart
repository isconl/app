import 'package:flutter/material.dart';
import 'package:kit_tokens/kit_tokens.dart';

/// The three states every screen needs. Strings default to English and are overridable.
class KitEmptyState extends StatelessWidget {
  const KitEmptyState({super.key, this.title = 'Nothing here yet', this.hint, this.icon = Icons.inbox_outlined, this.action});
  final String title;
  final String? hint;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(TokenSize.pad * 2),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: TokenColors.text3, size: 36),
            const SizedBox(height: TokenSize.gap),
            Text(title, style: TokenType.title, textAlign: TextAlign.center),
            if (hint != null) ...[
              const SizedBox(height: 4),
              Text(hint!, style: TokenType.body2, textAlign: TextAlign.center),
            ],
            if (action != null) ...[const SizedBox(height: TokenSize.pad), action!],
          ]),
        ),
      );
}

class KitErrorState extends StatelessWidget {
  const KitErrorState({super.key, this.title = 'Something went wrong', this.hint, this.retryLabel = 'Try again', this.onRetry});
  final String title;
  final String? hint;
  final String retryLabel;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => KitEmptyState(
        title: title,
        hint: hint,
        icon: Icons.error_outline,
        action: onRetry == null ? null : TextButton(onPressed: onRetry, child: Text(retryLabel)),
      );
}

class KitLoading extends StatelessWidget {
  const KitLoading({super.key, this.semanticLabel = 'Loading'});
  final String semanticLabel;

  @override
  Widget build(BuildContext context) => Center(
        child: Semantics(
          label: semanticLabel,
          child: const CircularProgressIndicator(strokeWidth: 2, color: TokenColors.green),
        ),
      );
}
import 'package:flutter/material.dart';
import 'package:kit_tokens/kit_tokens.dart';

/// Shows a toast as a floating snack bar in the kit's colours.
void showKitToast(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: TokenColors.surface,
      content: Text(message, style: TokenType.body.copyWith(color: error ? TokenColors.red : TokenColors.text)),
    ));
}

/// Asks a yes/no question. Returns true only on an explicit confirm.
Future<bool> showKitConfirm(
  BuildContext context, {
  required String title,
  String? body,
  String confirmLabel = 'Confirm',
  String cancelLabel = 'Cancel',
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: TokenColors.panel,
      title: Text(title, style: TokenType.title),
      content: body == null ? null : Text(body, style: TokenType.body2),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(cancelLabel)),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmLabel, style: TextStyle(color: destructive ? TokenColors.red : TokenColors.green)),
        ),
      ],
    ),
  );
  return result ?? false;
}
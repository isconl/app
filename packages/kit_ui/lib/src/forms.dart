import 'package:flutter/material.dart';
import 'package:kit_tokens/kit_tokens.dart';

/// A labelled text field with the kit's border and focus colours.
class KitField extends StatelessWidget {
  const KitField({
    super.key,
    required this.label,
    this.controller,
    this.hint,
    this.errorText,
    this.obscure = false,
    this.keyboardType,
    this.onChanged,
  });
  final String label;
  final TextEditingController? controller;
  final String? hint;
  final String? errorText;
  final bool obscure;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder border(Color c) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(TokenSize.rSm),
          borderSide: BorderSide(color: c),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      KitFieldLabel(label),
      const SizedBox(height: 6),
      TextField(
        controller: controller,
        obscureText: obscure,
        keyboardType: keyboardType,
        onChanged: onChanged,
        style: TokenType.body,
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TokenType.body2.copyWith(color: TokenColors.text3),
          errorText: errorText,
          filled: true,
          fillColor: TokenColors.surface,
          enabledBorder: border(TokenColors.border),
          focusedBorder: border(TokenColors.green),
          errorBorder: border(TokenColors.red),
          focusedErrorBorder: border(TokenColors.red),
        ),
      ),
    ]);
  }
}

class KitFieldLabel extends StatelessWidget {
  const KitFieldLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Text(text, style: TokenType.small);
}

/// A full-width primary button that disables itself while busy.
class KitButton extends StatelessWidget {
  const KitButton({super.key, required this.label, required this.onPressed, this.busy = false});
  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: TokenColors.greenDim,
            foregroundColor: TokenColors.text,
            minimumSize: const Size.fromHeight(44),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(TokenSize.rSm)),
          ),
          onPressed: busy ? null : onPressed,
          child: busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(label),
        ),
      );
}
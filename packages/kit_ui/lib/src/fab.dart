import 'package:flutter/material.dart';
import 'package:kit_tokens/kit_tokens.dart';

/// The kit's floating action button. A label is required: an icon alone says nothing to a
/// screen reader.
class KitFab extends StatelessWidget {
  const KitFab({super.key, required this.icon, required this.label, required this.onPressed});
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: label,
        child: FloatingActionButton(
          heroTag: null,
          backgroundColor: TokenColors.greenDim,
          foregroundColor: TokenColors.text,
          onPressed: onPressed,
          child: Icon(icon),
        ),
      );
}
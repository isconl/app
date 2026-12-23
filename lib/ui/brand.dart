/// BI26122186 (Sconl, 21 Dec 2026): "let us have the other q products uis, in the app, to use the product's colors, like
/// deck to use deck's colors, float to be green... and while we have the 'beta' pill, we shall have other pills".
///
/// The colours are vela's brand registry (`ui/brands/brands.json`), dark theme, copied here because the phone cannot
/// read a web stylesheet. Change them there first, then here. A space with no entry keeps the app's own green.
library;

import 'package:flutter/material.dart';

import '../theme.dart';

class Brand {
  const Brand({required this.accent, required this.hi, required this.lo, required this.on});
  final Color accent, hi, lo;

  /// Text and icons on a fill of [accent].
  final Color on;

  LinearGradient get grad => LinearGradient(colors: [accent, hi]);
  Color tint([double a = 0.14]) => accent.withValues(alpha: a);

  /// A solid tint over the panel colour, for floating things nothing may show through (the rail).
  Color solid(double a) => Color.alphaBlend(accent.withValues(alpha: a), C.panel);

  static const tide = Brand(accent: Color(0xFF06B6D4), hi: Color(0xFF2DD4BF), lo: Color(0xFF0891B2), on: Color(0xFF032A2A));
  static const deck = Brand(accent: Color(0xFFE3B45C), hi: Color(0xFFF4D48F), lo: Color(0xFFC08A35), on: Color(0xFF0B0C0E));
  static const beau = Brand(accent: Color(0xFFF0789A), hi: Color(0xFFF79AB4), lo: Color(0xFFD85A7E), on: Color(0xFFFFFFFF));

  /// Float is green by Sconl's word: the app's own green, named so its views read a brand like the others.
  static const float = Brand(accent: C.green, hi: C.greenBright, lo: C.greenDim, on: C.textInverse);
}

/// Which brand a space wears, by the id it passes to `SpaceView`. QFloat (`ledger`) is absent because its colour is the
/// app's green, which is what a space with no entry wears.
const Map<String, Brand> spaceBrands = {'tide': Brand.tide, 'deck': Brand.deck};

/// Where a product stands. Only a true status is shown: a space with no entry shows no pill.
enum ProductStatus {
  beta('Beta'),
  pro('Pro'),
  isNew('New'),
  soon('Soon');

  const ProductStatus(this.label);
  final String label;
}

const Map<String, ProductStatus> spaceStatuses = {'tide': ProductStatus.beta};

/// The one status pill. Beta is outlined, Pro is filled with the brand's gradient, New is tinted, Soon is quiet.
class StatusPill extends StatelessWidget {
  const StatusPill(this.status, {super.key, this.brand = Brand.float});
  final ProductStatus status;
  final Brand brand;

  @override
  Widget build(BuildContext context) {
    final (Color fg, Color? fill, Gradient? grad, Color edge) = switch (status) {
      ProductStatus.beta => (brand.hi, brand.tint(), null, brand.tint(0.45)),
      ProductStatus.pro => (brand.on, null, brand.grad, Colors.transparent),
      ProductStatus.isNew => (brand.hi, brand.tint(0.2), null, Colors.transparent),
      ProductStatus.soon => (C.text3, C.surface, null, C.border),
    };
    return Semantics(
      label: status.label,
      excludeSemantics: true,
      child: Container(
        key: Key('status-pill-${status.name}'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: fill, gradient: grad, borderRadius: BorderRadius.circular(99), border: Border.all(color: edge)),
        child: Text(status.label, style: T.tiny.copyWith(color: fg, fontWeight: FontWeight.w700)),
      ),
    );
  }
}

/// The app's theme with [brand] where controls take the app's green (buttons, chips, spinners).
ThemeData brandTheme(BuildContext context, Brand brand) {
  final t = Theme.of(context);
  return t.copyWith(
    colorScheme: t.colorScheme.copyWith(
      primary: brand.accent,
      onPrimary: brand.on,
      secondary: brand.accent,
      onSecondary: brand.on,
      secondaryContainer: brand.solid(0.2),
      onSecondaryContainer: brand.hi,
      tertiary: brand.accent,
    ),
    progressIndicatorTheme: t.progressIndicatorTheme.copyWith(color: brand.accent),
  );
}

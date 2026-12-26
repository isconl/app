/// BI26122186 (Sconl, 21 Dec 2026): "let us have the other q products uis, in the app, to use the product's colors, like
/// deck to use deck's colors, float to be green... and while we have the 'beta' pill, we shall have other pills".
///
/// The colours are sail's brand registry (`ui/brands/brands.json`), dark theme, copied here because the phone cannot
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

  // BI26122543 (25 Dec 2026): the other product spaces. iris is QTrue's decided colour, ember is sail's.
  static const qtrue = Brand(accent: Color(0xFF9B8CFF), hi: Color(0xFFB8ADFF), lo: Color(0xFF7566E0), on: Color(0xFF0B0C0E));
  static const sail = Brand(accent: Color(0xFFFD8453), hi: Color(0xFFFFA279), lo: Color(0xFFD9673A), on: Color(0xFF0B0C0E));
  static const slate = Brand(accent: Color(0xFFBBC5D1), hi: Color(0xFFD3DBE6), lo: Color(0xFF969FAB), on: Color(0xFF0B0C0E));
  static const hold = Brand(accent: Color(0xFF58A6FF), hi: Color(0xFF8CC2FF), lo: Color(0xFF3A7FCC), on: Color(0xFF0B0C0E));

  /// Float is green by Sconl's word: the app's own green, named so its views read a brand like the others.
  static const float = Brand(accent: C.green, hi: C.greenBright, lo: C.greenDim, on: C.textInverse);
}

/// Which brand a space wears, by the id it passes to `SpaceView`. QFloat (`ledger`) is absent because its colour is the
/// app's green, which is what a space with no entry wears.
const Map<String, Brand> spaceBrands = {'tide': Brand.tide, 'deck': Brand.deck};

/// BI26122543 (Sconl, 25 Dec 2026): the header's buttons "to have the product's color... fix this for buttons in this
/// place only". What the label row wears: the space's name, its pill and its (at most three) buttons. A space that is
/// not a product wears the app's green.
const Map<String, Brand> _headerBrands = {
  ...spaceBrands,
  'slate': Brand.slate,
  'hold': Brand.hold,
  'ledger': Brand.float,
  'sail': Brand.sail,
  'beau': Brand.beau,
  'qtrue': Brand.qtrue,
};
Brand headerBrandOf(String space) => _headerBrands[space] ?? Brand.float;

/// The one pill a space wears.
enum ProductStatus {
  owner('Owner'),
  soon('Soon');

  const ProductStatus(this.label);
  final String label;
}

/// BI26122691 (Sconl, 26 Dec 2026): in this app, which is his own, every one of his tools reads Owner in place of Beta or
/// Pro; the public sites and the other shells keep theirs. QTrue is Soon until its first stage is live: today only a
/// holding page answers there. A space with no entry shows no pill.
const Map<String, ProductStatus> spaceStatuses = {
  'tide': ProductStatus.owner,
  'deck': ProductStatus.owner,
  'slate': ProductStatus.owner,
  'hold': ProductStatus.owner,
  'ledger': ProductStatus.owner,
  'sail': ProductStatus.owner,
  'beau': ProductStatus.owner,
  'cove': ProductStatus.owner,
  'qtrue': ProductStatus.soon,
};

/// The one status pill, in the shape sail's Pro pill is drawn to (BV26122691): small capitals inside a hairline of the
/// product's own gradient, no icon, no movement. Soon is quiet and flat.
class StatusPill extends StatelessWidget {
  const StatusPill(this.status, {super.key, this.brand = Brand.float});
  final ProductStatus status;
  final Brand brand;

  @override
  Widget build(BuildContext context) {
    final owner = status == ProductStatus.owner;
    return Semantics(
      label: status.label,
      excludeSemantics: true,
      child: Container(
        key: Key('status-pill-${status.name}'),
        padding: const EdgeInsets.all(1),
        decoration: BoxDecoration(color: owner ? null : C.border, gradient: owner ? brand.grad : null, borderRadius: BorderRadius.circular(99)),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: owner ? brand.solid(0.12) : C.surface, borderRadius: BorderRadius.circular(99)),
          child: Text(status.label,
              // BI26122685 (Sconl, 26 Dec 2026): "Owner", the first letter only in capitals.
              style: T.tiny.copyWith(fontSize: 10.5, letterSpacing: 0.2, color: owner ? brand.hi : C.text3, fontWeight: FontWeight.w700)),
        ),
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

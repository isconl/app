/// BI26122186 (Sconl, 21 Dec 2026): "let us have the other q products uis, in the app, to use the product's colors, like
/// deck to use deck's colors, float to be green... and while we have the 'beta' pill, we shall have other pills".
///
/// The colours are sail's brand registry (`ui/brands/brands.json`), dark theme, copied here because the phone cannot
/// read a web stylesheet. Change them there first, then here (last copied from sail 0.1.110). A space with no entry keeps the app's own green.
library;

import 'package:flutter/material.dart';

import '../theme.dart';

class Brand {
  const Brand({required this.accent, required this.hi, required this.lo, required this.on, this.flat = false});
  final Color accent, hi, lo;

  /// Text and icons on a fill of [accent].
  final Color on;

  /// QTrue has no gradient.
  final bool flat;

  /// 135 degrees: hi, accent at 52%, lo (brand colours canon, 27 Dec 2026).
  LinearGradient get grad => LinearGradient(
      begin: Alignment.topLeft, end: Alignment.bottomRight, colors: flat ? [accent, accent, accent] : [hi, accent, lo], stops: const [0, 0.52, 1]);
  Color tint([double a = 0.14]) => accent.withValues(alpha: a);

  /// A solid tint over the panel colour, for floating things nothing may show through (the rail).
  Color solid(double a) => Color.alphaBlend(accent.withValues(alpha: a), C.panel);

  static const tide = Brand(accent: Color(0xFF00BBDD), hi: Color(0xFF33CCBB), lo: Color(0xFF0099BB), on: Color(0xFF112222));
  static const deck = Brand(accent: Color(0xFFDDBB66), hi: Color(0xFFEEDD99), lo: Color(0xFFBB8833), on: Color(0xFF0B0C0E));
  static const beau = Brand(accent: Color(0xFFEE7799), hi: Color(0xFFFF99BB), lo: Color(0xFFDD5577), on: Color(0xFFFFFFFF));
  static const qtrue = Brand(accent: Color(0xFF9988FF), hi: Color(0xFFBBAAFF), lo: Color(0xFF7766DD), on: Color(0xFF0B0C0E), flat: true);
  static const sail = Brand(accent: Color(0xFFFF8855), hi: Color(0xFFFF9966), lo: Color(0xFFCC6633), on: Color(0xFF0B0C0E));
  static const slate = Brand(accent: Color(0xFFBBCCDD), hi: Color(0xFFCCDDEE), lo: Color(0xFF8899AA), on: Color(0xFF0B0C0E));
  static const hold = Brand(accent: Color(0xFFBB6622), hi: Color(0xFFDD7733), lo: Color(0xFFAA4400), on: Color(0xFF0B0C0E));
  static const cove = Brand(accent: Color(0xFF2277EE), hi: Color(0xFF3399FF), lo: Color(0xFF0066CC), on: Color(0xFF0B0C0E));
  static const aria = Brand(accent: Color(0xFFFFDD44), hi: Color(0xFFFFDD66), lo: Color(0xFFCCBB44), on: Color(0xFF0B0C0E));
  static const qmint = Brand(accent: Color(0xFF33BB55), hi: Color(0xFF66CC66), lo: Color(0xFF228833), on: Color(0xFF0B0C0E));

  /// The app's own green, for a space that is not a product.
  static const app = Brand(accent: C.green, hi: C.greenBright, lo: C.greenDim, on: C.textInverse);

}

/// Which brand a space's whole view wears, by the id it passes to `SpaceView`. Other spaces keep the app's theme.
const Map<String, Brand> spaceBrands = {'tide': Brand.tide, 'deck': Brand.deck};

/// BI26122543 (Sconl, 25 Dec 2026): the header's buttons "to have the product's color... fix this for buttons in this
/// place only". What the label row wears: the space's name, its pill and its (at most three) buttons. A space that is
/// not a product wears the app's green.
const Map<String, Brand> _headerBrands = {
  ...spaceBrands,
  'slate': Brand.slate,
  'hold': Brand.hold,
  'ledger': Brand.qmint,
  'cove': Brand.cove,
  'aria': Brand.aria,
  'sail': Brand.sail,
  'beau': Brand.beau,
  'qtrue': Brand.qtrue,
};
Brand headerBrandOf(String space) => _headerBrands[space] ?? Brand.app;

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
  const StatusPill(this.status, {super.key, this.brand = Brand.qmint});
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

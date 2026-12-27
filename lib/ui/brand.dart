/// BI26122186 (Sconl, 21 Dec 2026): "let us have the other q products uis, in the app, to use the product's colors, like
/// deck to use deck's colors, float to be green... and while we have the 'beta' pill, we shall have other pills".
///
/// The colours come from sail's brand registry through tool/gen_brands.py (BI26122709). A space with no entry keeps
/// the app's own green.
library;

import 'package:flutter/material.dart';
import 'package:kit_apps/kit_apps.dart';

import '../theme.dart';

class Brand {
  const Brand({required this.accent, required this.hi, required this.lo, required this.on});
  final Color accent, hi, lo;

  /// Text and icons on a fill of [accent].
  final Color on;

  /// 135 degrees: hi, accent at 52%, lo (brand colours canon, 27 Dec 2026).
  LinearGradient get grad => LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [hi, accent, lo], stops: const [0, 0.52, 1]);
  Color tint([double a = 0.14]) => accent.withValues(alpha: a);

  /// A solid tint over the panel colour, for floating things nothing may show through (the rail).
  Color solid(double a) => Color.alphaBlend(accent.withValues(alpha: a), C.panel);

  static const tide = Brand(accent: tideAccent, hi: tideHi, lo: tideLo, on: tideOn);
  static const deck = Brand(accent: deckAccent, hi: deckHi, lo: deckLo, on: deckOn);
  static const beau = Brand(accent: beauAccent, hi: beauHi, lo: beauLo, on: beauOn);
  static const qtrue = Brand(accent: qtrueAccent, hi: qtrueHi, lo: qtrueLo, on: qtrueOn);
  static const sail = Brand(accent: sailAccent, hi: sailHi, lo: sailLo, on: sailOn);
  static const slate = Brand(accent: slateAccent, hi: slateHi, lo: slateLo, on: slateOn);
  static const hold = Brand(accent: holdAccent, hi: holdHi, lo: holdLo, on: holdOn);
  static const cove = Brand(accent: coveAccent, hi: coveHi, lo: coveLo, on: coveOn);
  static const aria = Brand(accent: ariaAccent, hi: ariaHi, lo: ariaLo, on: ariaOn);
  static const qmint = Brand(accent: qmintAccent, hi: qmintHi, lo: qmintLo, on: qmintOn);
  static const zest = Brand(accent: zestAccent, hi: zestHi, lo: zestLo, on: zestOn);
  static const xrope = Brand(accent: xropeAccent, hi: xropeHi, lo: xropeLo, on: xropeOn);
  static const xkeel = Brand(accent: xkeelAccent, hi: xkeelHi, lo: xkeelLo, on: xkeelOn);
  static const qprow = Brand(accent: qprowAccent, hi: qprowHi, lo: qprowLo, on: qprowOn);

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
  'projects-platform': Brand.xkeel,
  'projects-product': Brand.qprow,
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
    // Gradients are the default: a filled button in a product's view wears it.
    filledButtonTheme: FilledButtonThemeData(
      style: (t.filledButtonTheme.style ?? const ButtonStyle()).copyWith(
        foregroundColor: WidgetStatePropertyAll(brand.on),
        backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
        backgroundBuilder: (context, states, child) => Ink(
          decoration: BoxDecoration(gradient: states.contains(WidgetState.disabled) ? null : brand.grad, color: states.contains(WidgetState.disabled) ? C.surface : null),
          child: child,
        ),
      ),
    ),
    progressIndicatorTheme: t.progressIndicatorTheme.copyWith(color: brand.accent),
  );
}

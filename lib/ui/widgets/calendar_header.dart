/// BI26122663 (Sconl, 25 Dec 2026): "Let the toggles in the calendar grid be squircle, and the header there with the
/// cycle and day and the chevron arrows and the toggles, improve the aesthetics, make it more beautiful".
///
/// The one header above both calendar grids: where he is, read first and centred between its two arrows, then the grid's
/// switches with Today at their right.
library;

import 'package:flutter/material.dart';

import '../../theme.dart';

class CalendarGridHeader extends StatelessWidget {
  const CalendarGridHeader({
    super.key,
    required this.title,
    required this.titleKey,
    required this.keyPrefix,
    this.word = '',
    this.line = '',
    this.onStep,
    required this.onToday,
    required this.todayKey,
    this.toggles = const [],
  });

  /// "Cycle 8 · Day 22", or "December 2026".
  final String title;
  final Key titleKey, todayKey;

  /// Names the arrows: `eq-prev` and `eq-next`.
  final String keyPrefix;

  /// The cycle's word, in green, then the quiet line of dates.
  final String word, line;

  /// -1 or 1. Null where there is nothing to step through; the title stays centred.
  final void Function(int)? onStep;
  final VoidCallback onToday;
  final List<Widget> toggles;

  static const touch = 44.0;

  Widget _arrow(String key, IconData icon, String tip, int by) => onStep == null
      ? const SizedBox(width: touch, height: touch)
      : IconButton(
          key: Key('$keyPrefix-$key'),
          tooltip: tip,
          constraints: const BoxConstraints.tightFor(width: touch, height: touch),
          padding: EdgeInsets.zero,
          style: IconButton.styleFrom(shape: Sz.buttonShape, foregroundColor: C.text2),
          icon: Icon(icon, size: 26),
          onPressed: () => onStep!(by),
        );

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          _arrow('prev', Icons.chevron_left_rounded, 'Earlier', -1),
          Expanded(
            child: Column(children: [
              FittedBox(fit: BoxFit.scaleDown, child: Text(title, key: titleKey, maxLines: 1, style: T.headline.copyWith(fontSize: 21, height: 1.2, fontWeight: FontWeight.w700, color: C.text))),
              if (word.isNotEmpty || line.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text.rich(
                    TextSpan(children: [
                      if (word.isNotEmpty) TextSpan(text: word, style: const TextStyle(color: C.greenBright, fontWeight: FontWeight.w600)),
                      if (word.isNotEmpty && line.isNotEmpty) const TextSpan(text: '  ·  '),
                      TextSpan(text: line),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: T.small.copyWith(color: C.text3),
                  ),
                ),
            ]),
          ),
          _arrow('next', Icons.chevron_right_rounded, 'Later', 1),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          ...toggles,
          const Spacer(),
          TextButton(
            key: todayKey,
            style: TextButton.styleFrom(minimumSize: const Size(touch, touch), padding: const EdgeInsets.symmetric(horizontal: 12)),
            onPressed: onToday,
            child: Text('Today', textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3)),
          ),
        ]),
      ]);
}

/// One switch of the grid: a squircle in the app's button corner, quiet until it is on. 40 px drawn, 44 to touch.
class EqIconToggle extends StatelessWidget {
  const EqIconToggle({super.key, required this.icon, required this.tip, required this.on, required this.onTap});
  final IconData icon;
  final String tip;
  final bool on;
  final VoidCallback? onTap;

  static const shape = RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(Sz.rButton)));

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tip,
        child: Semantics(
          button: true,
          toggled: on,
          label: tip,
          excludeSemantics: true,
          onTap: onTap,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: SizedBox(
              width: CalendarGridHeader.touch,
              height: CalendarGridHeader.touch,
              child: Center(
                child: AnimatedContainer(
                  duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 180),
                  width: 40,
                  height: 40,
                  decoration: ShapeDecoration(color: on ? NavTint.bg : Colors.transparent, shape: shape.copyWith(side: BorderSide(color: on ? NavTint.border : Colors.transparent))),
                  child: Icon(icon, size: 19, color: on ? NavTint.fg : C.text3),
                ),
              ),
            ),
          ),
        ),
      );
}

/// BI26121213: the hub's quick way into (BI26121520: named Revisit, one word, ranked by time spent), the views Sconl opens most, two rows, ranked from his own use on this phone
/// and his other phones (lib/services/quick_nav.dart). Offline by design: the counts live on the phone.
library;

import 'package:flutter/material.dart';

import '../../data/analytics.dart';
import '../../services/quick_nav.dart';
import '../../services/quick_pins.dart';
import '../../theme.dart';
import '../shell.dart' show ShellJump;
import 'common.dart';
import 'quick_pins_menu.dart';
import 'space_header.dart';
import 'space_manifest.dart';

class QuickNavCard extends StatefulWidget {
  const QuickNavCard({super.key, this.days, this.seconds, this.onOpen});

  /// Tests supply the day counts (oldest first); the app reads 30 days of analytics.
  final Future<List<Map<String, int>>> Function()? days;

  /// Tests supply the day timers (oldest first, seconds); the app reads them from the same 30 days.
  final Future<List<Map<String, int>>> Function()? seconds;
  final void Function(QuickNavItem item)? onOpen;

  @override
  State<QuickNavCard> createState() => _QuickNavCardState();
}

class _QuickNavCardState extends State<QuickNavCard> {
  late final Future<List<QuickNavItem>> _items = _load();

  Future<List<QuickNavItem>> _load() async {
    List<Map<String, int>> days, secs;
    try {
      if (widget.days != null) {
        days = await widget.days!();
        secs = widget.seconds != null ? await widget.seconds!() : const [];
      } else {
        final w = (await Analytics.instance.window(30)).days;
        days = [for (final d in w) d.counts];
        secs = [for (final d in w) d.seconds];
      }
    } catch (_) {
      days = const [];
      secs = const [];
    }
    // Enough ranked views to fill every automatic place even when the pins repeat the top of the list.
    return rankQuickNav(days, seconds: secs, max: QuickPins.places + QuickPins.most);
  }

  void _open(QuickNavItem item) {
    if (widget.onOpen != null) return widget.onOpen!(item);
    ShellJump.instance.goSpace(item.space, item.tab);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(listenable: QuickPins.instance, builder: (context, _) => _card(context));
  }

  Widget _card(BuildContext context) {
    return FutureBuilder<List<QuickNavItem>>(
      future: _items,
      builder: (context, snap) {
        final pins = QuickPins.instance.pins;
        final items = snap.hasData ? revisitItems(pins, snap.data!) : pins;
        if (items.isEmpty) return const SizedBox.shrink();
        final half = (items.length / 2).ceil();
        final rows = [items.sublist(0, half), items.sublist(half)];
        return Panel(
          key: const Key('quick-nav'),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.bolt_rounded, size: 15, color: C.green),
              const SizedBox(width: 6),
              Text('REVISIT', style: T.label.copyWith(color: C.text3, letterSpacing: 0.9, fontSize: 10)),
              const Spacer(),
              InkWell(
                key: const Key('revisit-edit'),
                borderRadius: BorderRadius.circular(8),
                onTap: () => showPinsCard(context),
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4), child: Text('Edit pins', style: T.tiny.copyWith(color: C.text3))),
              ),
            ]),
            const SizedBox(height: 10),
            for (var r = 0; r < rows.length; r++)
              if (rows[r].isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(top: r == 0 ? 0 : 8),
                  child: Row(children: [
                    for (var i = 0; i < rows[r].length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(child: _Chip(item: rows[r][i], pinned: r * half + i < pins.length, onTap: () => _open(rows[r][i]))),
                    ],
                    // A short second row keeps the first row's widths.
                    for (var pad = rows[r].length; pad < half; pad++) ...[const SizedBox(width: 8), const Expanded(child: SizedBox())],
                  ]),
                ),
          ]),
        );
      },
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.item, required this.onTap, this.pinned = false});
  final bool pinned;
  final QuickNavItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = spaceTitles[item.space] ?? item.space;
    final icon = spaceTabIcons[item.tab] ?? Icons.arrow_outward_rounded;
    return Semantics(
      button: true,
      label: '$title, ${item.tab}${pinned ? ', pinned' : ''}',
      onTap: onTap,
      onLongPress: () => showPinMenu(context, item.space, item.tab),
      excludeSemantics: true,
      child: Material(
      color: C.surface,
      shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: C.border)),
      child: InkWell(
        key: Key('quick-nav-${item.space}-${item.tab}'),
        customBorder: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(12)),
        onTap: onTap,
        onLongPress: () => showPinMenu(context, item.space, item.tab),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Icon(icon, size: 16, color: C.greenBright),
              const Spacer(),
              if (pinned) const Icon(Icons.push_pin_rounded, key: Key('revisit-pin-mark'), size: 12, color: C.text3),
            ]),
            const SizedBox(height: 6),
            // One text, two lines: the space in light green, the view in bold.
            Text.rich(
              TextSpan(children: [
                TextSpan(text: title, style: T.tiny.copyWith(color: C.greenBright)),
                const TextSpan(text: '\n'),
                TextSpan(text: item.tab, style: T.small.copyWith(color: C.text, fontWeight: FontWeight.w600)),
              ]),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ]),
        ),
      ),
    ));
  }
}

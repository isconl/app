/// BI26122572: the ways to pin a view to Revisit. Hold a Revisit tile, hold a view on the rail or tap the view's name,
/// or open "Edit pins" on the card, which lists every view and is the way in on a wide window.
library;

import 'package:flutter/material.dart';

import '../../services/quick_nav.dart';
import '../../services/quick_pins.dart';
import '../../theme.dart';
import 'centered_card.dart';
import 'common.dart' show toast;
import 'space_header.dart' show spaceTabIcons;
import 'space_manifest.dart';

String _name(String space, String tab) => '${spaceTitles[space] ?? space} · $tab';

Widget _line(String key, IconData icon, String text, VoidCallback? onTap, {String? sub}) => ListTile(
      key: Key(key),
      enabled: onTap != null,
      leading: Icon(icon, size: 20, color: onTap == null ? C.text3 : C.greenBright),
      title: Text(text, style: T.body2),
      subtitle: sub == null ? null : Text(sub, style: T.small.copyWith(color: C.text3)),
      onTap: onTap,
    );

Widget _card(String title, List<Widget> children) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(8, 18, 8, 12),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Text(title, style: T.title)),
        ...children,
      ]),
    );

/// Pins [space]/[tab]; with six pinned already it asks which one to swap.
Future<void> pinView(BuildContext context, String space, String tab) async {
  final pins = QuickPins.instance;
  if (pins.pin(space, tab)) {
    toast(context, '${_name(space, tab)} is pinned to Revisit.');
    return;
  }
  if (!pins.full) return;
  await showCenteredCard<void>(
    context: context,
    builder: (ctx) => _card('Six pins is the most', [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Text('Pick one to swap for ${_name(space, tab)}.', style: T.small.copyWith(color: C.text2)),
      ),
      for (final p in pins.pins)
        _line('pin-swap-${p.space}-${p.tab}', Icons.swap_horiz_rounded, _name(p.space, p.tab), () {
          pins.replace(p, space, tab);
          Navigator.pop(ctx);
        }),
    ]),
  );
}

/// The menu for one view: Pin, or Unpin and Move when it is pinned.
Future<void> showPinMenu(BuildContext context, String space, String tab) async {
  if (!spaceViewExists(space, tab)) return;
  final pins = QuickPins.instance;
  await showCenteredCard<void>(
    context: context,
    builder: (ctx) => ListenableBuilder(
      listenable: pins,
      builder: (_, _) {
        final all = pins.pins;
        final at = all.indexWhere((p) => p.space == space && p.tab == tab);
        return _card(_name(space, tab), [
          if (at < 0)
            _line('pin-add', Icons.push_pin_outlined, 'Pin to Revisit', () {
              Navigator.pop(ctx);
              pinView(context, space, tab);
            })
          else ...[
            _line('pin-earlier', Icons.arrow_upward_rounded, 'Move earlier', at == 0 ? null : () => pins.move(space, tab, -1), sub: 'Place ${at + 1} of ${all.length}'),
            _line('pin-later', Icons.arrow_downward_rounded, 'Move later', at == all.length - 1 ? null : () => pins.move(space, tab, 1)),
            _line('pin-remove', Icons.push_pin_rounded, 'Unpin from Revisit', () {
              pins.unpin(space, tab);
              Navigator.pop(ctx);
            }),
          ],
        ]);
      },
    ),
  );
}

/// Every pin, to drag into order or take off, and every view there is to pin.
Future<void> showPinsCard(BuildContext context) => showCenteredCard<void>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: QuickPins.instance,
        builder: (_, _) {
          final pins = QuickPins.instance;
          final all = pins.pins;
          return _card('Pinned in Revisit', [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Up to six, first in the row. The other places fill themselves from what you use most.', style: T.small.copyWith(color: C.text2)),
            ),
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              onReorderItem: (from, to) => pins.move(all[from].space, all[from].tab, to - from),
              children: [
                for (final QuickNavItem p in all)
                  ListTile(
                    key: Key('pinned-${p.space}-${p.tab}'),
                    leading: Icon(spaceTabIcons[p.tab] ?? Icons.push_pin_rounded, size: 20, color: C.greenBright),
                    title: Text(_name(p.space, p.tab), style: T.body2),
                    trailing: Padding(
                      padding: const EdgeInsets.only(right: 24), // clear of the desktop drag handle
                      child: IconButton(tooltip: 'Unpin', icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => pins.unpin(p.space, p.tab)),
                    ),
                  ),
              ],
            ),
            for (final s in pinnableSpaces)
              ExpansionTile(
                key: Key('pin-space-$s'),
                shape: const Border(),
                title: Text(spaceTitles[s] ?? s, style: T.body2),
                children: [
                  for (final v in spaceViewsOf(s))
                    ListTile(
                      key: Key('pin-view-$s-$v'),
                      dense: true,
                      contentPadding: const EdgeInsets.only(left: 32, right: 16),
                      title: Text(v, style: T.small),
                      trailing: Icon(pins.isPinned(s, v) ? Icons.push_pin_rounded : Icons.push_pin_outlined, size: 18, color: pins.isPinned(s, v) ? C.greenBright : C.text3),
                      onTap: () => pins.isPinned(s, v) ? pins.unpin(s, v) : pinView(ctx, s, v),
                    ),
                ],
              ),
          ]);
        },
      ),
    );

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../theme.dart';
import 'common.dart' show ViewFab;

/// One labelled action in a [SpeedDial].
class SpeedDialAction {
  const SpeedDialAction({required this.icon, required this.label, required this.onTap, required this.key, this.busy = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Key key;

  /// A spinner on the button while its job runs (the SMS import).
  final bool busy;
}

/// BI26121105 (Sconl, 11 Dec 2026, on QFloat: "the fab to be designed well with four secondary fabs ... think through
/// the interaction of the fab with the rail"). The space's own button sits on the logo button's centre line, one slot
/// above it ([ViewFab.right], [ViewFab.bottom]), so the two never overlap whether the bottom bar or the side rail is
/// showing. Tapping it fans out the space's actions upward with their labels on the left, over a dimmed page that
/// closes the fan when tapped. The logo's own fan keeps notes and chat; this one holds only the space's own work.
class SpeedDial extends StatefulWidget {
  const SpeedDial({super.key, required this.actions, this.icon = Icons.add_rounded, this.tooltip = 'Actions'});
  final List<SpeedDialAction> actions;
  final IconData icon;
  final String tooltip;

  @override
  State<SpeedDial> createState() => _SpeedDialState();
}

class _SpeedDialState extends State<SpeedDial> with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 200));
  bool _open = false;

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  void _toggle() {
    HapticFeedback.selectionClick();
    setState(() => _open = !_open);
    _open ? _anim.forward() : _anim.reverse();
  }

  void _run(SpeedDialAction a) {
    if (a.busy) return;
    _toggle();
    a.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final busy = widget.actions.any((a) => a.busy);
    return Stack(children: [
      if (_open)
        Positioned.fill(
          child: GestureDetector(
            key: const Key('speed-dial-scrim'),
            behavior: HitTestBehavior.opaque,
            onTap: _toggle,
            child: FadeTransition(opacity: _anim, child: ColoredBox(color: C.bg.withValues(alpha: 0.72))),
          ),
        ),
      Positioned(
        right: ViewFab.right,
        bottom: ViewFab.bottom,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (_open)
              for (var i = widget.actions.length - 1; i >= 0; i--)
                FadeTransition(
                  opacity: _anim,
                  child: SlideTransition(
                    position: Tween(begin: Offset(0, 0.3 + i * 0.1), end: Offset.zero)
                        .animate(CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic)),
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _ActionRow(action: widget.actions[i], onTap: () => _run(widget.actions[i])),
                    ),
                  ),
                ),
            FloatingActionButton.small(
              key: const Key('speed-dial-main'),
              heroTag: 'speed-dial-${widget.tooltip}',
              tooltip: _open ? 'Close' : widget.tooltip,
              backgroundColor: _open ? C.green : NavTint.fabBg,
              foregroundColor: _open ? C.textInverse : NavTint.fg,
              shape: const CircleBorder(),
              onPressed: _toggle,
              child: busy && !_open
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: NavTint.fg))
                  : RotationTransition(
                      turns: Tween(begin: 0.0, end: 0.125).animate(_anim),
                      child: Icon(widget.icon, size: 20),
                    ),
            ),
          ],
        ),
      ),
    ]);
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({required this.action, required this.onTap});
  final SpeedDialAction action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(10), border: Border.all(color: C.border)),
          child: Text(action.label, style: T.small),
        ),
      ),
      const SizedBox(width: 10),
      FloatingActionButton.small(
        key: action.key,
        heroTag: 'speed-dial-${action.label}',
        tooltip: action.label,
        backgroundColor: NavTint.fabBg,
        foregroundColor: NavTint.fg,
        shape: const CircleBorder(),
        onPressed: action.busy ? null : onTap,
        child: action.busy
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: NavTint.fg))
            : Icon(action.icon, size: 18),
      ),
    ]);
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_scope.dart';
import '../../data/store.dart';
import 'offline_banner.dart';
import '../../theme.dart';
import 'package:isconl/ui/widgets/centered_card.dart';
import 'global_fab.dart';
import '../../data/app_errors.dart';

/// 1px-bordered panel card - the dashboard's base surface.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(Sz.pad),
    this.onTap,
    this.onLongPress,
    this.color = C.panel,
    this.borderColor = C.border,
    this.margin = EdgeInsets.zero,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color color;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    final body = Padding(padding: padding, child: child);
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: color,
        border: Border.all(color: borderColor),
        borderRadius: BorderRadius.circular(Sz.rMd),
        boxShadow: const [
          BoxShadow(
              color: Color(0x66000000), blurRadius: 3, offset: Offset(0, 1)),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap == null && onLongPress == null
          ? body
          : Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onTap == null
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        onTap!();
                      },
                onLongPress: onLongPress,
                child: body,
              ),
            ),
    );
  }
}

/// Uppercase micro-label used for section headers (nav-group style).
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing, this.padding});
  final String text;
  final Widget? trailing;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding ?? const EdgeInsets.fromLTRB(2, 18, 2, 8),
      child: Row(
        children: [
          Text(text.toUpperCase(), style: T.label),
          if (trailing != null) ...[const Spacer(), trailing!],
        ],
      ),
    );
  }
}

/// Small mono badge (counts, IDs, statuses).
class Badge2 extends StatelessWidget {
  const Badge2(this.text,
      {super.key,
      this.color = C.surface,
      this.textColor = C.text2,
      this.borderColor});
  final String text;
  final Color color;
  final Color textColor;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(10),
        border: borderColor == null ? null : Border.all(color: borderColor!),
      ),
      child: Text(text,
          style: T.monoSmall.copyWith(
              color: textColor, fontWeight: FontWeight.w500, fontSize: 10.5)),
    );
  }
}

/// 6px status dot; glows when [glow].
class StatusDot extends StatelessWidget {
  const StatusDot(this.color, {super.key, this.glow = false, this.size = 7});
  final Color color;
  final bool glow;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: glow
            ? [BoxShadow(color: C.greenGlow, blurRadius: 6, spreadRadius: 1)]
            : null,
      ),
    );
  }
}

/// Selectable pill chip row item.
/// BI26122664 (Sconl, 25 Dec 2026): "let us have all such occurances consistent". The one choice in a row of choices, in
/// the app's button corner. Every subtab, filter and range that is not a [SegmentedButton] or a chip is one of these.
class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, this.selected = false, this.onTap, this.color, this.stateColor, this.icon, this.trailing, this.fill = false});
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final Color? color;

  /// BI26100538: when set, a selected pill is drawn entirely in this colour (border, tint and label),
  /// as the Opened, Learning and Done chips are. Left null, the pill keeps its green selected look.
  final Color? stateColor;
  final IconData? icon, trailing;

  /// Takes the width it is given, its label in the middle: a row of equal choices.
  final bool fill;

  static const radius = BorderRadius.all(Radius.circular(Sz.rButton));
  static const padding = EdgeInsets.symmetric(horizontal: 12, vertical: 8);

  @override
  Widget build(BuildContext context) {
    final state = selected ? stateColor : null;
    final ink = state ?? (selected ? C.greenBright : C.text2);
    final text = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: ink, fontWeight: selected ? FontWeight.w600 : FontWeight.w400));
    final box = AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: fill ? const EdgeInsets.symmetric(horizontal: 4, vertical: 8) : padding,
      decoration: BoxDecoration(
        color: state?.withValues(alpha: 0.14) ?? (selected ? C.greenBg : C.surface),
        borderRadius: radius,
        border: Border.all(color: state ?? (selected ? (stateColor ?? color ?? C.green) : C.border)),
      ),
      child: icon == null && trailing == null
          ? (fill ? Center(heightFactor: 1, child: FittedBox(fit: BoxFit.scaleDown, child: text)) : text)
          : Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Icon(icon, size: 15, color: ink), const SizedBox(width: 6)],
              Flexible(child: text),
              if (trailing != null) ...[const SizedBox(width: 2), Icon(trailing, size: 16, color: ink)],
            ]),
    );
    if (onTap == null) return box;
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap!();
        },
        child: box,
      ),
    );
  }
}

/// Empty states teach (constitution 5.2).
class EmptyState extends StatelessWidget {
  const EmptyState(this.title, this.hint, {super.key, this.icon});
  final String title;
  final String hint;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon ?? Icons.check_circle_outline_rounded,
                size: 34, color: C.text3.withValues(alpha: 0.6)),
            const SizedBox(height: 12),
            Text(title,
                style: T.w600(T.body2.copyWith(color: C.text2)),
                textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(hint,
                style: T.small.copyWith(color: C.text3),
                textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

/// 14px dashboard spinner: border ring with a green top arc.
class MiniSpinner extends StatefulWidget {
  const MiniSpinner({super.key, this.size = 14});
  final double size;

  @override
  State<MiniSpinner> createState() => _MiniSpinnerState();
}

class _MiniSpinnerState extends State<MiniSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 700))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(
      turns: _c,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: const CircularProgressIndicator(
          strokeWidth: 2,
          color: C.green,
          backgroundColor: C.border,
        ),
      ),
    );
  }
}

/// An inline load error. BI26121241 (Sconl, 12 Dec 2026): errors no longer draw a red panel across the view; each
/// one reports to [AppErrors], the app bar's cloud turns red, and the sync sheet lists it with its Retry. "offline"
/// draws nothing either: the cloud already shows it.
class ErrorRetry extends StatefulWidget {
  const ErrorRetry(this.message, {super.key, this.onRetry});
  final String message;
  final VoidCallback? onRetry;

  @override
  State<ErrorRetry> createState() => _ErrorRetryState();
}

class _ErrorRetryState extends State<ErrorRetry> {
  final _owner = Object();

  void _report() {
    if (widget.message == 'offline') {
      AppErrors.instance.clear(_owner);
    } else {
      AppErrors.instance.report(_owner, widget.message, retry: widget.onRetry);
    }
  }

  @override
  void initState() {
    super.initState();
    _report();
  }

  @override
  void didUpdateWidget(covariant ErrorRetry old) {
    super.didUpdateWidget(old);
    _report();
  }

  @override
  void dispose() {
    AppErrors.instance.clear(_owner);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.shrink(key: Key('error-in-cloud:${widget.message}'));
}

/// Key-value row used inside cards.
class KvRow extends StatelessWidget {
  const KvRow(this.k, this.v, {super.key, this.vColor, this.mono = false});
  final String k;
  final String v;
  final Color? vColor;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
              width: 110,
              child: Text(k, style: T.small.copyWith(color: C.text3))),
          Expanded(
            child: Text(
              v.isEmpty ? '-' : v,
              style: mono
                  ? T.mono.copyWith(color: vColor ?? C.text2)
                  : T.small.copyWith(color: vColor ?? C.text),
            ),
          ),
        ],
      ),
    );
  }
}

/// Standard scrollable view body: cache-first snapshot with pull-to-refresh.
class SnapshotView extends StatefulWidget {
  const SnapshotView({
    super.key,
    required this.snapshot,
    required this.builder,
    this.empty,
    this.padding = const EdgeInsets.fromLTRB(14, 10, 14, 96),
    this.controller,
  });

  final Snapshot snapshot;
  final Widget Function(BuildContext context, dynamic data) builder;
  final Widget? empty;
  final EdgeInsetsGeometry padding;

  /// Supplied when the caller needs the scroll offset - the reader uses it to
  /// drive its progress line.
  final ScrollController? controller;

  @override
  State<SnapshotView> createState() => _SnapshotViewState();
}

class _SnapshotViewState extends State<SnapshotView> {
  @override
  void initState() {
    super.initState();
    widget.snapshot.hydrate().then((_) {
      if (mounted && widget.snapshot.value == null) {
        widget.snapshot.refresh();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.maybeOf(context);
    return ListenableBuilder(
      listenable: widget.snapshot,
      builder: (context, _) {
        final snap = widget.snapshot;
        return RefreshIndicator(
          // BI26121632: a pull always asks the server, even for a space it did not serve at the last check.
          onRefresh: () => snap.refresh(cold: snap.notServed),
          color: C.green,
          backgroundColor: C.surface,
          child: snap.value == null
              ? ListView(
                  controller: widget.controller,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: widget.padding,
                  children: [
                    if (services != null) OfflineBanner(services: services),
                    if (snap.loading)
                      const Padding(
                        padding: EdgeInsets.only(top: 120),
                        child: Center(child: MiniSpinner(size: 22)),
                      )
                    else if (snap.error != null && snap.error != 'offline')
                      ErrorRetry(snap.error!, onRetry: () => snap.refresh())
                    else if (snap.notServed)
                      // BI26121632: a server that lacks the route is not an empty shelf.
                      const EmptyState('Not on this server yet',
                          'Your server needs an update before this can load. Pull down to check again.',
                          icon: Icons.cloud_off_rounded)
                    else
                      widget.empty ??
                          const EmptyState('Nothing here yet',
                              'Pull down to sync from the agent.'),
                  ],
                )
              : SingleChildScrollView(
                  controller: widget.controller,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: widget.padding,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (services != null) OfflineBanner(services: services),
                      if (snap.error != null && snap.error != 'offline')
                        ErrorRetry(snap.error!,
                            onRetry: () => snap.refresh()),
                      widget.builder(context, snap.value),
                    ],
                  ),
                ),
        );
      },
    );
  }
}

/// Centered card for forms (BI26112905); keyboard-safe, thumb-first.
Future<R?> showFormSheet<R>(
  BuildContext context, {
  required String title,
  required Widget Function(BuildContext) builder,
}) {
  return showCenteredCard<R>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.panel,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(Sz.rXl)),
      side: BorderSide(color: C.border),
    ),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: C.borderMid,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Text(title, style: T.title),
              const SizedBox(height: 14),
              builder(ctx),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Confirmation dialog for destructive / gated actions.
Future<bool> confirmDialog(BuildContext context, String title, String body,
    {String action = 'Confirm', bool destructive = false}) async {
  final res = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title, style: T.title),
      content: Text(body, style: T.body2),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text('Cancel', style: T.body2.copyWith(color: C.text3)),
        ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(backgroundColor: C.red)
              : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return res ?? false;
}

void toast(BuildContext context, String message, {bool error = false}) {
  // BI26121603: the app's one alert: a tinted icon disc, the message, and the shared floating style from the theme.
  final tone = error ? C.red : C.greenBright;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(color: tone.withValues(alpha: 0.16), shape: BoxShape.circle),
            child: Icon(error ? Icons.error_outline_rounded : Icons.check_rounded, size: 16, color: tone),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(message)),
        ],
      ),
      duration: Duration(seconds: error ? 5 : 3),
    ));
}

/// Labelled text field with the dashboard's input styling.
class Field extends StatelessWidget {
  const Field({
    super.key,
    required this.label,
    this.controller,
    this.hint,
    this.maxLines = 1,
    this.keyboardType,
    this.autofocus = false,
    this.obscure = false,
    this.onSubmitted,
  });

  final String label;
  final TextEditingController? controller;
  final String? hint;
  final int maxLines;
  final TextInputType? keyboardType;
  final bool autofocus;
  final bool obscure;
  final void Function(String)? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(label.toUpperCase(),
              style: T.label.copyWith(letterSpacing: 0.6)),
        ),
        TextField(
          controller: controller,
          maxLines: maxLines,
          keyboardType: keyboardType,
          autofocus: autofocus,
          obscureText: obscure,
          style: T.body2.copyWith(color: C.text),
          decoration: InputDecoration(hintText: hint),
          onSubmitted: onSubmitted,
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}

/// Horizontal selector of options (status, priority...).
class Segmented extends StatelessWidget {
  const Segmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.label,
  });

  final List<String> options;
  final String value;
  final void Function(String) onChanged;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(label!.toUpperCase(),
                style: T.label.copyWith(letterSpacing: 0.6)),
          ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final opt in options)
              Pill(opt, selected: opt == value, onTap: () => onChanged(opt)),
          ],
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}

/// Mono-green bordered pill ID badge matching the web console's `.id-badge`.
class IdBadge extends StatelessWidget {
  const IdBadge({super.key, required this.id, this.onTap});

  final String id;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: C.greenBg,
        border: Border.all(color: C.greenDim),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        id,
        style: T.idBadge,
      ),
    );

    if (onTap == null) return badge;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: badge,
    );
  }
}

/// Circular FAB (BI26100122): green ground, textInverse icon. Every floating button in the app is a
/// circle; the theme's floatingActionButtonTheme says the same for raw FloatingActionButtons.
class CircleFab extends StatelessWidget {
  const CircleFab({
    super.key,
    required this.icon,
    required this.onPressed,
    this.heroTag,
    this.tooltip,
    this.backgroundColor = C.green,
    this.foregroundColor = C.textInverse,
  });

  final Widget icon;
  final VoidCallback onPressed;
  final Object? heroTag;
  final String? tooltip;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return FloatingActionButton(
      heroTag: heroTag,
      tooltip: tooltip,
      backgroundColor: backgroundColor,
      foregroundColor: foregroundColor,
      shape: const CircleBorder(),
      onPressed: onPressed,
      child: icon,
    );
  }
}


/// A screen's own add button on a shell tab (PI26100503): small, grey, stacked above the shell's
/// green Assistant button (the one primary on every tab). Views place it with no positioning of
/// their own; put it as a Stack child.
class ViewFab extends StatefulWidget {
  const ViewFab({super.key, required this.icon, required this.tooltip, required this.onPressed, this.slot = 0, this.busy = false, this.fabKey, this.label});

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  /// BI26101810: 0 is the first button above the Assistant; each higher slot stacks one button further up.
  final int slot;

  /// Shows a small spinner in place of the icon (an import or export running).
  final bool busy;
  final Key? fabKey;

  /// Words beside the button in the logo's fan.
  final String? label;

  /// A small button is 40 dp; slots are 10 dp apart.
  static const double slotStep = 50;

  /// Clears the shell's 56dp Assistant button (16dp margin) with a 10dp gap, centred over it. A small button takes
  /// 48 dp with its tap padding, so its centre sits 20 + 24 = 44 dp from the edge, the Assistant's own centre line
  /// (16 + 28). It was 24 until 28 Oct 2026, which put the small buttons 4 dp off that line.
  static const double right = 20;
  static const double bottom = 82;

  @override
  State<ViewFab> createState() => _ViewFabState();
}

/// BI26121212: while the app's one logo button is up, a view's button lives in the logo's fan (one drawer) instead of
/// floating over the others; it joins the fan only while its view is the one on screen. Without the logo button (the
/// desktop shell, tests) it still floats as before.
class _ViewFabState extends State<ViewFab> {
  final _owner = Object();

  bool get _inFan => GlobalFab.instance.shellUp;

  void _register(BuildContext context) {
    final g = GlobalFab.instance;
    final route = ModalRoute.of(context);
    final onScreen = TickerMode.valuesOf(context).enabled && (route == null || route.isCurrent);
    if (!onScreen || widget.busy) {
      g.clearViewButton(_owner);
      return;
    }
    g.setViewButton(
      _owner,
      widget.slot,
      GlobalFabExtra(
        icon: widget.icon,
        tip: widget.tooltip,
        label: widget.label,
        key: widget.fabKey ?? (widget.slot == 0 ? const Key('view-fab') : Key('view-fab-${widget.slot}')),
        onTap: () => widget.onPressed(),
      ),
    );
  }

  @override
  void dispose() {
    GlobalFab.instance.clearViewButton(_owner);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_inFan) {
      _register(context);
      return const Positioned(right: 0, bottom: 0, child: SizedBox.shrink());
    }
    GlobalFab.instance.clearViewButton(_owner);
    return Positioned(
      right: ViewFab.right,
      bottom: ViewFab.bottom + widget.slot * ViewFab.slotStep,
      child: FloatingActionButton.small(
        key: widget.fabKey ?? (widget.slot == 0 ? const Key('view-fab') : Key('view-fab-${widget.slot}')),
        heroTag: 'view-fab-${widget.tooltip}',
        tooltip: widget.tooltip,
        backgroundColor: NavTint.fabBg,
        foregroundColor: NavTint.fg,
        shape: const CircleBorder(),
        onPressed: widget.busy ? null : widget.onPressed,
        child: widget.busy
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: NavTint.fg))
            : Icon(widget.icon, size: 20),
      ),
    );
  }
}

/// One floating action (BI26100405).
class FabAction {
  const FabAction({required this.icon, required this.tooltip, required this.onPressed, this.heroTag, this.selected = false});
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final Object? heroTag;
  /// A switch that is on (the tutor FAB while ask mode is on): a stronger tint and a ring.
  final bool selected;
}

/// The one floating-button pattern: at most ONE primary (green, bottom-right) and any number of
/// secondaries (small, grey, stacked above it on the same right edge). A screen never has two green
/// buttons. Matches the holdings view: add is primary; paste and receipt are secondary.
class FabStack extends StatelessWidget {
  const FabStack({super.key, this.primary, this.secondary = const []});

  final FabAction? primary;
  final List<FabAction> secondary;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < secondary.length; i++) ...[
          FloatingActionButton.small(
            key: Key('fab-secondary-$i'),
            heroTag: secondary[i].heroTag ?? 'fab-secondary-${secondary[i].tooltip}',
            tooltip: secondary[i].tooltip,
            backgroundColor: secondary[i].selected ? NavTint.fabBgOn : NavTint.fabBg,
            foregroundColor: NavTint.fg,
            shape: CircleBorder(side: secondary[i].selected ? const BorderSide(color: NavTint.border) : BorderSide.none),
            onPressed: secondary[i].onPressed,
            child: Icon(secondary[i].icon, size: 18),
          ),
          if (i < secondary.length - 1 || primary != null) const SizedBox(height: 10),
        ],
        if (primary != null)
          CircleFab(
            key: const Key('fab-primary'),
            heroTag: primary!.heroTag ?? 'fab-primary-${primary!.tooltip}',
            tooltip: primary!.tooltip,
            icon: Icon(primary!.icon),
            onPressed: primary!.onPressed,
          ),
      ],
    );
  }
}

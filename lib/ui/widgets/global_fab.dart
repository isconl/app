import 'dart:math' as math;

import '../../services/lights_out.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:flutter/services.dart' show HapticFeedback;

import 'package:video_player/video_player.dart';

import '../../console/card_video.dart';
import '../../theme.dart';
import '../note_spot.dart';
import 'brand.dart' show MonoBrandMark;
import 'note_card.dart';
import 'privacy_veil.dart';

/// 5 Dec 2026 (Sconl's note): the logo button is the one primary floating button, on every view, at any time.
///
/// It lives above the navigator (MaterialApp.builder), so no view can lose it. A tap spins the logo and fans out two
/// buttons above it: a pen for a note (the card knows the view it was opened on, [NoteSpots]) and the agent chat.
/// It steps out of the way over dialogs, sheets and menus, while the keyboard is up, and before sign-in; over the
/// shell it sits above the bottom bar exactly where the Assistant button used to be, so the views' own small buttons
/// ([ViewFab]) still stack on its centre line.
/// One extra button in the logo's fan (BI26120611), stacked between the pen and the chat.
class GlobalFabExtra {
  const GlobalFabExtra({required this.icon, required this.tip, required this.key, required this.onTap, this.selected = false, this.label});
  final IconData icon;

  /// Words shown beside the button while the fan is open (BI26122543); without them it is the icon alone.
  final String? label;
  final String tip;
  final Key key;
  final VoidCallback onTap;

  /// A switch that is on (the tutor while ask mode is on).
  final bool selected;
}

class GlobalFab extends ChangeNotifier {
  GlobalFab._();
  static final instance = GlobalFab._();

  final observer = NoteSpotObserver();

  /// The navigator the overlay opens its cards on.
  GlobalKey<NavigatorState>? navigatorKey;

  /// Set by the shell while it is on screen (after sign-in).
  bool _shellUp = false;
  bool get shellUp => _shellUp;
  set shellUp(bool v) {
    if (_shellUp == v) return;
    _shellUp = v;
    _later();
  }

  /// The shell's bottom bar height, so the button sits above it on the shell's own page.
  double _barHeight = 0;
  set barHeight(double v) {
    if ((_barHeight - v).abs() < 0.5) return;
    _barHeight = v;
    _later();
  }

  /// BI26120611 (Sconl, 6 Dec): a view may add its own small buttons to the fan. The module view is the one that does:
  /// notes, scroll to top, tutor and chat, all four in the logo's fan. [owner] is the view that set them, so a view
  /// that leaves clears only its own.
  List<GlobalFabExtra> _extras = const [];
  Object? _extrasOwner;

  /// BI26121212 (Sconl, 12 Dec 2026): "views ... with their custom secondary fabs, let us have them folded into where
  /// the two notes and chat fabs are so that we just have sort of one drawer". Each [ViewFab] on screen registers its
  /// button here, ordered by its slot, and the fan shows them between the pen and the chat.
  final Map<Object, (int, GlobalFabExtra)> _viewButtons = {};
  void setViewButton(Object owner, int slot, GlobalFabExtra button) {
    final had = _viewButtons[owner];
    _viewButtons[owner] = (slot, button);
    if (had == null || had.$2.icon != button.icon || had.$2.tip != button.tip || had.$2.label != button.label || had.$1 != slot) _later();
  }

  void clearViewButton(Object owner) {
    if (_viewButtons.remove(owner) != null) _later();
  }

  List<GlobalFabExtra> get extras {
    final ends = ScrollEnds.instance.button();
    final view = _viewButtons.values.toList()..sort((a, b) => a.$1.compareTo(b.$1));
    return [?ends, ..._extras, for (final v in view) v.$2];
  }

  /// True while the fan is open; the space rail steps aside then (BI26121212).
  final fanOpen = ValueNotifier<bool>(false);

  /// BI26121236: folds the fan. The shell calls it on every tab and sub-tab switch, so the rail (hidden while the fan
  /// is open) is never left hidden behind a fan he has moved away from.
  void foldFan() => fanOpen.value = false;
  void setExtras(Object owner, List<GlobalFabExtra> extras) {
    _extrasOwner = owner;
    _extras = extras;
    _later();
  }

  void clearExtras(Object owner) {
    if (!identical(_extrasOwner, owner)) return;
    _extrasOwner = null;
    _extras = const [];
    _later();
  }

  /// Opens the chat (set by the shell; the chat card lives with the chat view).
  void Function(BuildContext context)? openChat;

  /// A view can hide the button for a moment (a full-screen video).
  int _hidden = 0;
  void hide() {
    _hidden++;
    _later();
  }

  void show() {
    if (_hidden > 0) _hidden--;
    _later();
  }

  /// Redraws the fan after this frame (ScrollEnds calls it when the list or its direction changes).
  void refresh() => _later();

  bool _scheduled = false;
  void _later() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      notifyListeners();
    });
  }

  double get lift {
    // Every page has the bar (BI26122667) but the full-screen viewers, which are not material pages.
    final top = NoteSpots.instance.stack.whereType<PageRoute<dynamic>>().lastOrNull;
    return top == null || top.isFirst || top is MaterialRouteTransitionMixin ? _barHeight : 0;
  }

  bool get overPopup => NoteSpots.instance.stack.isNotEmpty && NoteSpots.instance.stack.last is PopupRoute;

  bool get visible => _shellUp && _hidden == 0 && !overPopup;

  /// Wraps the app (MaterialApp.builder).
  static Widget wrap(BuildContext context, Widget? child) => ListenableBuilder(
        listenable: CardVideo.instance,
        builder: (context, _) {
          final v = CardVideo.instance;
          final c = v.controller;
          // Picture in picture: the floating window shows the video alone, not the whole app shrunk.
          final pip = v.inPip && c != null && c.value.isInitialized;
          return Stack(children: [
            // BI26121517: the list he last scrolled, anywhere in the app, so the fan's top and bottom button works on it.
            if (child != null)
              Positioned.fill(
                child: NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    ScrollEnds.instance.track(n);
                    return false;
                  },
                  // BI26121515: after the grey time the whole app is drawn in greyscale until wake; any touch counts as
                  // activity for the night's log.
                  child: Listener(
                    onPointerDown: (_) => _touched(),
                    child: ListenableBuilder(
                      listenable: LightsOut.instance,
                      builder: (context, inner) => LightsOut.instance.greyNow
                          ? ColorFiltered(colorFilter: const ColorFilter.matrix(_greyscale), child: inner)
                          : inner!,
                      child: Offstage(offstage: pip, child: child),
                    ),
                  ),
                ),
              ),
            if (pip)
              Positioned.fill(
                child: ColoredBox(
                  color: Colors.black,
                  child: Center(child: AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c))),
                ),
              ),
            if (!pip) const _GlobalFabLayer(),
          ]);
        },
      );
}

const _greyscale = <double>[
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0, 0, 0, 1, 0,
];

DateTime? _lastTouch;
void _touched() {
  final now = DateTime.now();
  if (_lastTouch != null && now.difference(_lastTouch!) < const Duration(minutes: 1)) return;
  _lastTouch = now;
  LightsOut.instance.active(now);
}

class _GlobalFabLayer extends StatefulWidget {
  const _GlobalFabLayer();

  @override
  State<_GlobalFabLayer> createState() => _GlobalFabLayerState();
}

class _GlobalFabLayerState extends State<_GlobalFabLayer> with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  bool _open = false;

  @override
  void initState() {
    super.initState();
    GlobalFab.instance.addListener(_changed);
    GlobalFab.instance.fanOpen.addListener(_fanChanged);
    NoteSpots.instance.addListener(_routes);
  }

  void _fanChanged() {
    if (mounted && _open && !GlobalFab.instance.fanOpen.value) setState(() => _close());
  }

  @override
  void dispose() {
    GlobalFab.instance.removeListener(_changed);
    GlobalFab.instance.fanOpen.removeListener(_fanChanged);
    GlobalFab.instance.fanOpen.value = false;
    NoteSpots.instance.removeListener(_routes);
    _spin.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  int _lastPages = 0;
  int _pages() => NoteSpots.instance.stack.whereType<PageRoute<dynamic>>().length;

  /// Route changes arrive mid-build; redraw after the frame, and fold the fan away when a page or card opens.
  void _routes() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        if (GlobalFab.instance.overPopup || _pages() != _lastPages) _close(animate: false);
        _lastPages = _pages();
      });
    });
  }

  void _toggle() {
    HapticFeedback.lightImpact();
    setState(() => _open = !_open);
    GlobalFab.instance.fanOpen.value = _open;
    // The logo turns a full revolution on every press, forward to open and back to close.
    if (_open) {
      _spin.forward(from: 0);
    } else {
      _spin.reverse(from: 1);
    }
  }

  void _close({bool animate = true}) {
    if (!_open) return;
    _open = false;
    GlobalFab.instance.fanOpen.value = false;
    if (animate) {
      _spin.reverse(from: 1);
    } else {
      _spin.value = 0;
    }
  }

  BuildContext? get _navContext => GlobalFab.instance.navigatorKey?.currentContext;

  void _note() {
    final ctx = _navContext;
    setState(() => _close());
    if (ctx == null) return;
    showNoteCard(ctx, spot: NoteSpots.instance.current());
  }

  void _extra(GlobalFabExtra e) {
    setState(() => _close());
    e.onTap();
  }

  void _chat() {
    final ctx = _navContext;
    setState(() => _close());
    if (ctx == null) return;
    GlobalFab.instance.openChat?.call(ctx);
  }

  @override
  Widget build(BuildContext context) {
    final g = GlobalFab.instance;
    final mq = MediaQuery.of(context);
    final keyboard = mq.viewInsets.bottom > 0;
    final show = g.visible && !keyboard;
    final bottom = 16 + (g.lift > 0 ? g.lift : mq.viewPadding.bottom);
    return Positioned(
      right: 16 + mq.viewPadding.right,
      bottom: bottom,
      child: IgnorePointer(
        ignoring: !show,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 160),
          opacity: show ? 1 : 0,
          child: AnimatedSlide(
            duration: const Duration(milliseconds: 180),
            offset: show ? Offset.zero : const Offset(0, 0.4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // Bottom to top: the pen, any view extras (the module view: scroll to top, tutor), then the chat.
                _mini(g.extras.length + 1, Icons.forum_outlined, 'Chat with the agent', const Key('gfab-chat'), _chat),
                for (var i = g.extras.length - 1; i >= 0; i--)
                  _mini(i + 1, g.extras[i].icon, g.extras[i].tip, g.extras[i].key, () => _extra(g.extras[i]), selected: g.extras[i].selected, label: g.extras[i].label),
                _mini(0, Icons.edit_outlined, 'Take a note', const Key('gfab-note'), _note),
                _primary(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A fanned-out button: index 0 sits just above the logo, 1 above that. They rise and fade in, staggered.
  Widget _mini(int i, IconData icon, String tip, Key key, VoidCallback on, {bool selected = false, String? label}) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      child: !_open
          ? const SizedBox(width: 56)
          : TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: Duration(milliseconds: 200 + i * 70),
              curve: Curves.easeOutBack,
              builder: (_, v, child) => Opacity(
                opacity: v.clamp(0, 1),
                child: Transform.translate(offset: Offset(0, (1 - v) * 18), child: child),
              ),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12, right: 8),
                // Above the navigator there is no Overlay for a tooltip; the label goes to Semantics instead.
                child: Semantics(
                  button: true,
                  label: tip,
                  excludeSemantics: label != null,
                  onTap: label != null ? on : null,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (label != null) ...[
                      Material(
                        color: NavTint.fabBg,
                        borderRadius: BorderRadius.circular(10),
                        elevation: 4,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: on,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            child: Text(label, style: T.small.copyWith(color: NavTint.fg)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Material(
                    key: key,
                    color: selected ? NavTint.fabBgOn : NavTint.fabBg,
                    // BI26120611 (Sconl, 6 Dec): the small buttons carry no thin green outline.
                    shape: const CircleBorder(),
                    elevation: 4,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: on,
                      child: SizedBox(width: 40, height: 40, child: Icon(icon, size: 19, color: NavTint.fg)),
                    ),
                  ),
                  ]),
                ),
              ),
            ),
    );
  }

  Widget _primary() => Semantics(
        button: true,
        label: _open ? 'Close' : 'Notes and chat',
        child: Material(
          key: const Key('gfab-logo'),
          color: C.green,
          shape: const CircleBorder(),
          elevation: 6,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: _toggle,
            // BI26121327: holding the logo shows (or hides again) amounts and private views.
            onLongPress: () {
              HapticFeedback.mediumImpact();
              PrivacyVeil.instance.toggle();
            },
            child: SizedBox(
              width: 56,
              height: 56,
              child: Center(
                child: AnimatedBuilder(
                  animation: _spin,
                  builder: (_, child) => Transform.rotate(
                    angle: Curves.easeInOutCubic.transform(_spin.value) * 2 * math.pi,
                    child: child,
                  ),
                  child: const MonoBrandMark(color: C.textInverse, size: 24),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Reports its child's height after layout (the shell's bottom bar, so the logo button sits above it).
class ReportHeight extends SingleChildRenderObjectWidget {
  const ReportHeight({super.key, required this.onHeight, super.child});
  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) => _ReportHeightBox(onHeight);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) => (renderObject as _ReportHeightBox).onHeight = onHeight;
}

class _ReportHeightBox extends RenderProxyBox {
  _ReportHeightBox(this.onHeight);
  ValueChanged<double> onHeight;
  double? _last;

  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    if (h != _last) {
      _last = h;
      onHeight(h);
    }
  }
}

/// BI26121517 (Sconl, 15 Dec 2026: "wherever we have a long scroll list, let us have the button enabling for scroll to
/// top and scroll to bottom"). Tracks the vertical list he scrolled last, anywhere in the app, and offers one button in
/// the fan: up when he is past the middle, down before it. Only for lists at least two screens long.
class ScrollEnds extends ChangeNotifier {
  ScrollEnds._();
  static final instance = ScrollEnds._();

  ScrollPosition? _pos;
  bool _down = true;

  // BI26121601 (Sconl, 16 Dec 2026: the button "does not scroll in some views"): there was a depth limit of 3, so a
  // list inside a space's rail, a sub-tab and a page view never registered, and a list that had left the screen kept
  // the button pointing at a dead position. Now any vertical list at any depth counts, a short inner list never takes
  // over from a long one, and a position whose list is gone is dropped.
  void track(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return;
    final ctx = n.context;
    if (ctx == null) return;
    final state = Scrollable.maybeOf(ctx);
    final pos = state?.position;
    if (pos == null || !pos.hasContentDimensions || !pos.hasViewportDimension) return;
    if (!identical(pos, _pos) && !_isLong(pos) && _live(_pos) && _long) return;
    final down = pos.pixels < (pos.maxScrollExtent / 2);
    final changed = !identical(pos, _pos) || down != _down;
    _pos = pos;
    _down = down;
    if (changed) GlobalFab.instance.refresh();
  }

  static bool _live(ScrollPosition? p) {
    if (p == null) return false;
    final c = p.context;
    return c is State && (c as State).mounted;
  }

  static bool _isLong(ScrollPosition p) {
    try {
      return p.hasContentDimensions && p.hasViewportDimension && p.maxScrollExtent > p.viewportDimension * 1.5;
    } catch (_) {
      return false;
    }
  }

  bool get _long {
    final p = _pos;
    if (!_live(p)) return false;
    return _isLong(p!);
  }

  GlobalFabExtra? button() {
    if (!_long) return null;
    return GlobalFabExtra(
      icon: _down ? Icons.keyboard_double_arrow_down_rounded : Icons.keyboard_double_arrow_up_rounded,
      tip: _down ? 'Scroll to the bottom' : 'Scroll to the top',
      key: const Key('gfab-ends'),
      onTap: () {
        final p = _pos;
        if (p == null || !_long) return;
        GlobalFab.instance.refresh();
        final to = _down ? p.maxScrollExtent : p.minScrollExtent;
        final ms = (300 + (to - p.pixels).abs() / 20).clamp(300, 900).round();
        p.animateTo(to, duration: Duration(milliseconds: ms), curve: Curves.easeOutCubic);
        _down = !_down;
      },
    );
  }

  @visibleForTesting
  void reset() => _pos = null;
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_scope.dart';
import '../../data/db.dart';
import '../views/learning.dart';

/// BI26101803: the Tracks tab as a deliberate rhythm. In track order: a full-width tile, then two square tiles side by
/// side, then a full-width tile, and so on. A square left on its own at the end stretches to full width.
///
/// Returns each tile's span: 2 is full width, 1 is a half-width square.
List<int> trackSpans(int n) {
  final out = <int>[];
  for (var i = 0; i < n; i++) {
    final pos = i % 3;
    if (pos == 0) {
      out.add(2);
    } else if (pos == 1 && i == n - 1) {
      out.add(2); // a lone square would leave a hole beside it
    } else {
      out.add(1);
    }
  }
  return out;
}

/// BI26121502: the order he dragged the tracks into, by track id. Ids not in it keep the server's order after the
/// ones he placed; ids he placed that are gone are dropped.
List<T> applyTrackOrder<T>(List<T> items, String Function(T) idOf, List<String> saved) {
  final pos = {for (var i = 0; i < saved.length; i++) saved[i]: i};
  final placed = items.where((x) => pos.containsKey(idOf(x))).toList()..sort((a, b) => pos[idOf(a)]!.compareTo(pos[idOf(b)]!));
  return [...placed, ...items.where((x) => !pos.containsKey(idOf(x)))];
}

/// The saved track order, kept on the phone so it survives restarts and works offline.
class TrackOrder extends ChangeNotifier {
  TrackOrder._();
  static final TrackOrder instance = TrackOrder._();

  @visibleForTesting
  TrackOrder.forTesting();

  static const _key = 'ispark.track-order.v1';
  List<String> ids = const [];
  bool _loaded = false;

  Future<void> ensureLoaded(AppDb db) async {
    if (_loaded) return;
    _loaded = true;
    try {
      final v = (await db.getSnapshot(_key))?.$1;
      if (v is Map && v['ids'] is List) {
        ids = [for (final x in v['ids'] as List) x.toString()];
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> set(List<String> order, {AppDb? db}) async {
    ids = List.unmodifiable(order);
    notifyListeners();
    if (db != null) {
      try {
        await db.putSnapshot(_key, {'ids': ids});
      } catch (_) {}
    }
  }
}

/// The tracks laid out in the rhythm above. BI26121502 (Sconl, 14 Dec 2026: "drag and reorder the tracks by long
/// pressing and dragging, the tracks should subtle snap into slots"): a long press lifts a tile; while it is held over
/// another tile the others move to make its slot; on release it settles into place with a small scale and a light tap.
class TrackGrid extends StatefulWidget {
  const TrackGrid({super.key, required this.groups, required this.coursesFor, this.order});

  final List<LearningGroup> groups;
  final List<Map<String, dynamic>> Function(LearningGroup) coursesFor;

  /// Replaced in tests.
  final TrackOrder? order;

  static const double gap = 8;

  @override
  State<TrackGrid> createState() => _TrackGridState();
}

class _TrackGridState extends State<TrackGrid> {
  TrackOrder get _order => widget.order ?? TrackOrder.instance;

  /// The order shown while a tile is being dragged, or null when at rest.
  List<String>? _preview;
  String? _dragging;
  String? _settled;

  AppDb? get _db {
    try {
      return AppScope.of(context).db;
    } catch (_) {
      return null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final db = _db;
    if (db != null && widget.order == null) _order.ensureLoaded(db);
  }

  List<LearningGroup> get _shown {
    final base = applyTrackOrder(widget.groups, (g) => g.id, _order.ids);
    final p = _preview;
    return p == null ? base : applyTrackOrder(base, (g) => g.id, p);
  }

  void _hover(String dragged, String over) {
    final ids = _shown.map((g) => g.id).toList();
    final from = ids.indexOf(dragged), to = ids.indexOf(over);
    if (from < 0 || to < 0 || from == to) return;
    ids.removeAt(from);
    ids.insert(to, dragged);
    HapticFeedback.selectionClick();
    setState(() => _preview = ids);
  }

  void _drop() {
    final ids = _shown.map((g) => g.id).toList();
    final dropped = _dragging;
    setState(() {
      _preview = null;
      _dragging = null;
      _settled = dropped;
    });
    HapticFeedback.lightImpact();
    _order.set(ids, db: _db);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _order,
      builder: (context, _) {
        final groups = _shown;
        final spans = trackSpans(groups.length);
        return LayoutBuilder(builder: (context, c) {
          final full = c.maxWidth;
          final half = (full - TrackGrid.gap) / 2;
          final squareMin = half;
          final wideMin = full / 2.2;

          Widget tile(int i, {required bool wide}) {
            final g = groups[i];
            final card = TrackCard(group: g, courses: widget.coursesFor(g), wide: wide);
            final width = wide ? full : half;
            final settled = _settled == g.id;
            return KeyedSubtree(
              key: Key('track-tile-$i'),
              child: DragTarget<String>(
                onWillAcceptWithDetails: (d) {
                  if (d.data != g.id) _hover(d.data, g.id);
                  return d.data != g.id;
                },
                onAcceptWithDetails: (_) => _drop(),
                builder: (context, _, _) => LongPressDraggable<String>(
                  key: Key('track-drag-${g.id}'),
                  data: g.id,
                  hapticFeedbackOnStart: true,
                  onDragStarted: () => setState(() {
                    _dragging = g.id;
                    _settled = null;
                  }),
                  onDraggableCanceled: (_, _) => _drop(),
                  onDragEnd: (d) {
                    if (_dragging != null) _drop();
                  },
                  feedback: Material(
                    type: MaterialType.transparency,
                    child: Transform.scale(
                      scale: 1.04,
                      child: SizedBox(
                        width: width,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 18, offset: Offset(0, 8))],
                          ),
                          child: card,
                        ),
                      ),
                    ),
                  ),
                  childWhenDragging: Opacity(opacity: 0.25, child: card),
                  // The snap: the tile that just landed eases from a touch larger back to its size.
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey('settle-${g.id}-$settled'),
                    tween: Tween(begin: settled ? 1.035 : 1, end: 1),
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutBack,
                    builder: (context, s, child) => Transform.scale(scale: s, child: child),
                    child: card,
                  ),
                ),
              ),
            );
          }

          final rows = <Widget>[];
          var i = 0;
          while (i < groups.length) {
            if (spans[i] == 2) {
              rows.add(ConstrainedBox(constraints: BoxConstraints(minHeight: wideMin), child: tile(i, wide: true)));
              i += 1;
            } else {
              rows.add(ConstrainedBox(
                constraints: BoxConstraints(minHeight: squareMin),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: tile(i, wide: false)),
                      const SizedBox(width: TrackGrid.gap),
                      Expanded(child: i + 1 < groups.length ? tile(i + 1, wide: false) : const SizedBox.shrink()),
                    ],
                  ),
                ),
              ));
              i += 2;
            }
            if (i < groups.length) rows.add(const SizedBox(height: TrackGrid.gap));
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
        });
      },
    );
  }
}

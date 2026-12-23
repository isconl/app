import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../theme.dart';

/// BI26122359 (Sconl, 23 Dec 2026: "the spacing between the cards/tiles, i need them to be even and consistent, not
/// like the way the revisit tile is touching the today's revenue actions tile"). A stretched column that puts one
/// gap ([Sz.cardGap] by default) between the children that are actually showing. A card that hides itself (a
/// zero-height SizedBox.shrink) takes no gap, so the spacing stays even however many cards are on screen. Cards in a
/// GapColumn carry no bottom margin of their own.
class GapColumn extends MultiChildRenderObjectWidget {
  const GapColumn({super.key, this.gap = Sz.cardGap, required super.children});

  final double gap;

  @override
  RenderGapColumn createRenderObject(BuildContext context) => RenderGapColumn(gap);

  @override
  void updateRenderObject(BuildContext context, RenderGapColumn renderObject) => renderObject.gap = gap;
}

class _GapParentData extends ContainerBoxParentData<RenderBox> {}

class RenderGapColumn extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _GapParentData>, RenderBoxContainerDefaultsMixin<RenderBox, _GapParentData> {
  RenderGapColumn(this._gap);

  double _gap;
  set gap(double v) {
    if (v == _gap) return;
    _gap = v;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _GapParentData) child.parentData = _GapParentData();
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth.isFinite ? constraints.maxWidth : constraints.minWidth;
    final cc = BoxConstraints.tightFor(width: width);
    var y = 0.0;
    var any = false;
    var child = firstChild;
    while (child != null) {
      child.layout(cc, parentUsesSize: true);
      final pd = child.parentData! as _GapParentData;
      if (child.size.height > 0.5) {
        if (any) y += _gap;
        pd.offset = Offset(0, y);
        y += child.size.height;
        any = true;
      } else {
        pd.offset = Offset(0, y);
      }
      child = pd.nextSibling;
    }
    size = constraints.constrain(Size(width, y));
  }

  double _sum(double Function(RenderBox) f) {
    var total = 0.0;
    var n = 0;
    var child = firstChild;
    while (child != null) {
      final h = f(child);
      if (h > 0.5) {
        total += h;
        n++;
      }
      child = (child.parentData! as _GapParentData).nextSibling;
    }
    return total + math.max(0, n - 1) * _gap;
  }

  @override
  double computeMinIntrinsicHeight(double width) => _sum((c) => c.getMinIntrinsicHeight(width));

  @override
  double computeMaxIntrinsicHeight(double width) => _sum((c) => c.getMaxIntrinsicHeight(width));

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => defaultHitTestChildren(result, position: position);
}

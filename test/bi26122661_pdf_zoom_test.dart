// BI26122661 (Sconl, 25 Dec 2026): "I need to be able to pan, and zoom on the drawn pdf's".
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/ui/widgets/pdf_pages.dart';

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');

class _Draw extends PdfDraw {
  _Draw(this.total);
  final int total;
  final parts = <({int page, Rect part, int width, int height})>[];
  @override
  Future<({int total, List<Uint8List> pages})?> draw(String path, {required int first, required int pages, required int width}) async =>
      (total: total, pages: [for (var i = first; i < total && i < first + pages; i++) _png]);
  @override
  Future<Uint8List?> part(String path, {required int page, required Rect part, required int width, required int height}) async {
    parts.add((page: page, part: part, width: width, height: height));
    return _png;
  }
}

void main() {
  Future<_Draw> open(WidgetTester t, {int pages = 45, bool inSheet = false}) async {
    t.view.physicalSize = const Size(780, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final draw = _Draw(pages);
    final view = PdfPages(path: '/x.pdf', draw: draw, name: 'x', failed: (_) => const Text('no'));
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(body: inSheet ? ListView(key: const Key('sheet'), children: [SizedBox(height: 460, child: view), const SizedBox(height: 900)]) : view),
    ));
    await t.pumpAndSettle();
    return draw;
  }

  PdfPagesState state(WidgetTester t) => t.state(find.byType(PdfPages));
  double down(WidgetTester t) => t.widget<ListView>(find.byKey(const Key('x-pdf'))).controller!.offset;
  Rect page(WidgetTester t, int i) => t.getRect(find.byKey(Key('x-page-$i')));

  Future<void> pinch(WidgetTester t, Offset at, double by) async {
    final a = await t.startGesture(at - const Offset(40, 0), pointer: 11);
    final b = await t.startGesture(at + const Offset(40, 0), pointer: 12);
    for (var k = 1; k <= 10; k++) {
      final half = 40 * (1 + (by - 1) * k / 10);
      await a.moveTo(at - Offset(half, 0));
      await b.moveTo(at + Offset(half, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
    await t.pumpAndSettle(const Duration(milliseconds: 50));
    await t.pump(const Duration(milliseconds: 300));
  }

  testWidgets('two fingers zoom, and what was between them stays there', (t) async {
    await open(t);
    const at = Offset(200, 300);
    final before = page(t, 0);
    final fx = (at.dx - before.left) / before.width, fy = (at.dy - before.top) / before.height;
    await pinch(t, at, 3);
    expect(state(t).zoom, closeTo(3, 0.01));
    final after = page(t, 0);
    expect(after.width, closeTo(before.width * 3, 0.1));
    expect(after.left + fx * after.width, closeTo(at.dx, 0.5));
    expect(after.top + fy * after.height, closeTo(at.dy, 0.5));
    expect(find.text('1 of 45  300%'), findsOneWidget);
  });

  testWidgets('at normal size a finger scrolls the pages; zoomed, it moves the page both ways', (t) async {
    await open(t);
    await t.drag(find.byKey(const Key('x-pdf')), const Offset(-120, -300));
    await t.pumpAndSettle();
    expect(down(t), greaterThan(200));
    expect(page(t, 1).left, 12, reason: 'nothing slides sideways at normal size');
    await pinch(t, const Offset(200, 300), 3);
    final y = down(t), x = page(t, 1).left;
    await t.timedDragFrom(const Offset(200, 400), const Offset(-60, -80), const Duration(milliseconds: 1500));
    await t.pumpAndSettle();
    expect(down(t) - y, inInclusiveRange(55, 100));
    expect(x - page(t, 1).left, inInclusiveRange(40, 80));
    await t.fling(find.byType(PdfPages), const Offset(-300, -900), 6000);
    await t.pumpAndSettle();
    expect(state(t).zoom, closeTo(3, 0.01), reason: 'moving never changes the size');
    expect(down(t), greaterThan(y + 900), reason: 'a throw carries on past the finger');
  });

  testWidgets('a pinch still takes hold when one finger was already scrolling', (t) async {
    await open(t);
    final a = await t.startGesture(const Offset(160, 500), pointer: 21);
    for (var i = 0; i < 5; i++) {
      await a.moveBy(const Offset(0, -20));
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(down(t), greaterThan(0));
    final b = await t.startGesture(const Offset(260, 400), pointer: 22);
    await t.pump();
    for (var i = 0; i < 10; i++) {
      await b.moveBy(const Offset(10, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
    await t.pumpAndSettle();
    expect(state(t).zoom, closeTo(2, 0.05));
    await t.pump(const Duration(milliseconds: 300));
  });

  testWidgets('a double tap goes in at that spot and comes back to the full width', (t) async {
    await open(t);
    const at = Offset(300, 200);
    final before = page(t, 0);
    final fx = (at.dx - before.left) / before.width;
    Future<void> twice() async {
      await t.tapAt(at);
      await t.pump(const Duration(milliseconds: 80));
      await t.tapAt(at);
      await t.pumpAndSettle();
      await t.pump(const Duration(milliseconds: 300));
    }

    await twice();
    expect(state(t).zoom, PdfPages.tapZoom);
    expect(page(t, 0).left + fx * page(t, 0).width, closeTo(at.dx, 0.5));
    await twice();
    expect(state(t).zoom, 1);
    expect(page(t, 0), before);
  });

  testWidgets('what is on screen is drawn again at the screen\'s detail, and let go at normal size', (t) async {
    final draw = await open(t);
    expect(draw.parts, isEmpty);
    await pinch(t, const Offset(200, 300), 4);
    await t.pump();
    final p = draw.parts.last;
    final shown = page(t, p.page);
    expect(p.width / (p.part.width * shown.width), closeTo(2, 0.1), reason: 'two pixels to a point, on this screen');
    expect(find.byKey(Key('x-sharp-${p.page}')), findsOneWidget);
    final sharp = t.getRect(find.byKey(Key('x-sharp-${p.page}')));
    expect(sharp.left, closeTo(shown.left + p.part.left * shown.width, 0.1));
    expect(sharp.top, closeTo(shown.top + p.part.top * shown.height, 0.1));
    for (final q in draw.parts) {
      expect(q.width <= 2200 && q.height <= 2200, isTrue);
    }
    await pinch(t, const Offset(200, 300), 0.2);
    await t.pump(const Duration(milliseconds: 300));
    expect(state(t).zoom, 1);
    expect(find.byKey(Key('x-sharp-${p.page}')), findsNothing);
  });

  testWidgets('the last page can be reached, and nothing runs past the edges', (t) async {
    await open(t, pages: 3);
    await pinch(t, const Offset(200, 300), 6);
    for (var i = 0; i < 12; i++) {
      await t.fling(find.byType(PdfPages), const Offset(-200, -400), 8000);
      await t.pumpAndSettle();
    }
    final last = page(t, 2), box = t.getRect(find.byKey(const Key('x-page-number')));
    expect(last.bottom, greaterThan(box.top - 80));
    expect(last.right, closeTo(390 - 12 * 6, 1));
    await t.pump(const Duration(milliseconds: 300));
  });

  testWidgets('inside a sheet that scrolls, a zoomed page keeps the finger', (t) async {
    await open(t, inSheet: true);
    await pinch(t, const Offset(200, 200), 3);
    final y = down(t);
    await t.timedDragFrom(const Offset(200, 300), const Offset(0, -100), const Duration(milliseconds: 1200));
    await t.pumpAndSettle();
    expect(down(t), greaterThan(y + 60));
    expect(t.state<ScrollableState>(find.descendant(of: find.byKey(const Key('sheet')), matching: find.byType(Scrollable)).first).position.pixels, 0);
    await t.pump(const Duration(milliseconds: 300));
  });
}

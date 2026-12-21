// BI26121601: the scroll-ends button follows a long list at any depth, and drops a list that has left the screen.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/widgets/global_fab.dart';

void main() {
  testWidgets('a long list nested five scroll views deep still gets the button, and it scrolls', (t) async {
    ScrollEnds.instance.reset();
    final ctl = ScrollController();
    Widget nest(int n, Widget child) => n == 0 ? child : PageView(children: [nest(n - 1, child)]);
    await t.pumpWidget(MaterialApp(
      home: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          ScrollEnds.instance.track(n);
          return false;
        },
        child: nest(5, ListView(controller: ctl, children: [for (var i = 0; i < 200; i++) SizedBox(height: 40, child: Text('row $i'))])),
      ),
    ));
    await t.drag(find.text('row 0'), const Offset(0, -100));
    await t.pumpAndSettle();
    final b = ScrollEnds.instance.button();
    expect(b, isNotNull);
    b!.onTap();
    await t.pumpAndSettle();
    expect(ctl.offset, ctl.position.maxScrollExtent);
  });

  testWidgets('a list that left the screen no longer offers the button', (t) async {
    ScrollEnds.instance.reset();
    await t.pumpWidget(MaterialApp(
      home: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          ScrollEnds.instance.track(n);
          return false;
        },
        child: ListView(children: [for (var i = 0; i < 200; i++) SizedBox(height: 40, child: Text('row $i'))]),
      ),
    ));
    await t.drag(find.text('row 0'), const Offset(0, -100));
    await t.pumpAndSettle();
    expect(ScrollEnds.instance.button(), isNotNull);
    await t.pumpWidget(const MaterialApp(home: SizedBox()));
    expect(ScrollEnds.instance.button(), isNull);
  });
}

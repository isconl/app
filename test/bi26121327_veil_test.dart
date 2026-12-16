import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:isconl/ui/widgets/privacy_veil.dart';

void main() {
  tearDown(() {
    PrivacyVeil.instance.veil();
    UiTips.instance.show = false;
  });

  // BI26121503: the page stays readable, only the figure veils.
  Widget host() => const MaterialApp(
        home: Scaffold(body: Veiled(child: Column(children: [Text('Balance'), VeilText('KES 12,500')]))),
      );

  testWidgets('only the value is blurred until revealed, and it veils again after 180 s', (t) async {
    await t.pumpWidget(host());
    expect(find.byKey(const Key('veil-blur')), findsOneWidget);
    expect(find.ancestor(of: find.text('Balance'), matching: find.byKey(const Key('veil-blur'))), findsNothing);
    expect(find.ancestor(of: find.text('KES 12,500'), matching: find.byKey(const Key('veil-blur'))), findsOneWidget);

    PrivacyVeil.instance.toggle();
    await t.pump();
    expect(find.byKey(const Key('veil-blur')), findsNothing);

    await t.pump(PrivacyVeil.revealFor + const Duration(seconds: 1));
    expect(find.byKey(const Key('veil-blur')), findsOneWidget);
  });

  testWidgets('a value outside a private space is never veiled', (t) async {
    await t.pumpWidget(const MaterialApp(home: VeilText('KES 1')));
    expect(find.byKey(const Key('veil-blur')), findsNothing);
  });

  testWidgets('the hold-the-logo tip is off by default and shows when tips are on', (t) async {
    await t.pumpWidget(host());
    expect(find.text('Hold the logo to show'), findsNothing);
    await UiTips.instance.set(true);
    await t.pump();
    expect(find.text('Hold the logo to show'), findsOneWidget);
  });

  testWidgets('a second hold veils at once, and leaving the view veils it', (t) async {
    await t.pumpWidget(host());
    PrivacyVeil.instance.toggle();
    await t.pump();
    expect(PrivacyVeil.instance.revealed, isTrue);
    PrivacyVeil.instance.toggle();
    await t.pump();
    expect(PrivacyVeil.instance.revealed, isFalse);

    PrivacyVeil.instance.reveal();
    await t.pump();
    await t.pumpWidget(const MaterialApp(home: SizedBox()));
    expect(PrivacyVeil.instance.revealed, isFalse);
  });
}

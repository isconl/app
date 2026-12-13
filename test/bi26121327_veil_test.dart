import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:isconl/ui/widgets/privacy_veil.dart';

void main() {
  tearDown(PrivacyVeil.instance.veil);

  Widget host() => const MaterialApp(home: Scaffold(body: Veiled(child: Text('KES 12,500'))));

  testWidgets('a veiled view is blurred until revealed, and veils again after 60 s', (t) async {
    await t.pumpWidget(host());
    expect(find.byKey(const Key('veil-blur')), findsOneWidget);
    expect(find.text('Hold the logo to show'), findsOneWidget);

    PrivacyVeil.instance.toggle();
    await t.pump();
    expect(find.byKey(const Key('veil-blur')), findsNothing);
    expect(find.text('KES 12,500'), findsOneWidget);

    await t.pump(PrivacyVeil.revealFor + const Duration(seconds: 1));
    expect(find.byKey(const Key('veil-blur')), findsOneWidget);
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

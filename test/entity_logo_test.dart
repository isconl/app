// BI26121242: logos for payees and accounts, mapped to each entity's own site; the old icon until one is on the phone.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/widgets/entity_logo.dart';

void main() {
  test('payees win over the account they were paid from', () {
    expect(entityDomain('M-Pesa paid: OVH SAS'), 'ovhcloud.com');
    expect(entityDomain('Card charge CLAUDE.AI SUBSCRIPTION'), 'claude.ai');
    expect(entityDomain('Backblaze B2 invoice'), 'backblaze.com');
    expect(entityDomain('M-Pesa sent: a friend'), 'safaricom.co.ke');
    expect(entityDomain('KCB transactional'), 'kcbgroup.com');
    expect(entityDomain('ABSA One personal'), 'absa.co.ke');
    expect(entityDomain('PayPal *Something'), 'paypal.com');
    expect(entityDomain('paid example.co.ke'), 'example.co.ke');
    expect(entityDomain('cash'), isNull);
  });

  testWidgets('falls back to the icon disc when no logo is on the phone', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(body: EntityLogo(text: 'KCB', fallback: Icon(Icons.wallet, key: Key('fallback')))),
    ));
    await t.pump();
    expect(find.byKey(const Key('fallback')), findsOneWidget);
  });
}

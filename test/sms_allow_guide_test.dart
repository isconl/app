// BI26121221 (Sconl, 12 Dec 2026): a dedicated SMS import, and the steps to allow it when Android refuses.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/api/client.dart';
import 'package:isconl/services/sms_ingest.dart';
import 'package:isconl/ui/widgets/sms_import_status.dart';

void main() {
  SmsIngest sms() => SmsIngest(() => throw UnimplementedError() as ApiClient);

  testWidgets('the card has the import button and no guide before any refusal', (t) async {
    final s = sms();
    var taps = 0;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SmsImportCard(sms: s, onImport: () => taps++))));
    expect(find.byKey(const Key('sms-import-button')), findsOneWidget);
    expect(find.byKey(const Key('sms-allow-guide')), findsNothing);
    await t.tap(find.byKey(const Key('sms-import-button')));
    expect(taps, 1);
  });

  testWidgets('a refusal shows the restricted-settings steps and the settings button', (t) async {
    final s = sms()
      ..granted = false
      ..refused = true;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SmsImportCard(sms: s, onImport: () {})))));
    expect(find.byKey(const Key('sms-allow-guide')), findsOneWidget);
    expect(find.textContaining('Allow restricted settings'), findsOneWidget);
    expect(find.byKey(const Key('sms-open-settings')), findsOneWidget);
  });
}

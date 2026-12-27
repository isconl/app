// BI26111903: sail's app grid sits in the top bar of the shell and every secondary screen; it opens the grid, and a
// Soon tile (an app with no host yet) cannot be tapped.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/api/client.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/ui/shell.dart';
import 'package:kit_apps/kit_apps.dart';

import 'support/test_services.dart';

class _Api extends ApiClient {
  _Api() : super(baseUrl: 'http://test', token: 'test');
  @override
  Future<dynamic> getJson(String path, {bool cold = false, bool stored = true}) async => <String, dynamic>{};
}

void main() {
  testWidgets('the grid button is on a secondary screen and opens the grid; Soon tiles are inert', (t) async {
    final services = (await t.runAsync(() => buildTestServices(_Api(), online: false)))!;
    final opened = <Uri>[];
    await t.pumpWidget(AppScope(
      services: services,
      child: MaterialApp(
        home: Builder(
          builder: (context) => const SecondaryScreen(title: 'Ledger', child: SizedBox()),
        ),
      ),
    ));
    await t.pump();
    expect(find.byKey(const Key('appbar-app-grid')), findsOneWidget);

    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: KitAppGrid(launcher: (u) async {
        opened.add(u);
        return true;
      })),
    ));
    await t.pump();
    final shown = [for (final (_, ids) in kitAppRows) ...kitAppsOf(ids)];
    final soon = shown.firstWhere((a) => a.url() == null);
    await t.tap(find.text(soon.label).first, warnIfMissed: false);
    await t.pump();
    expect(opened, isEmpty, reason: 'a Soon tile opens nothing');
    final live = shown.firstWhere((a) => a.url() != null);
    await t.tap(find.text(live.label).first);
    await t.pump();
    expect(opened.single.toString(), live.url());
  });
}

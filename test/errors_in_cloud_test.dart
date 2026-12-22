// BI26121241 (Sconl, 12 Dec 2026): load errors fold into the app bar's cloud, which turns red; no banner in the view.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/data/app_errors.dart';
import 'package:isconl/ui/shell.dart';
import 'package:isconl/ui/widgets/common.dart';
import 'package:isconl/ui/widgets/sync_sheet.dart';

void main() {
  setUp(() => AppErrors.instance.reset());

  testWidgets('an inline error draws nothing in the view and opens an error in the tray', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: ErrorRetry('session not found'))));
    await t.pump();
    expect(find.text('session not found'), findsNothing);
    expect(AppErrors.instance.any, isTrue);
    expect(AppErrors.instance.open.single.isSession, isTrue);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
    await t.pump();
    expect(AppErrors.instance.any, isFalse, reason: 'the view loaded, its error leaves');
  });

  testWidgets('offline is not an error', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: ErrorRetry('offline'))));
    await t.pump();
    expect(AppErrors.instance.any, isFalse);
  });

  testWidgets('the cloud is red with an error, and the sheet list offers Retry and Sign in again', (t) async {
    var retried = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          const SyncCloud(mark: SyncMark.error, label: 'x'),
          AppErrorsList(errors: [AppError('session not found', () => retried++)], onSignIn: () {}),
        ]),
      ),
    ));
    expect(find.byKey(const Key('sync-cloud-error')), findsOneWidget);
    expect(find.byKey(const Key('sync-sign-in-again')), findsOneWidget);
    await t.tap(find.text('Retry'));
    expect(retried, 1);
  });

  test('the same failure from several views shows once', () {
    AppErrors.instance.report(Object(), 'session not found');
    AppErrors.instance.report(Object(), 'session not found');
    expect(AppErrors.instance.open, hasLength(1));
  });
}

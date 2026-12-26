// BI26122543 (Sconl, 25 Dec 2026): the beta pill on every product space, the header's buttons in the product's colour,
// three buttons at most, a personal and a business side in QFloat, and QTrue where QProw sat.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/app_scope.dart';
import 'package:isconl/data/ledger_data.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/ui/brand.dart';
import 'package:isconl/ui/nav_structure.dart';
import 'package:isconl/ui/shell.dart' show shellLabelOfSpace;
import 'package:isconl/ui/views/finance.dart';
import 'package:isconl/ui/views/notifications.dart';
import 'package:isconl/ui/views/practice.dart';
import 'package:isconl/ui/views/product_pane.dart';
import 'package:isconl/ui/views/projects.dart';
import 'package:isconl/ui/views/qfloat_side.dart';
import 'package:isconl/ui/widgets/space_header.dart';

import 'support/test_services.dart';

Color _edge(WidgetTester t, Finder squircle) {
  final m = t.widgetList<Material>(find.descendant(of: squircle, matching: find.byType(Material))).firstWhere((m) => m.shape is RoundedSuperellipseBorder);
  return (m.shape! as RoundedSuperellipseBorder).side.color;
}

void main() {
  test('every product space has a pill: Owner, and Soon for QTrue until it is live', () {
    for (final s in ['tide', 'deck', 'slate', 'hold', 'ledger', 'sail', 'beau', 'cove']) {
      expect(spaceStatuses[s], ProductStatus.owner, reason: s);
    }
    expect(spaceStatuses['qtrue'], ProductStatus.soon);
  });

  for (final s in ['tide', 'deck', 'slate', 'hold', 'ledger', 'study']) {
    testWidgets('$s: the search and both buttons wear its colour, border and icon', (t) async {
      SpaceNavMode.mode.value = SpaceNav.rail;
      t.view.physicalSize = const Size(360, 780);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final brand = headerBrandOf(s);
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SpaceView(space: s, searchHint: 'Search', onSearch: (_) {}, tabs: [
            SpaceTab('Overview', const SpaceSquircle(key: Key('outside'), icon: Icons.add, tip: 'Outside', onTap: _nothing), actions: [
              const SpaceSquircle(key: Key('one'), icon: Icons.add, tip: 'One', onTap: _nothing),
              const SpaceSquircle(key: Key('two'), icon: Icons.remove, tip: 'Two', on: true, onTap: _nothing),
            ]),
            const SpaceTab('Activity', SizedBox()),
          ]),
        ),
      ));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(_edge(t, find.byType(SpaceSearchButton)), brand.lo);
      expect(t.widget<Icon>(find.descendant(of: find.byType(SpaceSearchButton), matching: find.byType(Icon))).color, brand.hi);
      expect(t.widget<Icon>(find.descendant(of: find.byKey(const Key('one')), matching: find.byType(Icon))).color, brand.accent);
      expect(_edge(t, find.byKey(const Key('two'))), brand.accent, reason: 'the pressed one stands out');
      expect(_edge(t, find.byKey(const Key('outside'))), C.border, reason: 'a button in the view keeps its own colour');
      expect(find.byType(StatusPill), spaceStatuses[s] == null ? findsNothing : findsOneWidget);
    });
  }

  testWidgets('on a phone the whole title shows beside the pill and three buttons', (t) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SpaceViewLabel(space: 'QFloat', destination: 'Transactions', brand: Brand.float, status: ProductStatus.owner,
            search: SpaceHeaderButtons(brand: Brand.float, actions: const [
              SpaceSquircle(icon: Icons.add, tip: 'One', onTap: _nothing),
              SpaceSquircle(icon: Icons.remove, tip: 'Two', onTap: _nothing),
            ], search: SpaceSearchButton(hint: 'Search', onTap: _nothing))),
      ),
    ));
    expect(t.takeException(), isNull);
    final title = find.textContaining('Transactions', findRichText: true);
    expect(t.renderObject<RenderParagraph>(title).didExceedMaxLines, isFalse);
    expect(t.getRect(title).right, lessThan(t.getRect(find.byType(StatusPill)).left));
  });

  testWidgets('a header holds three buttons and no more', (t) async {
    final four = SpaceHeaderButtons(
      brand: Brand.deck,
      actions: const [Icon(Icons.add), Icon(Icons.remove), Icon(Icons.close)],
      search: SpaceSearchButton(hint: 'Search', onTap: () {}),
    );
    await t.pumpWidget(MaterialApp(home: four));
    expect(t.takeException(), isAssertionError);
  });

  testWidgets('AlertX with something new: three buttons beside the label, and Mark all seen in the view', (t) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final services = (await t.runAsync(() => buildTestServices(ScriptedApi(const {}))))!;
    services.store.notifications.value = {
      'notifications': [{'ID': 'n1', 'TITLE': 'Late income', 'BODY': 'x', 'SEVERITY': 'high', 'SOURCE': 'pulse', 'STATUS': 'new', 'TS': '2026-12-25T08:00:00Z'}],
    };
    await t.pumpWidget(AppScope(services: services, child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: NotificationsView()))));
    await t.pump(const Duration(milliseconds: 300));
    expect(t.takeException(), isNull);
    final header = find.byKey(const Key('space-view-label'));
    expect(find.descendant(of: header, matching: find.byType(IconButton)).evaluate().length +
        find.descendant(of: header, matching: find.byWidgetPredicate((w) => w is SpaceSquircle || w is SpaceSearchButton)).evaluate().length, 3);
    final all = find.byKey(const ValueKey('notices-mark-all'));
    expect(all, findsOneWidget);
    expect(find.descendant(of: header, matching: all), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 11));
  });

  test('QTrue sits where QProw sat, and the QProw board is still in the menu', () {
    final home = appSpaces.firstWhere((s) => s.label == 'Home');
    final ids = [for (final e in home.items) e.id];
    expect(ids, contains('qtrue'));
    expect(ids, isNot(contains('qprow')));
    expect(ids.indexOf('qtrue') + 1, ids.indexOf('xkeel'));
    expect([for (final f in settingsFolds) for (final e in f.items) e.id], contains('qprow'));
  });

  testWidgets('iArc opens the whole QProw board, and an old link to the board lands on iArc', (t) async {
    t.view.physicalSize = const Size(400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SpaceNavMode.mode.value = SpaceNav.rail;
    expect(shellLabelOfSpace['projects-product'], 'iArc');
    final services = (await t.runAsync(() => buildTestServices(ScriptedApi(const {}))))!;
    await t.pumpWidget(AppScope(services: services, child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: PracticeView()))));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.byKey(const Key('iarc-qprow')));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byWidgetPredicate((w) => w is ProjectsView && w.cat == 'product'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 11));
  });

  testWidgets('the QTrue pane says what it does, that it is coming, and offers nothing to open', (t) async {
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: ProductPane.qtrue())));
    expect(find.text('SOON'), findsOneWidget);
    expect(find.textContaining('Coming soon'), findsOneWidget);
    expect(find.byType(OutlinedButton), findsNothing);
  });

  group('QFloat, one side at a time', () {
    final month = nairobiMonth(DateTime.now());
    Map<String, dynamic> acc(String id, String name, num bal, {String note = '-', String type = 'bank', String cur = 'KES'}) =>
        {'ID': id, 'NAME': name, 'TYPE': type, 'INSTITUTION': 'A Bank', 'CURRENCY': cur, 'BALANCE': '$bal', 'NOTE': note, 'ASOF': '-'};
    Map<String, dynamic> tx(String id, String account, String type, num amount, {String day = '01'}) => {
          'ID': id, 'DATE': '$month-$day', 'TYPE': type, 'AMOUNT': '$amount', 'CURRENCY': 'KES', 'CATEGORY': 'food', 'DESCRIPTION': 'Row $id',
          'ACCOUNT_ID': account, 'VENDOR': '-', 'NOTE': '-', 'TAGS': '-',
        };
    final mine = acc('p1', 'Own wallet', 1000, note: 'reg:kind=wallet;owner=personal;');
    final mine2 = acc('p2', 'Own loan', 300, note: 'reg:kind=loan;owner=personal;', type: 'debt');
    final firm = acc('b1', 'Firm account', 9000, note: 'reg:kind=bank;owner=business;');
    final unsaid = acc('u1', 'Unsaid account', 77);

    test('the side is what is written on the account, and nothing else', () {
      expect(sideOf(mine), BookSide.personal);
      expect(sideOf(firm), BookSide.business);
      expect(sideOf(unsaid), isNull);
      expect(sideOf(acc('x', 'Business account', 1, note: 'my business owner')), isNull, reason: 'a name is not a mark');
    });

    test('a side counts only its own accounts and their transactions, debts taken off, currencies apart', () {
      final usd = acc('p3', 'Dollars', 50, note: 'reg:owner=personal', cur: 'USD');
      final txs = [for (final r in [tx('1', 'p1', 'income', 500), tx('2', 'p1', 'expense', 200), tx('3', 'b1', 'income', 8000), tx('4', 'u1', 'expense', 60)]) Tx.from(r)];
      final all = [mine, mine2, firm, unsaid, usd];
      final p = sideTotals(accountsOnSide(all, BookSide.personal).mine, txs, month, 'KES');
      expect((p['KES']!.net, p['KES']!.income, p['KES']!.expense), (700, 500, 200));
      expect(p['USD']!.net, 50);
      final b = sideTotals(accountsOnSide(all, BookSide.business).mine, txs, month, 'KES');
      expect((b['KES']!.net, b['KES']!.income, b['KES']!.expense), (9000, 8000, 0));
      expect(accountsOnSide(all, BookSide.business).unsorted.map((a) => a['ID']), ['u1']);
    });

    test('several accounts are asked one by one and merged newest first, page by page', () async {
      Map<String, dynamic> page(List<Map<String, dynamic>> items) => {'items': items, 'total': items.length, 'all': 9, 'months': [month], 'categories': ['food']};
      final asked = <String>[];
      final api = _ByPath((path) {
        asked.add(path);
        return path.contains('account=p1') ? page([tx('a', 'p1', 'expense', 1, day: '09'), tx('b', 'p1', 'expense', 1, day: '03')]) : page([tx('c', 'p2', 'expense', 1, day: '05')]);
      });
      final data = LedgerData(api, within: ['p1', 'p2']);
      final r = await data.transactions(const LedgerFilter(), limit: 2);
      expect([for (final x in r.items) x.id], ['a', 'c']);
      expect(r.total, 3);
      expect([for (final x in (await data.transactions(const LedgerFilter(), limit: 2, offset: 2)).items) x.id], ['b']);
      expect(asked.every((p) => p.contains('account=')), isTrue, reason: 'the whole book is never asked for');
      expect((await LedgerData(api, within: const []).transactions(const LedgerFilter())).items, isEmpty);
    });

    Future<void> pump(WidgetTester t, List<Map<String, dynamic>> accounts) async {
      SpaceNavMode.mode.value = SpaceNav.rail;
      t.view.physicalSize = const Size(400, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final summary = {'currency': 'KES', 'accounts': accounts, 'netWorth': {'assets': 0, 'liabilities': 0, 'net': 0}, 'month': {'month': month, 'income': 0, 'expense': 0, 'netFlow': 0}, 'incomes': {'streams': [], 'expectedMonthly': 0}, 'goals': [], 'txCount': 0};
      final services = (await t.runAsync(() => buildTestServices(ScriptedApi({
            '/api/finance/summary': summary,
            '/api/finance/transactions': {'items': [tx('1', 'p1', 'income', 500), tx('2', 'b1', 'income', 8000)], 'total': 2, 'all': 2, 'months': [month], 'categories': []},
          }))))!;
      services.store.finance.value = summary;
      await t.pumpWidget(AppScope(services: services, child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: FinanceView()))));
      await t.pump();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await t.pump(const Duration(seconds: 1));
    }

    Future<void> end(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 11));
    }

    testWidgets('Personal and Business sit beside the search; each shows only its own, and pressing again goes back', (t) async {
      await pump(t, [mine, mine2, firm, unsaid]);
      expect(find.byKey(const Key('qfloat-personal')), findsOneWidget);
      await t.tap(find.byKey(const Key('qfloat-business')));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('side-business')), findsOneWidget);
      expect(find.text('Firm account'), findsOneWidget);
      expect(find.text('Own wallet'), findsNothing);
      expect(find.textContaining('Unsaid account'), findsOneWidget, reason: 'an unsorted account is named, not counted');
      await t.tap(find.byKey(const Key('qfloat-personal')));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Own wallet'), findsOneWidget);
      expect(find.text('Firm account'), findsNothing);
      await t.tap(find.byKey(const Key('qfloat-personal')));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('side-personal')), findsNothing);
      await end(t);
    });

    testWidgets('a side with no account says so', (t) async {
      await pump(t, [mine, unsaid]);
      await t.tap(find.byKey(const Key('qfloat-business')));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('No business accounts yet'), findsOneWidget);
      expect(find.byKey(const Key('side-sort')), findsOneWidget);
      await end(t);
    });
  });
}

void _nothing() {}

class _ByPath extends ScriptedApi {
  _ByPath(this.answer) : super(const {});
  final Object Function(String path) answer;
  @override
  Future<dynamic> getJson(String path, {bool cold = false, bool stored = true}) async => answer(path);
}

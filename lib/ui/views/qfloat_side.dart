import 'package:flutter/material.dart';

import '../../data/ledger_data.dart';
import '../../services/ledger_tools.dart' show isRealAccount;
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../widgets/common.dart';
import '../widgets/entity_logo.dart';
import '../widgets/privacy_veil.dart';

/// BI26122543 (Sconl, 25 Dec 2026): "in qfloat, let us have a personal and a business option". Two buttons beside the
/// search. Neither pressed is the whole book, as before; pressing one shows only that side, pressing it again goes back.
///
/// The side comes from one place: the owner written on an account when it was added or edited (`owner=personal` or
/// `owner=business` in the register note, account_register.dart). A transaction belongs to the side of its account. An
/// account with no owner belongs to neither and is named as such: nothing is guessed from a name, a bank or an amount.
enum BookSide {
  personal('Personal'),
  business('Business');

  const BookSide(this.label);
  final String label;
}

/// The side written on [account], or null when none is.
BookSide? sideOf(Map<String, dynamic> account) {
  final owner = fmt.s(account['OWNER']).trim().toLowerCase();
  final v = owner.isNotEmpty && owner != '-' ? owner : RegExp(r'reg:[^\n]*\bowner=(\w+)').firstMatch(fmt.s(account['NOTE']))?.group(1);
  return switch (v) { 'personal' => BookSide.personal, 'business' => BookSide.business, _ => null };
}

/// The real accounts of one [side], and those with no owner written on them.
({List<Map<String, dynamic>> mine, List<Map<String, dynamic>> unsorted}) accountsOnSide(List<Map<String, dynamic>> all, BookSide side) {
  final real = all.where(isRealAccount).toList();
  return (mine: [for (final a in real) if (sideOf(a) == side) a], unsorted: [for (final a in real) if (sideOf(a) == null) a]);
}

/// Held and owed in one currency. Currencies are never added together.
class SideTotal {
  double held = 0, owed = 0, income = 0, expense = 0;
  double get net => held - owed;
}

const _debtTypes = {'debt', 'loan', 'payable', 'credit'}; // the same four the server's net worth uses

String _currencyOf(Object? v, String base) {
  final c = fmt.s(v).trim().toUpperCase();
  return c.isEmpty || c == '-' ? base : c;
}

/// One total per currency, the base currency first: balances from [accounts], in and out from the month's [txs] on them.
Map<String, SideTotal> sideTotals(List<Map<String, dynamic>> accounts, List<Tx> txs, String month, String base) {
  final out = <String, SideTotal>{base: SideTotal()};
  final ids = {for (final a in accounts) fmt.s(a['ID'])};
  for (final a in accounts) {
    final t = out[_currencyOf(a['CURRENCY'], base)] ??= SideTotal();
    final bal = fmt.d(a['BALANCE']);
    _debtTypes.contains(fmt.s(a['TYPE']).toLowerCase()) ? t.owed += bal.abs() : t.held += bal;
  }
  for (final x in txs) {
    if (!ids.contains(x.accountId) || x.month != month) continue;
    final t = out[_currencyOf(x.currency, base)] ??= SideTotal();
    if (x.isIncome) t.income += x.amount;
    if (x.isExpense) t.expense += x.amount;
  }
  return out;
}

/// The line every view shows while a side is open and it has something it cannot split.
class SideNote extends StatelessWidget {
  const SideNote({super.key, required this.text, required this.onWhole});
  final String text;
  final VoidCallback onWhole;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Sz.gap),
        child: Panel(
          key: const Key('side-note'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(text, style: T.small.copyWith(color: C.text2)),
            TextButton(key: const Key('side-whole'), style: TextButton.styleFrom(padding: EdgeInsets.zero), onPressed: onWhole, child: const Text('Show the whole book')),
          ]),
        ),
      );
}

/// Overview and Assets for one side.
class SideOverview extends StatelessWidget {
  const SideOverview({super.key, required this.side, required this.fin, required this.month, required this.monthKey, required this.monthFailed, required this.onSort, required this.onWhole, this.flows = true});
  final BookSide side;
  final Map<String, dynamic> fin;

  /// This month's transactions, or null while they load.
  final TxPage? month;
  final String monthKey;
  final bool monthFailed;
  final VoidCallback onSort, onWhole;

  /// False on Assets, which shows what is held and not what moved.
  final bool flows;

  @override
  Widget build(BuildContext context) {
    final base = _currencyOf(fin['currency'], 'KES');
    final (:mine, :unsorted) = accountsOnSide(fmt.lm(fin['accounts']), side);
    final name = side.label.toLowerCase();
    final unsortedCard = unsorted.isEmpty
        ? null
        : Panel(
            key: const Key('side-unsorted'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('NOT SORTED YET · ${unsorted.length}', style: T.label.copyWith(color: C.amber)),
              const SizedBox(height: 6),
              Text(
                '${unsorted.length == 1 ? 'This account does' : 'These accounts do'} not say personal or business, so ${unsorted.length == 1 ? 'it is' : 'they are'} in neither figure: '
                '${unsorted.map((a) => fmt.s(a['NAME'])).join(', ')}.',
                style: T.small.copyWith(color: C.text2),
              ),
              TextButton(key: const Key('side-sort'), style: TextButton.styleFrom(padding: EdgeInsets.zero), onPressed: onSort, child: const Text('Set the owner on each account')),
            ]),
          );
    if (mine.isEmpty) {
      return Column(key: Key('side-${side.name}-empty'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        EmptyState('No $name accounts yet', 'Set an account\'s owner to $name and its balance and transactions show here.', icon: Icons.account_balance_wallet_rounded),
        const SizedBox(height: Sz.gap),
        ?unsortedCard,
        TextButton(key: const Key('side-whole'), onPressed: onWhole, child: const Text('Show the whole book')),
      ]);
    }
    final items = month?.items ?? const <Tx>[];
    final totals = sideTotals(mine, items, monthKey, base);
    Widget figure(String label, double v, String cur, Color color) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: T.tiny.copyWith(color: C.text3)),
            VeilText(fmt.money(v, currency: cur, compact: true), style: T.mono.copyWith(color: color)),
          ]),
        );
    return Column(key: Key('side-${side.name}'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final MapEntry(key: cur, value: t) in totals.entries)
        if (cur == base || t.held != 0 || t.owed != 0 || t.income != 0 || t.expense != 0)
          Padding(
            padding: const EdgeInsets.only(bottom: Sz.gap),
            child: Panel(
              key: Key('side-total-$cur'),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${side.label.toUpperCase()} · $cur', style: T.label),
                const SizedBox(height: 6),
                VeilText(fmt.money(t.net, currency: cur), key: Key('side-net-$cur'), style: T.headline.copyWith(fontSize: 24, color: t.net < 0 ? C.red : C.greenBright)),
                Text('held less owed, ${mine.length} account${mine.length == 1 ? '' : 's'} marked $name', style: T.tiny.copyWith(color: C.text3)),
                if (flows) ...[
                  const SizedBox(height: 12),
                  if (month == null)
                    Text(monthFailed ? 'Could not read this month\'s transactions. Pull down to retry.' : 'Reading this month...', style: T.small.copyWith(color: C.text3))
                  else
                    Row(children: [
                      figure('In this month', t.income, cur, C.moneyIn),
                      figure('Out this month', t.expense, cur, C.moneyOut),
                      figure('Net', t.income - t.expense, cur, t.income < t.expense ? C.red : C.text),
                    ]),
                ],
              ]),
            ),
          ),
      if (flows && month != null && month!.total > items.length)
        Padding(
          padding: const EdgeInsets.only(bottom: Sz.gap),
          child: Text('In and out count the newest ${items.length} of ${month!.total} transactions this month.', style: T.tiny.copyWith(color: C.amber)),
        ),
      const SectionLabel('Accounts'),
      Panel(
        padding: EdgeInsets.zero,
        child: Column(children: [
          for (final (i, a) in mine.indexed) ...[
            if (i > 0) const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Sz.pad, vertical: 10),
              child: Row(children: [
                EntityLogo(
                  text: '${fmt.s(a['INSTITUTION'])} ${fmt.s(a['NAME'])}',
                  size: 32,
                  fallback: const SizedBox(width: 32, height: 32, child: Icon(Icons.account_balance_wallet_rounded, size: 18, color: C.text3)),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(fmt.s(a['NAME']), style: T.body2)),
                VeilText(fmt.money(a['BALANCE'], currency: _currencyOf(a['CURRENCY'], base)), style: T.mono),
              ]),
            ),
          ],
        ]),
      ),
      const SizedBox(height: Sz.gap),
      ?unsortedCard,
    ]);
  }
}

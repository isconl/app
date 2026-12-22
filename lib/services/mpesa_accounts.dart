/// BI26121238 (Sconl, 12 Dec 2026: "I have multiple mpesa accounts, I need isconl to be able to discern and populate
/// the exact mpesa accounts"): which of his M-Pesa accounts each message belongs to, and where each one stands.
///
/// An account is a wallet on a SIM. The SIM comes from the phone (Android's subscription id on the message); the
/// wallet from the balance the message names (mpesa.dart: personal, business till or Pochi, M-Shwari savings). Fuliza
/// is kept as its own debt account holding what is owed, so net worth counts the debt.
///
/// Nothing here guesses an amount. A balance is the figure the message states; the running check that each balance
/// follows from the one before (prev + in - out - fee) is reported as breaks, a health figure for the account, never
/// used to change a number. Pure, so it is tested.
library;

import 'mpesa.dart';

/// One of his M-Pesa accounts as the messages show it.
class MpesaAccountState {
  MpesaAccountState({required this.id, required this.name, required this.type, this.sim});

  /// The ledger account id (`acc-mpesa...`), stable across runs.
  final String id;

  /// The name a new ledger account is created with; Sconl's own rename wins after that.
  final String name;

  /// The ledger account type ([accountTypes]): mobile-money, bank (M-Shwari) or debt (Fuliza).
  final String type;
  final String? sim;

  /// The newest balance a message stated, and when.
  double? balance;
  DateTime? at;

  /// Money in and out seen in this read, fees included in [out].
  double inflow = 0;
  double out = 0;
  int movements = 0;

  /// Times a stated balance did not follow from the one before (a message missing or deleted, usually).
  int breaks = 0;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type,
        if (sim != null) 'sim': sim,
        if (balance != null) 'balance': balance,
        if (at != null) 'at': at!.toIso8601String(),
        'in': inflow,
        'out': out,
        'movements': movements,
        'breaks': breaks,
      };
}

String _simPart(String? sim) => sim == null ? '' : '-sim$sim';

/// The ledger account a movement belongs to.
String mpesaAccountId(MpesaWallet wallet, String? sim) => switch (wallet) {
      MpesaWallet.personal => 'acc-mpesa${_simPart(sim)}',
      MpesaWallet.business => 'acc-mpesa-business${_simPart(sim)}',
      MpesaWallet.savings => 'acc-mshwari${_simPart(sim)}',
    };

String fulizaAccountId(String? sim) => 'acc-fuliza${_simPart(sim)}';

/// Every account the messages show, in message order, with its newest balance. [items] must be oldest first.
Map<String, MpesaAccountState> mpesaAccounts(List<(SmsMessage, MpesaEvent)> items) {
  final out = <String, MpesaAccountState>{};
  // Lines are numbered in the order their SIM first appears, for the names only; ids carry the SIM itself.
  final sims = <String>[];
  for (final (m, _) in items) {
    if (m.sim != null && !sims.contains(m.sim)) sims.add(m.sim!);
  }
  String line(String? sim) => sims.length > 1 && sim != null ? ' (line ${sims.indexOf(sim) + 1})' : '';

  MpesaAccountState acc(String id, String name, String type, String? sim) =>
      out.putIfAbsent(id, () => MpesaAccountState(id: id, name: '$name${line(sim)}', type: type, sim: sim));

  void stated(MpesaAccountState a, double? balance, double delta, DateTime? at) {
    if (balance == null) return;
    final prev = a.balance;
    if (prev != null && (prev + delta - balance).abs() > 1) a.breaks++;
    a.balance = balance;
    a.at = at ?? a.at;
  }

  for (final (m, e) in items) {
    final at = e.at ?? m.receivedAt;
    final fee = e.cost ?? 0;
    switch (e.kind) {
      case MpesaKind.toSavings:
      case MpesaKind.fromSavings:
        final wallet = acc(mpesaAccountId(MpesaWallet.personal, m.sim), 'M-Pesa', 'mobile-money', m.sim);
        final save = acc(mpesaAccountId(MpesaWallet.savings, m.sim), 'M-Shwari', 'bank', m.sim);
        final toSave = e.kind == MpesaKind.toSavings;
        stated(wallet, e.balance, toSave ? -(e.amount + fee) : e.amount, at);
        stated(save, e.savingsBalance, toSave ? e.amount : -e.amount, at);
        wallet.movements++;
        save.movements++;
      case MpesaKind.fuliza:
      case MpesaKind.fulizaRepay:
        final loan = acc(fulizaAccountId(m.sim), 'Fuliza', 'debt', m.sim);
        if (e.fulizaOutstanding != null) {
          loan.balance = e.fulizaOutstanding!; // a debt account holds what is owed as a positive figure
          loan.at = at;
        }
        loan.movements++;
        final wallet = acc(mpesaAccountId(MpesaWallet.personal, m.sim), 'M-Pesa', 'mobile-money', m.sim);
        if (e.kind == MpesaKind.fulizaRepay) {
          stated(wallet, e.balance, -e.amount, at);
          wallet.movements++;
        } else if (fee > 0) {
          wallet.out += fee;
        }
      default:
        final a = acc(
            mpesaAccountId(e.wallet, m.sim),
            e.wallet == MpesaWallet.business ? 'M-Pesa business' : 'M-Pesa',
            'mobile-money',
            m.sim);
        final delta = e.isInflow ? e.amount : (e.isOutflow ? -(e.amount + fee) : 0.0);
        if (e.isInflow) a.inflow += e.amount;
        if (e.isOutflow) a.out += e.amount + fee;
        if (e.isInflow || e.isOutflow) a.movements++;
        stated(a, e.balance, delta, at);
    }
  }
  return out;
}

/// The ledger write that creates or updates one account: the balance always, the name and type only when the ledger
/// does not have it yet ([exists] false), so Sconl's rename is never undone.
Map<String, dynamic> mpesaAccountBody(MpesaAccountState a, {required bool exists}) => {
      'id': a.id,
      'balance': (a.balance ?? 0).toStringAsFixed(2),
      if (!exists) ...{
        'name': a.name,
        'type': a.type,
        'institution': 'Safaricom',
        'currency': 'KES',
        'note': 'Kept current from M-Pesa SMS on the phone',
      },
    };

/// The account a message's money moved in.
String smsAccountFor(SmsMessage m, MpesaEvent e) =>
    e.kind == MpesaKind.fuliza ? mpesaAccountId(MpesaWallet.personal, m.sim) : mpesaAccountId(e.wallet, m.sim);

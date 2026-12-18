/// BI26121238: every money message (M-Pesa, bank, card) as one kind of movement, placed on an account in the register,
/// with transfers between his own accounts paired into one internal transfer, and the ledger writes that follow.
///
///   * An outflow from one of his accounts and an inflow to another of his, same currency and amount within two days,
///     is ONE transfer, written once on the sending side as type transfer: not income, not spending.
///   * A send whose counterparty names one of his own accounts (an M-Pesa paybill to his bank account, a bank transfer
///     to his own M-Pesa number) is a transfer even when the other side's message has not arrived; the receiving side
///     of such a pair is never written, so a transfer is never counted twice.
///   * A card or PayPal charge is tagged to its payee, and a known subscription is categorised as one.
/// Pure, so it is tested.
library;

import 'account_register.dart';
import 'bank_sms.dart';
import 'mpesa.dart';
import 'mpesa_accounts.dart';

class Move {
  Move({
    required this.source,
    required this.institution,
    required this.out,
    required this.amount,
    required this.currency,
    required this.at,
    required this.key,
    required this.raw,
    this.accountId,
    this.fee = 0,
    this.balance,
    this.payee = '',
    this.subscription = false,
    this.viaPaypal = false,
    this.toOwn,
    this.fromOwn = false,
    this.label = '',
    this.internal = false,
    this.category = '',
    this.coded = true,
  });

  /// BI26121519: the key is a real transaction code or bank reference, not a hash of the message text.
  final bool coded;

  /// BI26121519: a category the message itself settles (Safaricom airtime and bundles), else empty.
  final String category;

  /// mpesa or bank.
  final String source;
  final String institution;
  final bool out;
  final double amount;
  final String currency;
  final DateTime at;

  /// The dedupe key the ledger NOTE carries: `mpesa:<code>` or `bank:<ref or hash>`.
  final String key;
  final String raw;
  String? accountId;
  final double fee;

  /// The balance the message states, in [currency].
  final double? balance;
  final String payee;
  final bool subscription;
  final bool viaPaypal;

  /// One of his own accounts the counterparty names, on an outflow.
  String? toOwn;

  /// The counterparty is one of his own accounts, on an inflow.
  bool fromOwn;
  final String label;

  /// A movement between his own wallets that is never income or spending (M-Shwari, Fuliza).
  final bool internal;

  /// Set by [pairTransfers]: this outflow is a transfer to [toOwn]; this inflow is the receiving side, not written.
  bool transfer = false;
  bool receivingSide = false;

  double get signed => out ? -(amount + fee) : amount;
}

/// A stable short hash (FNV-1a), so a message without a bank reference has the same key on every read.
String stableHash(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(36);
}

/// The register's M-Pesa entry for a SIM: the one mapped to it, else the only M-Pesa entry when there is just one.
RegisterEntry? mpesaEntryFor(List<RegisterEntry> register, String? sim) {
  final lines = register.where((e) => e.isMpesa && e.kind != 'debt').toList();
  if (sim != null) {
    final mapped = lines.where((e) => e.sim == sim).toList();
    if (mapped.length == 1) return mapped.single;
  }
  final unmapped = lines.where((e) => e.sim.isEmpty).toList();
  return lines.length == 1 ? lines.single : (sim == null && unmapped.length == 1 ? unmapped.single : null);
}

/// The own account a piece of text names: a bank (by institution) with the last four digits that follow, or one of
/// his M-Pesa lines by its phone's last four. Null when it names none of his.
RegisterEntry? ownAccountNamed(List<RegisterEntry> register, String text, {String? exceptId, String? exceptLast4}) {
  final low = text.toLowerCase();
  final digits = RegExp(r'[\dX*x•]{4,}').allMatches(text).map((m) => m.group(0)!).toList();
  final tails = {for (final d in digits) if (RegExp(r'\d{4}$').hasMatch(d)) d.substring(d.length - 4)};
  for (final e in register) {
    // The message's own account (and its other currencies, or the card it was used with) is never its counterparty.
    if (e.id == exceptId || e.last4.isEmpty || e.last4 == exceptLast4) continue;
    if (!tails.contains(e.last4)) continue;
    if (e.isMpesa) {
      if (low.contains('m-pesa') || low.contains('mpesa') || RegExp(r'\b0?7\d|2547').hasMatch(text)) return e;
      continue;
    }
    if (e.institution.isNotEmpty && low.contains(e.institution.toLowerCase())) return e;
    // A bank alert naming another of his accounts at the same bank: "to a/c ...1234".
    if (RegExp(r'a/?c|account', caseSensitive: false).hasMatch(text)) return e;
  }
  return null;
}

/// One M-Pesa message as movements on the register (M-Shwari and Fuliza stay internal, as mpesa_accounts reads them).
Move? moveFromMpesa(SmsMessage m, MpesaEvent e, List<RegisterEntry> register) {
  if (!(e.isInflow || e.isOutflow || e.isInternal)) return null;
  final entry = mpesaEntryFor(register, m.sim);
  final account = entry?.id ?? smsAccountFor(m, e);
  final text = '${e.counterparty ?? ''} ${e.phone ?? ''} ${e.account ?? ''}';
  final own = ownAccountNamed(register, text, exceptId: entry?.id);
  final p = normalizePayee(e.counterparty);
  return Move(
    source: 'mpesa',
    institution: 'Safaricom',
    out: e.isOutflow || e.kind == MpesaKind.toSavings || e.kind == MpesaKind.fulizaRepay,
    amount: e.amount,
    currency: 'KES',
    at: e.at ?? m.receivedAt,
    key: 'mpesa:${e.code ?? stableHash(e.raw)}',
    raw: e.raw,
    accountId: account,
    fee: e.cost ?? 0,
    balance: e.wallet == MpesaWallet.savings ? null : e.balance,
    payee: p.payee.isEmpty ? (e.counterparty ?? '') : p.payee,
    subscription: p.subscription,
    viaPaypal: p.viaPaypal,
    toOwn: e.isOutflow ? own?.id : null,
    fromOwn: e.isInflow && own != null,
    label: 'M-Pesa ${e.kind.name}',
    internal: e.isInternal,
    // BI26121519 (Sconl, 15 Dec 2026: "a lot goes into safaricom for airtime, these transactions need to be logged
    // accurately"): airtime and anything paid to Safaricom itself (bundles, offers) is airtime, from Safaricom.
    category: isSafaricomAirtime(e) ? 'airtime' : '',
    coded: e.code != null,
  );
}

/// Airtime, or a payment to Safaricom itself (data bundles, offers, Okoa repayments). Pure, so it is tested.
bool isSafaricomAirtime(MpesaEvent e) {
  if (e.kind == MpesaKind.airtime) return true;
  if (!e.isOutflow) return false;
  final who = '${e.counterparty ?? ''} ${e.account ?? ''}'.toLowerCase();
  return who.contains('safaricom') && !who.contains('safaricom home') && !who.contains('postpay');
}

/// BI26121519: a fingerprint of a movement that does not depend on the message's wording or its code: direction,
/// amount, currency and the minute it happened. Two messages for one payment (a resend, a code-less notice beside the
/// coded one) share it. Pure, so it is tested.
String moveFingerprint(Move m) {
  final t = m.at.toUtc();
  final minute = DateTime.utc(t.year, t.month, t.day, t.hour, t.minute).millisecondsSinceEpoch ~/ 60000;
  return 'fp:${m.source}|${m.out ? 'out' : 'in'}|${m.currency}|${m.amount.toStringAsFixed(2)}|$minute';
}

/// The fingerprint as kept among the known keys: `#c` when the movement carries a real transaction code or bank
/// reference, `#h` when its key is only a hash of the message text.
String moveFingerprintKey(Move m) => '${moveFingerprint(m)}${m.coded ? '#c' : '#h'}';

/// One bank or card alert as a movement, placed on the register by institution and last four.
Move moveFromBank(SmsMessage m, BankEvent e, List<RegisterEntry> register) {
  // A debit card's charge is placed on the account it draws on (BI26121238).
  final entry = accountFor(register, institution: e.institution, last4: e.last4, currency: e.currency);
  final p = normalizePayee(e.payee);
  final own = ownAccountNamed(register, '${e.payee ?? ''} ${e.raw}', exceptId: entry?.id, exceptLast4: e.last4);
  return Move(
    source: 'bank',
    institution: e.institution,
    out: e.isOutflow,
    amount: e.amount,
    currency: e.currency,
    at: e.at ?? m.receivedAt,
    key: 'bank:${e.ref != null ? '${e.institution}-${e.ref}' : stableHash(e.key)}',
    coded: e.ref != null,
    raw: e.raw,
    accountId: entry?.id,
    fee: e.fee ?? 0,
    balance: e.balanceCurrency == null || e.balanceCurrency == e.currency ? e.balance : null,
    payee: p.payee,
    subscription: p.subscription,
    viaPaypal: p.viaPaypal,
    toOwn: e.isOutflow ? own?.id : null,
    fromOwn: e.isInflow && own != null,
    label: '${e.institution} ${e.card ? 'card' : (e.isOutflow ? 'debit' : 'credit')}',
  );
}

/// Pair transfers between his own accounts. [moves] in any order; flags are set in place.
void pairTransfers(List<Move> moves, {Duration window = const Duration(hours: 48)}) {
  final ordered = [...moves]..sort((a, b) => a.at.compareTo(b.at));
  final used = <Move>{};
  for (final o in ordered) {
    if (!o.out || o.internal || o.accountId == null) continue;
    Move? match;
    for (final i in ordered) {
      if (i.out || i.internal || used.contains(i) || i.accountId == null || i.accountId == o.accountId) continue;
      if (i.currency != o.currency || (i.amount - o.amount).abs() > 0.01) continue;
      if (i.at.difference(o.at).abs() > window) continue;
      if (o.toOwn != null && o.toOwn != i.accountId) continue;
      match = i;
      break;
    }
    if (match != null) {
      used.add(match);
      o.transfer = true;
      o.toOwn = match.accountId;
      match.transfer = true;
      match.receivingSide = true;
    } else if (o.toOwn != null) {
      o.transfer = true;
    }
  }
  for (final i in ordered) {
    if (!i.out && i.fromOwn && !i.receivingSide) {
      i.transfer = true;
      i.receivingSide = true;
    }
  }
}

/// The ledger writes for one movement, after pairing: nothing for a receiving side, one transfer for a sending side,
/// otherwise the income or expense and its fee.
List<Map<String, dynamic>> moveBodies(Move m) {
  final date = m.at.toIso8601String().substring(0, 10);
  final tags = <String>['sms', m.source, if (m.accountId != null) m.accountId! else 'unattributed'];
  final fee = m.fee > 0
      ? {
          'type': 'expense',
          'amount': m.fee,
          'date': date,
          'currency': m.currency,
          'category': 'fees',
          'description': '${m.label} fee',
          'vendor': m.source == 'mpesa' ? 'Safaricom' : m.institution,
          'account': ?m.accountId,
          'tags': [...tags, 'fee'],
          'note': '${m.key}-fee',
        }
      : null;
  if (m.receivingSide) return const [];
  if (m.internal) return [?fee];
  if (m.transfer) {
    return [
      {
        'type': 'transfer',
        'amount': m.amount,
        'date': date,
        'currency': m.currency,
        'category': 'transfer',
        'description': 'Transfer between my accounts',
        'account': ?m.accountId,
        'tags': [...tags, 'transfer', ?m.toOwn],
        'note': '${m.key} to:${m.toOwn ?? '-'}',
      },
      ?fee,
    ];
  }
  final via = m.viaPaypal ? ' via PayPal' : '';
  return [
    {
      'type': m.out ? 'expense' : 'income',
      'amount': m.amount,
      'date': date,
      'currency': m.currency,
      if (m.subscription) 'category': 'subscriptions' else if (m.category.isNotEmpty) 'category': m.category,
      'description': m.category == 'airtime'
          ? 'Airtime and bundles${m.payee.isEmpty || m.payee.toLowerCase() == 'airtime' ? '' : ': ${m.payee}'}'
          : (m.payee.isEmpty ? m.label : '${m.label}: ${m.payee}$via'),
      if (m.category == 'airtime') 'vendor': 'Safaricom' else if (m.payee.isNotEmpty) 'vendor': m.payee,
      'account': ?m.accountId,
      'tags': [...tags, if (m.subscription) 'subscription', if (m.viaPaypal) 'paypal'],
      'note': [m.key, if (m.balance != null) 'balance ${m.balance}'].join(' '),
    },
    ?fee,
  ];
}

/// Every dedupe key a page of ledger rows already carries (`mpesa:` and `bank:` in the NOTE).
Set<String> moveKeysIn(List<Map<String, dynamic>> items) {
  final re = RegExp(r'\b((?:mpesa|bank):[A-Za-z0-9\-]{4,40})', caseSensitive: false);
  final out = <String>{};
  for (final t in items) {
    for (final m in re.allMatches('${t['NOTE'] ?? t['note'] ?? ''}')) {
      final k = m.group(1)!;
      if (k.endsWith('-fee')) continue;
      out.add(k.startsWith(RegExp('mpesa:', caseSensitive: false)) ? 'mpesa:${k.substring(6).toUpperCase()}' : k);
    }
  }
  return out;
}

/// Where each account stands after this read: rolled forward from its ledger balance (or its opening, the first time)
/// with the movements after [since], each stated balance checked and then taken.
Map<String, RollResult> rollAccounts(List<RegisterEntry> register, List<Move> moves, Map<String, DateTime> since) {
  final out = <String, RollResult>{};
  for (final e in register) {
    if (e.isDebitCard) continue;
    final mine = [
      for (final m in moves)
        if (m.accountId == e.id && m.currency == e.currency)
          (m.at, m.receivingSide || m.transfer ? (m.out ? -m.amount - m.fee : m.amount) : m.signed, m.balance),
      // The receiving side of a transfer into this account.
      for (final m in moves)
        if (m.transfer && !m.receivingSide && m.toOwn == e.id && m.accountId != e.id && m.currency == e.currency &&
            !moves.any((x) => x.receivingSide && x.accountId == e.id && (x.amount - m.amount).abs() <= 0.01))
          (m.at, m.amount, null),
    ];
    final from = since[e.id];
    final usable = [for (final x in mine) if (from == null || x.$1.isAfter(from)) x];
    if (usable.isEmpty) continue;
    final base = from == null ? e : RegisterEntry(id: e.id, name: e.name, opening: e.balance ?? e.opening, asOf: '', currency: e.currency);
    out[e.id] = rollForward(base, usable);
  }
  return out;
}

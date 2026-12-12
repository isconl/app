/// BI26121238 (Sconl, 12 Dec 2026: "QFloat must know every account and how money flows between and out of them"):
/// the accounts register. Each of his accounts is a ledger account (pulse finance/accounts) whose NOTE carries the
/// register fields, so no server change is needed and the ledger stays the one store:
///
///   reg:kind=bank;inst=KCB;last4=0000;cur=KES;owner=business;open=10.00;asof=2026-12-12;group=...;sim=...
///
/// kind is one of [accountTypes]; inst the bank or provider; last4 the last four digits of the account, card or (for
/// an M-Pesa line) the phone number, never more; cur one currency per ledger account, so a multicurrency card is one
/// account per currency sharing a [group]; owner personal or business; open and asof the opening balance and the day
/// it was true. Nothing about any real account lives in this code: the register is data, entered in the app.
library;

import 'ledger_tools.dart';

class RegisterEntry {
  const RegisterEntry({
    required this.id,
    required this.name,
    this.kind = 'bank',
    this.institution = '',
    this.last4 = '',
    this.currency = 'KES',
    this.business = false,
    this.opening = 0,
    this.asOf = '',
    this.group = '',
    this.sim = '',
    this.linked = '',
    this.balance,
  });

  final String id, name, kind, institution, last4, currency, group, sim;

  /// A debit card has no balance of its own: [linked] is the id of the account its charges draw on. Empty for a
  /// prepaid card, which is an account in its own right.
  final String linked;

  bool get isDebitCard => isCard && linked.isNotEmpty;
  final bool business;
  final double opening;

  /// yyyy-mm-dd, the day [opening] was true.
  final String asOf;

  /// The ledger's current balance, when read from it.
  final double? balance;

  bool get isMpesa => kind == 'mobile-money' || institution.toLowerCase().contains('safaricom') || institution.toLowerCase().contains('m-pesa');
  bool get isCard => kind == 'card';

  /// How the account reads in a list: "KCB card ···0000 (USD)".
  String get label => '$name${last4.isEmpty ? '' : ' ···$last4'}';

  RegisterEntry copyWith({String? sim, double? balance}) => RegisterEntry(
      id: id, name: name, kind: kind, institution: institution, last4: last4, currency: currency, business: business,
      opening: opening, asOf: asOf, group: group, sim: sim ?? this.sim, linked: linked, balance: balance ?? this.balance);

  /// The register fields as the ledger NOTE carries them.
  String get note => 'reg:${[
        'kind=$kind',
        if (institution.isNotEmpty) 'inst=${_safe(institution)}',
        if (last4.isNotEmpty) 'last4=$last4',
        'cur=$currency',
        'owner=${business ? 'business' : 'personal'}',
        'open=${opening.toStringAsFixed(2)}',
        if (asOf.isNotEmpty) 'asof=$asOf',
        if (group.isNotEmpty) 'group=${_safe(group)}',
        if (sim.isNotEmpty) 'sim=$sim',
        if (linked.isNotEmpty) 'linked=$linked',
      ].join(';')}';

  /// The ledger write that creates or updates this account.
  Map<String, dynamic> body({bool withBalance = true}) => {
        'id': id,
        'name': name,
        'type': kind,
        'institution': institution.isEmpty ? '-' : institution,
        'currency': currency,
        // A debit card's money is its account's: it holds none itself, so it never adds to net worth.
        if (withBalance) 'balance': isDebitCard ? '0.00' : (balance ?? opening).toStringAsFixed(2),
        'note': note,
      };
}

String _safe(String s) => s.replaceAll(RegExp(r'[;=\t\n\r]'), ' ').trim();

/// Only the last four digits are ever kept; anything else typed is cut to them.
String last4Of(String s) {
  final d = s.replaceAll(RegExp(r'\D'), '');
  return d.length <= 4 ? d : d.substring(d.length - 4);
}

/// The register entry a ledger account holds, or null when its note carries none.
RegisterEntry? registerEntryOf(LedgerAccount a) {
  final m = RegExp(r'reg:([^\n]*)').firstMatch(a.note);
  if (m == null) return null;
  final f = <String, String>{};
  for (final part in m.group(1)!.split(';')) {
    final i = part.indexOf('=');
    if (i > 0) f[part.substring(0, i).trim()] = part.substring(i + 1).trim();
  }
  return RegisterEntry(
    id: a.id,
    name: a.name,
    kind: f['kind'] ?? (a.type.isEmpty ? 'bank' : a.type),
    institution: f['inst'] ?? a.institution,
    last4: last4Of(f['last4'] ?? ''),
    currency: (f['cur'] ?? 'KES').toUpperCase(),
    business: f['owner'] == 'business',
    opening: double.tryParse(f['open'] ?? '') ?? 0,
    asOf: f['asof'] ?? '',
    group: f['group'] ?? '',
    sim: f['sim'] ?? '',
    linked: f['linked'] ?? '',
    balance: a.amount,
  );
}

String _slug(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');

/// The entries one add-account form makes: one per currency (a multicurrency card is two or more), sharing a group.
/// [openings] maps a currency to its opening balance.
List<RegisterEntry> registerEntriesFromForm({
  required String name,
  required String kind,
  required String institution,
  required String last4,
  required List<String> currencies,
  required bool business,
  required Map<String, double> openings,
  required String asOf,
  String id = '',
  String linked = '',
}) {
  final curs = [for (final c in currencies) if (c.trim().isNotEmpty) c.trim().toUpperCase()];
  if (curs.isEmpty) curs.add('KES');
  final l4 = last4Of(last4);
  final base = id.isNotEmpty ? id : 'acc-${_slug(institution.isEmpty ? kind : institution)}-${_slug(kind)}${l4.isEmpty ? '-${_slug(name)}' : '-$l4'}';
  final multi = curs.length > 1;
  return [
    for (final c in curs)
      RegisterEntry(
        id: multi && id.isEmpty ? '$base-${c.toLowerCase()}' : base,
        name: multi ? '$name ($c)' : name,
        kind: kind,
        institution: institution,
        last4: l4,
        currency: c,
        business: business,
        opening: openings[c] ?? 0,
        asOf: asOf,
        group: multi ? base : '',
        linked: kind == 'card' ? linked : '',
      ),
  ];
}

/// The account an SMS's money moved in: the attributed entry, or for a debit card the account it draws on.
RegisterEntry? accountFor(List<RegisterEntry> register, {required String institution, String? last4, String? currency}) {
  final e = attribute(register, institution: institution, last4: last4, currency: currency);
  if (e == null || !e.isDebitCard) return e;
  for (final x in register) {
    if (x.id == e.linked) return x;
  }
  return null;
}

/// The register entry an SMS speaks for: same institution and last four, the currency breaking a tie (a multicurrency
/// card). With no last four in the message, the institution's only entry in that currency. Null when it cannot be
/// told: an unattributed movement is shown as such, never placed on a guess.
RegisterEntry? attribute(List<RegisterEntry> register, {required String institution, String? last4, String? currency}) {
  final want = institution.toLowerCase();
  bool inst(RegisterEntry e) {
    final have = e.institution.toLowerCase();
    return have.isNotEmpty && (have.contains(want) || want.contains(have));
  }
  final same = register.where(inst).toList();
  if (same.isEmpty) return null;
  if (last4 != null && last4.isNotEmpty) {
    final byLast = same.where((e) => e.last4 == last4).toList();
    if (byLast.isEmpty) return null;
    if (byLast.length == 1) return byLast.single;
    final byCur = byLast.where((e) => currency != null && e.currency == currency.toUpperCase()).toList();
    return byCur.length == 1 ? byCur.single : null;
  }
  final byCur = same.where((e) => currency == null || e.currency == currency.toUpperCase()).toList();
  return byCur.length == 1 ? byCur.single : null;
}

/// One account's balance rolled forward from its opening, checked against each balance an SMS stated.
class RollResult {
  RollResult(this.balance, this.gaps, this.checked);
  final double balance;

  /// Stated balances that did not match the rolled figure (the stated one then wins and rolling goes on from it).
  final int gaps;
  final int checked;
}

/// [moves] are (when, signed amount in the account's currency, stated balance or null), any order. Moves before the
/// opening day are ignored: the opening balance already holds them.
RollResult rollForward(RegisterEntry e, List<(DateTime, double, double?)> moves) {
  final from = DateTime.tryParse(e.asOf);
  final ordered = [...moves]..sort((a, b) => a.$1.compareTo(b.$1));
  var bal = e.opening;
  var gaps = 0, checked = 0;
  for (final (at, delta, stated) in ordered) {
    if (from != null && at.isBefore(from)) continue;
    bal += delta;
    if (stated != null) {
      checked++;
      if ((bal - stated).abs() > 0.01) gaps++;
      bal = stated;
    }
  }
  return RollResult(double.parse(bal.toStringAsFixed(2)), gaps, checked);
}

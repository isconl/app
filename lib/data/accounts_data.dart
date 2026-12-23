/// BI26102401: everything the Accounts space reads and writes, behind one typed interface.
///
/// The register lives in vault's personal tier and is served by hub under /api/accounts (the hub and vault halves are
/// their own commits). Until they are live the space runs on [FakeAccountsApi]; [HttpAccountsApi] speaks this contract:
///
///   GET  /api/accounts/addresses                 -> {items:[address]}
///   POST /api/accounts/addresses {address}       -> {item}
///   GET  /api/accounts/signups                   -> {items:[signup]}
///   POST /api/accounts/signups   {signup}        -> {item}
///   GET  /api/accounts/seats                     -> {items:[seat]}   (usage from slate GET /api/usage)
///   POST /api/accounts/import    {rows}          -> {added}
///
/// BI26102402 (sign-up discovery from mail headers, and the optional breach check):
///   POST /api/accounts/discover                  -> {scanned,failed,added,updated,mailboxes}   (headers only)
///   GET  /api/accounts/suggestions               -> {items:[suggestion]}
///   POST /api/accounts/suggestions/decide {id,decision: accept|never|later} -> {id,state}
///   GET  /api/accounts/breaches                  -> {enabled,line,items:[{address,breach,date,notified}]}
///   POST /api/accounts/breaches/notified         -> {notified}
///
/// BI26102403 (money out beside money in, for the home card):
///   GET  /api/accounts/spend?month=YYYY-MM       -> {totals:[{currency,monthly}], renewals:[{id,service,amount,currency,renewsOn}], unknownCost}
///
/// Never stored or shown: passwords, recovery codes, 2FA seeds, API keys, cookies. Only the Bitwarden item NAME is kept.
library;

import '../api/client.dart';
import '../util/fmt.dart' as fmt;

class AccountsException implements Exception {
  const AccountsException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// mine | not mine; purpose; status. Strings, so the server can add values without an app release.
class AccountAddress {
  const AccountAddress({
    required this.address,
    this.provider = '',
    this.purpose = 'personal',
    this.status = 'active',
    this.mine = true,
    this.recoveryAddress = '',
    this.recoveryPhoneLast2 = '',
    this.twoFa = '',
    this.bitwardenItem = '',
    this.created,
    this.closed,
    this.note = '',
    this.lastSeen,
    this.lastSeenSource = '',
  });
  final String address, provider, purpose, status, recoveryAddress, recoveryPhoneLast2, twoFa, bitwardenItem, note, lastSeenSource;
  final bool mine;
  final DateTime? created, closed, lastSeen;

  bool get closedOut => status == 'closed';

  static DateTime? _d(Object? v) => v == null || '$v'.isEmpty ? null : DateTime.tryParse('$v');

  static AccountAddress from(Map<String, dynamic> m) => AccountAddress(
        address: fmt.s(m['address']),
        provider: fmt.s(m['provider']),
        purpose: fmt.s(m['purpose']).isEmpty ? 'personal' : fmt.s(m['purpose']),
        status: fmt.s(m['status']).isEmpty ? 'active' : fmt.s(m['status']),
        mine: m['mine'] == null ? true : fmt.b(m['mine']),
        recoveryAddress: fmt.s(m['recovery_address']),
        recoveryPhoneLast2: fmt.s(m['recovery_phone_last2']),
        twoFa: fmt.s(m['two_fa']),
        bitwardenItem: fmt.s(m['bitwarden_item']),
        created: _d(m['created']),
        closed: _d(m['closed']),
        note: fmt.s(m['note']),
        lastSeen: _d(m['last_seen']),
        lastSeenSource: fmt.s(m['last_seen_source']),
      );

  Map<String, dynamic> toJson() => {
        'address': address,
        'provider': provider,
        'purpose': purpose,
        'status': status,
        'mine': mine,
        'recovery_address': recoveryAddress,
        'recovery_phone_last2': recoveryPhoneLast2,
        'two_fa': twoFa,
        'bitwarden_item': bitwardenItem,
        'created': created?.toIso8601String(),
        'closed': closed?.toIso8601String(),
        'note': note,
      };
}

class SignUp {
  const SignUp({
    required this.service,
    required this.address,
    this.url = '',
    this.plan = '',
    this.monthlyCost = 0,
    this.currency = 'USD',
    this.renewal,
    this.twoFaOn = false,
    this.bitwardenItem = '',
    this.status = 'active',
    this.lastSeen,
    this.lastSeenSource = '',
    this.retire = const {},
  });
  final String service, address, url, plan, currency, bitwardenItem, status, lastSeenSource;

  /// BI26121009: the retirement checklist for a retiring or retired account (export, hold_snapshot, verified_count,
  /// deleted), as pulse sends it once it takes those fields. Read only here; empty until then.
  final Map<String, String> retire;

  bool get retiring => status == 'retiring' || status == 'retired';
  final double monthlyCost;
  final DateTime? renewal, lastSeen;
  final bool twoFaOn;

  bool get costsMoney => monthlyCost > 0;
  bool renewsWithin(int days, DateTime now) => renewal != null && !renewal!.isBefore(DateTime(now.year, now.month, now.day)) && renewal!.difference(now).inDays < days;

  static SignUp from(Map<String, dynamic> m) => SignUp(
        service: fmt.s(m['service']),
        address: fmt.s(m['address']),
        url: fmt.s(m['url']),
        plan: fmt.s(m['plan']),
        monthlyCost: fmt.d(m['monthly_cost']),
        currency: fmt.s(m['currency']).isEmpty ? 'USD' : fmt.s(m['currency']),
        renewal: AccountAddress._d(m['renewal']),
        twoFaOn: fmt.b(m['two_fa_on']),
        bitwardenItem: fmt.s(m['bitwarden_item']),
        status: fmt.s(m['status']).isEmpty ? 'active' : fmt.s(m['status']),
        lastSeen: AccountAddress._d(m['last_seen']),
        lastSeenSource: fmt.s(m['last_seen_source']),
        retire: {for (final e in fmt.m(m['retire']).entries) if (fmt.s(e.value).isNotEmpty) e.key: fmt.s(e.value)},
      );

  Map<String, dynamic> toJson() => {
        'service': service,
        'address': address,
        'url': url,
        'plan': plan,
        'monthly_cost': monthlyCost,
        'currency': currency,
        'renewal': renewal?.toIso8601String(),
        'two_fa_on': twoFaOn,
        'bitwarden_item': bitwardenItem,
        'status': status,
      };
}

/// A Claude or agy (Gemini) account with its live usage from slate.
class AiSeat {
  const AiSeat({
    required this.account,
    required this.provider,
    this.address = '',
    this.paidBy = '',
    this.plan = '',
    this.fiveHourPct,
    this.fiveHourResets,
    this.sevenDayPct,
    this.sevenDayResets,
    this.machine = '',
    this.sessionsToday = 0,
    this.resetsAt,
    this.geminiResetsAt,
    this.windowH = 168,
    this.status = 'unknown',
    this.nextFreeAt,
    this.allFreeAt,
    this.rank = 0,
    this.resetSource = '',
  });
  final String account, provider, address, paidBy, plan, machine;
  final double? fiveHourPct, sevenDayPct;
  final DateTime? fiveHourResets, sevenDayResets;
  final int sessionsToday;

  /// BI26110301: when each quota pool resets (main: Claude and GPT, or a Claude seat's week; Gemini: agy's Gemini
  /// group), the window in hours, and pulse's ranking: status is available, unknown, partial or waiting.
  final DateTime? resetsAt, geminiResetsAt, nextFreeAt, allFreeAt;
  final double windowH;
  final String status, resetSource;
  final int rank;

  bool get isAgy => provider == 'agy';

  /// WI26122351: since 30 Nov 2026 agy's free plan serves Gemini 4 Hydrogen only; Claude 5.5 needs Google AI Pro or
  /// Ultra (not a trial), and GPT-OSS is gone. A seat whose plan names neither Pro nor Ultra is read as free.
  bool get agyPaid => isAgy && RegExp(r'\b(pro|ultra)\b', caseSensitive: false).hasMatch(plan) && !RegExp(r'trial', caseSensitive: false).hasMatch(plan);

  /// The models this seat can run, for the seat card.
  String get models => !isAgy ? '' : (agyPaid ? 'Claude Sonnet 5.5, Claude Opus 5.5, Gemini' : 'Gemini 4 Hydrogen only (free plan, no Claude)');

  /// BI26121009: true when some machine has reported this seat's usage. pulse marks a seat "available" by default,
  /// so a seat nobody has read must not be shown as free.
  bool get hasReading =>
      fiveHourPct != null || sevenDayPct != null || sessionsToday > 0 || machine.isNotEmpty || resetsAt != null || geminiResetsAt != null;

  /// The status to show: "unread" when no reading backs pulse's "available".
  String get shownStatus => !hasReading && status == 'available' ? 'unread' : status;

  static AiSeat from(Map<String, dynamic> m) => AiSeat(
        resetsAt: AccountAddress._d(m['resets_at']),
        geminiResetsAt: AccountAddress._d(m['gemini_resets_at']),
        windowH: m['window_h'] == null ? 168 : fmt.d(m['window_h']),
        status: fmt.s(m['status']).isEmpty ? 'unknown' : fmt.s(m['status']),
        nextFreeAt: AccountAddress._d(m['next_free_at']),
        allFreeAt: AccountAddress._d(m['all_free_at']),
        rank: fmt.i(m['rank']),
        resetSource: fmt.s(m['reset_source']),
        account: fmt.s(m['account']),
        provider: fmt.s(m['provider']),
        address: fmt.s(m['address']),
        paidBy: fmt.s(m['paid_by']),
        plan: fmt.s(m['plan']),
        fiveHourPct: m['five_hour_pct'] == null ? null : fmt.d(m['five_hour_pct']),
        fiveHourResets: AccountAddress._d(m['five_hour_resets']),
        sevenDayPct: m['seven_day_pct'] == null ? null : fmt.d(m['seven_day_pct']),
        sevenDayResets: AccountAddress._d(m['seven_day_resets']),
        machine: fmt.s(m['machine']),
        sessionsToday: fmt.i(m['sessions_today']),
      );
}

/// "2d 4h", "3h 20m", "12m": how long until [at], from [now]. Past or null reads "now".
String untilLabel(DateTime? at, DateTime now) {
  if (at == null || !at.isAfter(now)) return 'now';
  final d = at.difference(now);
  if (d.inDays >= 1) return '${d.inDays}d ${d.inHours % 24}h';
  if (d.inHours >= 1) return '${d.inHours}h ${d.inMinutes % 60}m';
  return '${d.inMinutes.clamp(1, 59)}m';
}

/// "Thu 15:38", local time.
String whenLabel(DateTime at) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  final l = at.toLocal();
  return '${days[l.weekday - 1]} ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

/// BI26110301: the one line under a seat that says when it can work again.
String seatQuotaLine(AiSeat s, DateTime now) {
  String pool(String name, DateTime? at) => at == null ? '' : (at.isAfter(now) ? '$name in ${untilLabel(at, now)} (${whenLabel(at)})' : '$name free');
  final parts = [
    if (!s.isAgy) pool('Week', s.resetsAt) else if (s.agyPaid) pool('Claude', s.resetsAt),
    if (s.isAgy) pool('Gemini', s.geminiResetsAt),
  ].where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return s.hasReading ? 'No reset time yet' : 'No reading: no machine reports this seat';
  return parts.join(' · ');
}

/// BI26121009: the steps of retiring an account, in order, with their labels.
const retireSteps = <(String, String)>[
  ('export', 'Export taken'),
  ('hold_snapshot', 'In hold (snapshot)'),
  ('verified_count', 'Count verified'),
  ('deleted', 'Deleted by Sconl'),
];

/// Warns on an address that is the only recovery route for [threshold] or more others.
Map<String, List<String>> recoveryChain(List<AccountAddress> all) {
  final out = <String, List<String>>{};
  for (final a in all) {
    if (a.recoveryAddress.isEmpty) continue;
    (out[a.recoveryAddress.toLowerCase()] ??= []).add(a.address);
  }
  return out;
}

const recoveryWarnThreshold = 3;

/// Addresses that recover [recoveryWarnThreshold] or more others.
List<String> recoverySinglePoints(List<AccountAddress> all) =>
    [for (final e in recoveryChain(all).entries) if (e.value.length >= recoveryWarnThreshold) e.key];

/// Secret-shape scan for free text (notes). A hit refuses the save; the text is never echoed back.
class SecretGuard {
  static final _shapes = <RegExp>[
    RegExp(r'gh[pousr]_[A-Za-z0-9]{20,}'),
    RegExp(r'github_pat_[A-Za-z0-9_]{20,}'),
    RegExp(r'sk-[A-Za-z0-9_\-]{20,}'),
    RegExp(r'AKIA[0-9A-Z]{16}'),
    RegExp(r'xox[abprs]-[A-Za-z0-9\-]{10,}'),
    RegExp(r'AIza[0-9A-Za-z_\-]{30,}'),
    RegExp(r'-----BEGIN [A-Z ]*PRIVATE KEY-----'),
    RegExp(r'eyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}'),
    RegExp(r'\b[A-Z2-7]{32,}\b'), // a base32 2FA seed
    RegExp(r'(?:password|passwd|secret|token|api[_ -]?key)\s*[:=]\s*\S{6,}', caseSensitive: false),
  ];

  static bool looksSecret(String text) => _shapes.any((r) => r.hasMatch(text));
}

/// A CSV or pasted-list import: address, service, plan, cost, renewal, note. Refuses secret-looking columns outright.
class ImportPreview {
  const ImportPreview({this.rows = const [], this.refusal});
  final List<SignUp> rows;

  /// Why the whole file was refused, never including any cell value.
  final String? refusal;
  bool get ok => refusal == null;
}

class AccountsImport {
  static final _secretHeader = RegExp(r'pass(word|wd)?|secret|token|totp|otp|recovery|seed|api.?key|private|\bkey\b|cookie|pin\b', caseSensitive: false);
  static const _wanted = {'address', 'service', 'plan', 'cost', 'renewal', 'note'};

  static List<String> _cells(String line) {
    final out = <String>[];
    final b = StringBuffer();
    var q = false;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (c == '"') {
        if (q && i + 1 < line.length && line[i + 1] == '"') {
          b.write('"');
          i++;
        } else {
          q = !q;
        }
      } else if ((c == ',' || c == '\t') && !q) {
        out.add(b.toString().trim());
        b.clear();
      } else {
        b.write(c);
      }
    }
    out.add(b.toString().trim());
    return out;
  }

  static ImportPreview parse(String text) {
    final lines = text.split(RegExp(r'\r?\n')).where((l) => l.trim().isNotEmpty).toList();
    if (lines.isEmpty) return const ImportPreview(refusal: 'The file is empty.');
    final head = _cells(lines.first).map((h) => h.toLowerCase()).toList();
    final joined = head.join(',');
    // Bitwarden, Chrome and Firefox password exports: refused whatever else they hold.
    if (head.contains('login_password') || head.contains('login_totp') || (head.contains('url') && head.contains('password')) || joined.contains('httprealm')) {
      return const ImportPreview(refusal: 'This looks like a password-manager export. It is refused: the register never takes passwords.');
    }
    if (head.any(_secretHeader.hasMatch)) {
      return const ImportPreview(refusal: 'A column looks like a password, token, code or key. The import is refused. Remove it and try again.');
    }
    if (!head.contains('address')) return const ImportPreview(refusal: 'The first row must name the columns, starting with "address".');
    final idx = {for (var i = 0; i < head.length; i++) if (_wanted.contains(head[i])) head[i]: i};
    final rows = <SignUp>[];
    for (final line in lines.skip(1)) {
      final c = _cells(line);
      String at(String k) => idx[k] != null && idx[k]! < c.length ? c[idx[k]!] : '';
      if (SecretGuard.looksSecret(line)) return const ImportPreview(refusal: 'A cell looks like a secret. The import is refused.');
      if (at('address').isEmpty) continue;
      rows.add(SignUp(
        service: at('service'),
        address: at('address'),
        plan: at('plan'),
        monthlyCost: double.tryParse(at('cost')) ?? 0,
        renewal: DateTime.tryParse(at('renewal')),
        status: 'unknown',
      ));
    }
    return ImportPreview(rows: rows);
  }
}

/// A service found in the sender, subject and date of sign-up mail. Nothing reaches the register until it is accepted.
class SignUpSuggestion {
  const SignUpSuggestion({required this.id, required this.service, required this.domain, required this.address, this.firstMail, this.lastMail, this.paid = false, this.count = 0});
  factory SignUpSuggestion.from(Map<String, dynamic> m) => SignUpSuggestion(
        id: fmt.s(m['id']),
        service: fmt.s(m['service']),
        domain: fmt.s(m['domain']),
        address: fmt.s(m['address']),
        firstMail: DateTime.tryParse(fmt.s(m['first_mail'])),
        lastMail: DateTime.tryParse(fmt.s(m['last_mail'])),
        paid: m['paid'] == true,
        count: fmt.i(m['count']),
      );
  final String id, service, domain, address;
  final DateTime? firstMail, lastMail;
  final bool paid;
  final int count;
}

class Breach {
  const Breach({required this.address, required this.breach, this.date, this.notified = false});
  factory Breach.from(Map<String, dynamic> m) => Breach(address: fmt.s(m['address']), breach: fmt.s(m['breach']), date: DateTime.tryParse(fmt.s(m['date'])), notified: m['notified'] == true);
  final String address, breach;
  final DateTime? date;
  final bool notified;
}

/// With no Have I Been Pwned key the line reads "Breach check off: needs a Have I Been Pwned key" and nothing else happens.
class BreachStatus {
  const BreachStatus({this.enabled = false, this.line = offLine, this.items = const []});
  factory BreachStatus.from(Map<String, dynamic> m) => BreachStatus(
        enabled: m['enabled'] == true,
        line: fmt.s(m['line']).isEmpty ? offLine : fmt.s(m['line']),
        items: [for (final x in fmt.lm(m['items'])) Breach.from(x)],
      );
  static const offLine = 'Breach check off: needs a Have I Been Pwned key';
  final bool enabled;
  final String line;
  final List<Breach> items;
  List<Breach> forAddress(String a) => [for (final b in items) if (b.address.toLowerCase() == a.toLowerCase()) b];
  List<Breach> get fresh => [for (final b in items) if (!b.notified) b];
}

class RenewalChip {
  const RenewalChip({required this.id, required this.service, required this.amount, required this.currency, required this.renewsOn});
  factory RenewalChip.from(Map<String, dynamic> m) => RenewalChip(
        id: fmt.s(m['id']),
        service: fmt.s(m['service']),
        amount: (m['amount'] is num) ? (m['amount'] as num).toDouble() : double.tryParse(fmt.s(m['amount'])) ?? 0,
        currency: fmt.s(m['currency']),
        renewsOn: DateTime.tryParse(fmt.s(m['renewsOn'])) ?? DateTime.now(),
      );
  final String id, service, currency;
  final double amount;
  final DateTime renewsOn;

  /// "Claude Team, 2 Nov, USD 30": no address, because the home card can be seen over a shoulder.
  String get label => '$service, ${renewsOn.day} ${fmt.monthsFull[renewsOn.month - 1].substring(0, 3)}, $currency ${amountText(amount)}';

  /// Amber when the renewal is within 3 days.
  bool soon(DateTime now) => DateTime(renewsOn.year, renewsOn.month, renewsOn.day).difference(DateTime(now.year, now.month, now.day)).inDays <= 3;
}

/// This month's sign-up spend, per currency and never converted (no rate is stored, and a made-up rate would mislead).
class SpendSummary {
  const SpendSummary({this.totals = const {}, this.renewals = const [], this.unknownCost = 0});
  factory SpendSummary.from(Map<String, dynamic> m) => SpendSummary(
        totals: {
          for (final t in fmt.lm(m['totals']))
            fmt.s(t['currency']): (t['monthly'] is num) ? (t['monthly'] as num).toDouble() : double.tryParse(fmt.s(t['monthly'])) ?? 0,
        },
        renewals: [for (final r in fmt.lm(m['renewals'])) RenewalChip.from(r)],
        unknownCost: fmt.i(m['unknownCost']),
      );
  final Map<String, double> totals;
  final List<RenewalChip> renewals;
  final int unknownCost;

  bool get empty => totals.isEmpty && unknownCost == 0;

  /// "Out this month: KES 4,200 · USD 45 (3 with no cost set)", or "No paid sign-ups recorded".
  String get line {
    if (empty) return 'No paid sign-ups recorded';
    final money = totals.entries.map((e) => '${e.key} ${amountText(e.value)}').join(' · ');
    final unknown = unknownCost > 0 ? '($unknownCost with no cost set)' : '';
    if (money.isEmpty) return 'Out this month: nothing priced yet $unknown'.trim();
    return 'Out this month: $money${unknown.isEmpty ? '' : ' $unknown'}';
  }
}

/// 4200 -> "4,200"; 45.5 -> "45.50".
String amountText(double v) => v == v.roundToDouble() ? fmt.thousands(v.round()) : v.toStringAsFixed(2);

class ScanResult {
  const ScanResult({this.added = 0, this.mailboxes = 0, this.failed = 0});
  final int added, mailboxes, failed;
}

abstract class AccountsApi {
  Future<List<AccountAddress>> addresses();
  Future<void> addAddress(AccountAddress a);
  Future<List<SignUp>> signUps();
  Future<void> addSignUp(SignUp s);
  Future<List<AiSeat>> seats();

  /// BI26110301: the reset button. The seat's pools reset [hours] from now (null: its window, 168 h); answers the
  /// seats re-ranked by pulse.
  Future<List<AiSeat>> resetSeat(String account, {double? hours});

  /// Puts a seat's reset times back exactly (the Undo after a reset).
  Future<void> restoreSeat(AiSeat s);
  Future<int> importSignUps(List<SignUp> rows);
  Future<ScanResult> scanMail();
  Future<List<SignUpSuggestion>> suggestions();
  Future<void> decide(String id, String decision);
  Future<BreachStatus> breaches();
  Future<void> markBreachesNotified();
  Future<SpendSummary> spend();
}

class HttpAccountsApi implements AccountsApi {
  HttpAccountsApi(this.api);
  final ApiClient api;

  Future<Map<String, dynamic>> _go(Future<dynamic> Function() f) async {
    try {
      return fmt.m(await f());
    } on ApiException catch (e) {
      throw AccountsException(e.message);
    } on OfflineException {
      throw const AccountsException('Offline.');
    }
  }

  @override
  Future<List<AccountAddress>> addresses() async =>
      [for (final m in fmt.lm((await _go(() => api.getJson('/api/accounts/addresses')))['items'])) AccountAddress.from(m)];

  @override
  Future<void> addAddress(AccountAddress a) async {
    if (SecretGuard.looksSecret(a.note)) throw const AccountsException('The note looks like a secret and was not saved.');
    await _go(() => api.postJson('/api/accounts/addresses', {'address': a.toJson()}));
  }

  @override
  Future<List<SignUp>> signUps() async => [for (final m in fmt.lm((await _go(() => api.getJson('/api/accounts/signups')))['items'])) SignUp.from(m)];

  @override
  Future<void> addSignUp(SignUp s) async {
    await _go(() => api.postJson('/api/accounts/signups', {'signup': s.toJson()}));
  }

  @override
  Future<List<AiSeat>> seats() async => [for (final m in fmt.lm((await _go(() => api.getJson('/api/accounts/seats')))['items'])) AiSeat.from(m)];

  @override
  Future<List<AiSeat>> resetSeat(String account, {double? hours}) async {
    final m = await _go(() => api.postJson('/api/accounts/seats/reset', {'account': account, if (hours != null) 'hours': hours}));
    return [for (final x in fmt.lm(m['items'])) AiSeat.from(x)];
  }

  @override
  Future<void> restoreSeat(AiSeat s) async {
    await _go(() => api.postJson('/api/accounts/seats', {
          'seat': {
            'account': s.account, 'provider': s.provider, 'address': s.address, 'paid_by': s.paidBy, 'plan': s.plan,
            'resets_at': s.resetsAt?.toUtc().toIso8601String() ?? '', 'gemini_resets_at': s.geminiResetsAt?.toUtc().toIso8601String() ?? '',
            'reset_source': s.resetSource.isEmpty ? 'undo' : s.resetSource,
          },
        }));
  }

  @override
  Future<int> importSignUps(List<SignUp> rows) async =>
      fmt.i((await _go(() => api.postJson('/api/accounts/import', {'rows': [for (final r in rows) r.toJson()]})))['added']);

  @override
  Future<ScanResult> scanMail() async {
    final m = await _go(() => api.postJson('/api/accounts/discover', {}));
    return ScanResult(added: fmt.i(m['added']), mailboxes: fmt.i(m['mailboxes']), failed: fmt.i(m['failed']));
  }

  @override
  Future<List<SignUpSuggestion>> suggestions() async => [for (final m in fmt.lm((await _go(() => api.getJson('/api/accounts/suggestions')))['items'])) SignUpSuggestion.from(m)];

  @override
  Future<void> decide(String id, String decision) async {
    await _go(() => api.postJson('/api/accounts/suggestions/decide', {'id': id, 'decision': decision}));
  }

  @override
  Future<BreachStatus> breaches() async => BreachStatus.from(await _go(() => api.getJson('/api/accounts/breaches')));

  @override
  Future<void> markBreachesNotified() async {
    await _go(() => api.postJson('/api/accounts/breaches/notified', {}));
  }

  @override
  Future<SpendSummary> spend() async => SpendSummary.from(await _go(() => api.getJson('/api/accounts/spend')));
}

/// In-memory stand-in, seeded with the addresses already on record.
class FakeAccountsApi implements AccountsApi {
  FakeAccountsApi({List<AccountAddress>? addresses, List<SignUp>? signUps, List<AiSeat>? seats, List<SignUpSuggestion>? suggestions, BreachStatus? breaches})
      : _addresses = addresses ?? seedAddresses(),
        _signUps = signUps ?? [],
        _seats = seats ?? [],
        _suggestions = suggestions ?? [],
        _breaches = breaches ?? const BreachStatus();
  final List<AccountAddress> _addresses;
  final List<SignUp> _signUps;
  final List<AiSeat> _seats;
  final List<SignUpSuggestion> _suggestions;
  BreachStatus _breaches;
  final Set<String> dismissed = {};

  static List<AccountAddress> seedAddresses() => const [
        AccountAddress(address: 'sconl.vv@gmail.com', provider: 'Google', purpose: 'work'),
        AccountAddress(address: 'sconl@acexoft.com', provider: 'Microsoft', purpose: 'business'),
        AccountAddress(address: 'admin@acexoft.com', provider: 'Microsoft', purpose: 'business'),
        AccountAddress(address: 'sconl@proton.me', provider: 'Proton', purpose: 'personal'),
        AccountAddress(address: 'evansnyambegavv@gmail.com', provider: 'Google', purpose: 'work', mine: false, note: "The team lead's. The Drive and Atlassian connectors sign in as it."),
      ];

  @override
  Future<List<AccountAddress>> addresses() async => List.of(_addresses);
  @override
  Future<void> addAddress(AccountAddress a) async {
    if (SecretGuard.looksSecret(a.note)) throw const AccountsException('The note looks like a secret and was not saved.');
    _addresses.add(a);
  }

  @override
  Future<List<SignUp>> signUps() async => List.of(_signUps);
  @override
  Future<void> addSignUp(SignUp s) async => _signUps.add(s);
  @override
  Future<List<AiSeat>> seats() async => List.of(_seats);

  /// The fake's clock for resets; tests set it.
  DateTime Function() clock = DateTime.now;

  /// Not pulse's ranking, only enough of it for widget tests: a reset seat goes last.
  @override
  Future<List<AiSeat>> resetSeat(String account, {double? hours}) async {
    final i = _seats.indexWhere((s) => s.account == account);
    final s = _seats.removeAt(i);
    final at = clock().add(Duration(minutes: ((hours ?? s.windowH) * 60).round()));
    _seats.add(AiSeat(
        account: s.account, provider: s.provider, address: s.address, paidBy: s.paidBy, plan: s.plan, windowH: s.windowH,
        resetsAt: at, geminiResetsAt: s.isAgy ? at : null, status: 'waiting', nextFreeAt: at, allFreeAt: at, resetSource: 'button'));
    return List.of(_seats);
  }

  @override
  Future<void> restoreSeat(AiSeat s) async {
    _seats.removeWhere((x) => x.account == s.account);
    _seats.insert(0, s);
  }

  @override
  Future<int> importSignUps(List<SignUp> rows) async {
    _signUps.addAll(rows);
    return rows.length;
  }

  @override
  Future<ScanResult> scanMail() async => ScanResult(added: _suggestions.length, mailboxes: 1);
  @override
  Future<List<SignUpSuggestion>> suggestions() async => [for (final x in _suggestions) if (!dismissed.contains(x.id)) x];
  @override
  Future<void> decide(String id, String decision) async {
    final x = _suggestions.firstWhere((e) => e.id == id);
    if (decision == 'accept') {
      _signUps.add(SignUp(service: x.service, address: x.address, url: 'https://${x.domain}', status: x.paid ? 'active' : 'unknown', lastSeen: x.lastMail, lastSeenSource: 'mail'));
    }
    if (decision != 'later') dismissed.add(id);
  }

  @override
  Future<SpendSummary> spend() async => SpendSummary(totals: monthlyTotals(_signUps), unknownCost: unknownCostCount);
  int unknownCostCount = 0;

  @override
  Future<BreachStatus> breaches() async => _breaches;
  @override
  Future<void> markBreachesNotified() async {
    _breaches = BreachStatus(enabled: _breaches.enabled, line: _breaches.line, items: [for (final b in _breaches.items) Breach(address: b.address, breach: b.breach, date: b.date, notified: true)]);
  }
}

/// "seen in slate 2h ago" versus "you said 3 Sep": the source is always shown.
String lastSeenLabel(DateTime? at, String source, DateTime now) {
  if (at == null) return 'never seen';
  final d = now.difference(at);
  final ago = d.inDays >= 1 ? '${d.inDays}d ago' : d.inHours >= 1 ? '${d.inHours}h ago' : '${d.inMinutes.clamp(0, 59)}m ago';
  return switch (source) {
    'typed' => 'you said ${at.day} ${fmt.monthsFull[at.month - 1].substring(0, 3)}',
    '' => ago,
    _ => 'seen in $source $ago',
  };
}

/// An address or sign-up unseen for 12 months gets a "close or keep?" prompt once.
bool staleForReview(DateTime? lastSeen, DateTime now) => lastSeen != null && now.difference(lastSeen).inDays > 365;

/// Monthly total per currency over sign-ups that are not cancelled.
Map<String, double> monthlyTotals(List<SignUp> all) {
  final out = <String, double>{};
  for (final s in all) {
    if (s.status == 'cancelled' || s.monthlyCost <= 0) continue;
    out[s.currency] = (out[s.currency] ?? 0) + s.monthlyCost;
  }
  return out;
}

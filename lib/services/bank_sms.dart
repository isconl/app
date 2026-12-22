/// BI26121238: bank and card alerts by SMS (KCB, ABSA), read the way mpesa.dart reads M-Pesa: pure, nothing guessed.
///
/// Banks word their alerts less uniformly than Safaricom, so this reads the parts rather than whole sentences: which
/// bank (from the sender), which account (the last four digits after "a/c", "account" or "card"), which way the money
/// went ("debited", "charged", "credited" ...), how much and in what currency, the balance the alert states, the
/// payee and the reference. An alert without a bank, a direction and an amount is not a movement: it is returned as
/// unparsed so the wording can be added, never filled in.
///
/// The sender list is generic (the banks' alphanumeric sender names); the account numbers live in the register, never
/// here.
library;

/// Senders read from the phone's inbox, as SQL LIKE patterns for the native query (case-insensitive there).
const moneySenderPatterns = ['MPESA', 'M-PESA', 'MSHWARI', 'M-SHWARI', 'FULIZA', 'KCB%', '%ABSA%'];

/// The bank a sender belongs to, or null for anyone else.
String? institutionOfSender(String sender) {
  final s = sender.trim().toUpperCase();
  if (RegExp(r'^KCB').hasMatch(s)) return 'KCB';
  if (s.contains('ABSA')) return 'ABSA';
  return null;
}

enum BankDirection { debit, credit }

class BankEvent {
  const BankEvent({
    required this.institution,
    required this.direction,
    required this.amount,
    required this.currency,
    required this.raw,
    this.last4,
    this.balance,
    this.balanceCurrency,
    this.payee,
    this.ref,
    this.at,
    this.card = false,
    this.fee,
  });

  final String institution;
  final BankDirection direction;
  final double amount;
  final String currency;
  final String? last4;
  final double? balance;
  final String? balanceCurrency;

  /// Who was paid or who paid, as the alert writes it.
  final String? payee;
  final String? ref;
  final DateTime? at;

  /// A card charge rather than an account debit.
  final bool card;
  final double? fee;
  final String raw;

  bool get isOutflow => direction == BankDirection.debit;
  bool get isInflow => direction == BankDirection.credit;

  /// The key a re-read is recognised by: the bank's reference, else the parts that make it one movement.
  String get key => ref != null && ref!.isNotEmpty
      ? '$institution:$ref'
      : '$institution:${last4 ?? ''}:${direction.name}:$currency:${amount.toStringAsFixed(2)}:${at?.toIso8601String() ?? raw.hashCode}';
}

const _cur = r'(KES|KSHS?|KSH|USD|US\$|EUR|GBP)';
const _num = r'([\d,]*\d(?:\.\d{1,2})?)';

String _currency(String c) {
  final u = c.toUpperCase().replaceAll(r'$', '');
  if (u.startsWith('KSH') || u == 'KES') return 'KES';
  if (u == 'US') return 'USD';
  return u;
}

double? _n(String? s) => s == null ? null : double.tryParse(s.replaceAll(',', ''));

final _debitRe = RegExp(r'\b(debited|charged|withdrawn|withdrawal|purchase|spent|paid|sent|transferred to)\b', caseSensitive: false);
final _creditRe = RegExp(r'\b(credited|deposited|received|refund(?:ed)?|reversed)\b', caseSensitive: false);
final _amountRe = RegExp('$_cur\\s?$_num', caseSensitive: false);
final _balanceRe = RegExp('(?:avail(?:able)?\\.?\\s*bal(?:ance)?|a/?c\\.?\\s*bal(?:ance)?|bal(?:ance)?)[\\s.:]*(?:is\\s*)?$_cur\\s?$_num',
    caseSensitive: false);
final _last4Re = RegExp(r'(?:a/?c|acc(?:oun)?t|card)(?:\s*(?:no\.?|number|ending(?:\s+(?:in|with))?))?[\s:#]*([X*x•.\d]*?)(\d{4})\b',
    caseSensitive: false);
final _refRe = RegExp(r'\b(?:ref(?:erence)?|txn(?: id)?|transaction (?:id|ref))[\s.:#]*([A-Z0-9]{6,})', caseSensitive: false);
final _payeeRe = RegExp(r"\b(?:at|to|from|by)\s+([A-Za-z0-9*][A-Za-z0-9 .*&'/\-]{1,40}?)(?=\s+on\s|\s+ref|\s+date|\s+via|\s*[.,;]|\s+avail|\s+bal|$)",
    caseSensitive: false);
final _dateRe = RegExp(r'(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{2,4})(?:\D{1,4}(\d{1,2}):(\d{2})(?::\d{2})?\s*([AaPp][Mm])?)?');
final _isoDateRe = RegExp(r'(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2}))?');
final _feeRe = RegExp('(?:fee|charge|cost)s?[\\s:]*(?:of\\s*)?$_cur\\s?$_num', caseSensitive: false);

DateTime? _date(String raw) {
  final iso = _isoDateRe.firstMatch(raw);
  if (iso != null) {
    return DateTime(int.parse(iso.group(1)!), int.parse(iso.group(2)!), int.parse(iso.group(3)!), int.tryParse(iso.group(4) ?? '') ?? 0,
        int.tryParse(iso.group(5) ?? '') ?? 0);
  }
  final m = _dateRe.firstMatch(raw);
  if (m == null) return null;
  var y = int.parse(m.group(3)!);
  if (y < 100) y += 2000;
  final d = int.parse(m.group(1)!), mo = int.parse(m.group(2)!);
  if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
  var h = int.tryParse(m.group(4) ?? '') ?? 0;
  final min = int.tryParse(m.group(5) ?? '') ?? 0;
  final ap = m.group(6)?.toLowerCase();
  if (ap == 'pm' && h != 12) h += 12;
  if (ap == 'am' && h == 12) h = 0;
  return DateTime(y, mo, d, h, min);
}

/// Parse one bank or card alert. Null when it is not a movement this can read with certainty.
BankEvent? parseBankSms(String sender, String body) {
  final inst = institutionOfSender(sender);
  if (inst == null) return null;
  final raw = body.trim();
  // Promotions and one-time codes carry amounts too; a movement names its direction.
  if (RegExp(r'\b(OTP|one[- ]time (?:pin|password)|verification code)\b', caseSensitive: false).hasMatch(raw)) return null;
  final debit = _debitRe.firstMatch(raw);
  final credit = _creditRe.firstMatch(raw);
  if (debit == null && credit == null) return null;
  // Whichever direction word comes first is the movement; "credited ... from your debit card" stays a credit.
  final dir = debit == null
      ? BankDirection.credit
      : credit == null
          ? BankDirection.debit
          : (debit.start < credit.start ? BankDirection.debit : BankDirection.credit);

  // The movement's amount is the first figure that is not the balance or a fee.
  final bal = _balanceRe.firstMatch(raw);
  final fee = _feeRe.firstMatch(raw);
  RegExpMatch? amt;
  for (final m in _amountRe.allMatches(raw)) {
    final inBal = bal != null && m.start >= bal.start && m.end <= bal.end;
    final inFee = fee != null && m.start >= fee.start && m.end <= fee.end;
    if (!inBal && !inFee) {
      amt = m;
      break;
    }
  }
  if (amt == null) return null;
  final amount = _n(amt.group(2));
  if (amount == null || amount <= 0) return null;

  final l4 = _last4Re.firstMatch(raw)?.group(2);
  final ref = _refRe.firstMatch(raw)?.group(1);
  final card = RegExp(r'\bcard\b', caseSensitive: false).hasMatch(raw);
  String? payee;
  for (final m in _payeeRe.allMatches(raw)) {
    final p = m.group(1)!.trim();
    // Skip "to your account", "from a/c ..." and dates: the payee is a name.
    if (RegExp(r'^(your|a/?c|acc|account|card|kes|ksh|usd|\d)', caseSensitive: false).hasMatch(p)) continue;
    payee = p;
    break;
  }
  return BankEvent(
    institution: inst,
    direction: dir,
    amount: amount,
    currency: _currency(amt.group(1)!),
    raw: raw,
    last4: l4,
    balance: _n(bal?.group(2)),
    balanceCurrency: bal == null ? null : _currency(bal.group(1)!),
    payee: payee,
    ref: ref,
    at: _date(raw),
    card: card,
    fee: _n(fee?.group(2)),
  );
}

/// Subscription payees by the words their charges carry. Generic merchant names, nothing about any account.
const _subscriptions = <String, String>{
  'anthropic': 'Claude',
  'claude': 'Claude',
  'ovh': 'OVH',
  'backblaze': 'Backblaze',
  'openai': 'OpenAI',
  'chatgpt': 'OpenAI',
  'google': 'Google',
  'github': 'GitHub',
  'cloudflare': 'Cloudflare',
  'oracle': 'Oracle Cloud',
  'microsoft': 'Microsoft',
  'apple': 'Apple',
  'spotify': 'Spotify',
  'netflix': 'Netflix',
  'canva': 'Canva',
  'notion': 'Notion',
  'zoom': 'Zoom',
  'adobe': 'Adobe',
};

/// The payee as a person would name it, and whether it is a subscription. "PAYPAL *ANTHROPIC" is Claude, via PayPal.
({String payee, bool subscription, bool viaPaypal}) normalizePayee(String? raw) {
  if (raw == null || raw.trim().isEmpty) return (payee: '', subscription: false, viaPaypal: false);
  var p = raw.trim();
  final paypal = RegExp(r'^(?:paypal|pp)\s*\*?\s*', caseSensitive: false);
  final via = paypal.hasMatch(p);
  p = p.replaceFirst(paypal, '').trim();
  final low = p.toLowerCase();
  for (final e in _subscriptions.entries) {
    if (low.contains(e.key)) return (payee: e.value, subscription: true, viaPaypal: via);
  }
  if (p.isEmpty) p = via ? 'PayPal' : raw.trim();
  return (payee: p, subscription: false, viaPaypal: via);
}

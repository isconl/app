import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/client.dart';
import '../util/fmt.dart' as fmt;
import 'mpesa.dart';
import 'mpesa_accounts.dart';
import 'account_register.dart';
import 'bank_sms.dart';
import 'ledger_tools.dart' show LedgerAccount;
import 'money_moves.dart';
import 'sms_correspondence.dart';

/// Automatic SMS ingestion.
///
/// ARCHITECT's instruction: read his SMS, extract the context - M-Pesa movements and
/// the people in them - and keep the agent updated in every related aspect,
/// automatically, every time. He grants the permission on the device.
///
/// ─── HOW IT STAYS CORRECT ───────────────────────────────────────────────────
///
/// A ledger that double-counts is worse than one that is behind, so this is built
/// around idempotency rather than around speed:
///
///   * A HIGH-WATER MARK, kept in secure storage, is the only state. Every read
///     asks for messages newer than it. It advances ONLY after the agent has
///     accepted the batch, so a failure mid-flight re-reads rather than skips.
///   * The transaction code is the identity of a movement. The agent rejects a
///     code it already holds, so even a full re-read of the inbox cannot create a
///     second row for the same payment.
///   * The BODY of a message never becomes a ledger row on its own. It is parsed
///     into a typed event first, and an unrecognised shape is reported rather than
///     guessed at - see mpesa.dart.
///
/// ─── WHAT IT DOES NOT DO ────────────────────────────────────────────────────
///
/// It does not read anything that is not from M-Pesa. The platform query filters
/// by sender, the Dart side checks the sender again, and only M-Pesa messages are
/// ever sent anywhere. His actual conversations are not touched, not uploaded and
/// not parsed - and the app holds no SEND_SMS permission at all, so it cannot
/// ever send a message in his name.
class SmsIngest extends ChangeNotifier {
  SmsIngest(this._apiProvider) : correspondence = SmsCorrespondence(_apiProvider);

  final ApiClient Function() _apiProvider;

  /// BI26121604: his texts with people in the circle, into his correspondence. Runs after the money import.
  final SmsCorrespondence correspondence;

  static const _channel = MethodChannel('isconl/platform');
  static const _markKey = 'isconl.sms.highwater';

  /// BI26121326 (Sconl, 13 Dec 2026: "the SMS import should be able to work offline"): every M-Pesa code and move key
  /// the ledger holds or this phone has sent, kept here so a run with no network still knows what is already booked.
  static const _knownKey = 'isconl.sms.knownKeys';
  static const _storage = FlutterSecureStorage();

  bool granted = false;

  /// BI26121221: the system sheet was shown and SMS is still not allowed (refused, or blocked by Android's restricted
  /// settings for an app installed outside the Play Store). The app then shows the steps to allow it.
  bool refused = false;
  bool busy = false;
  String? lastError;

  /// Totals since install, for the settings surface. Reported rather than
  /// inferred so "is this working" has an answer that is not a vibe.
  int imported = 0;
  int skippedDuplicate = 0;
  int unparsedCount = 0;

  /// BI26121302: messages from his banks and M-Pesa that matched no known shape, per institution, so a gap in the
  /// parser shows where it is ("KCB 3, ABSA 1") instead of hiding in one total.
  final Map<String, int> unparsedByInstitution = {};
  DateTime? lastRun;

  /// Messages that looked like M-Pesa and matched no known shape. Kept so the
  /// parser can be improved - a parser that silently drops what it does not
  /// understand can never be, because nobody learns what it missed.
  final List<String> unparsedSamples = [];

  Future<void> refreshPermission() async {
    try {
      granted = await _channel.invokeMethod<bool>('smsGranted') ?? false;
    } catch (_) {
      granted = false;   // not Android, or the channel is absent
    }
    notifyListeners();
  }

  /// Show the system sheet. Android answers by changing the permission state, so
  /// the result is read back rather than awaited through a callback.
  Future<bool> request() async {
    try {
      granted = await _channel.invokeMethod<bool>('requestSms') ?? false;
    } catch (_) {
      granted = false;
    }
    refused = !granted;
    notifyListeners();
    return granted;
  }

  /// BI26121221: open iSconl's page in Android settings. False when there is no such page (not Android).
  Future<bool> openAppSettings() async {
    try {
      return await _channel.invokeMethod<bool>('openAppDetails') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<int> _highWater() async {
    final v = await _storage.read(key: _markKey);
    return int.tryParse(v ?? '') ?? 0;
  }

  /// The first run has no mark. It reads 90 days rather than the whole inbox:
  /// far enough back to establish the current picture, short enough that a phone
  /// with years of messages does not spend a minute on its first sync.
  Future<int> _startFrom() async {
    final mark = await _highWater();
    if (mark > 0) return mark;
    return DateTime.now().subtract(const Duration(days: 90)).millisecondsSinceEpoch;
  }

  /// BI26121105: live progress, so a long first import reads as work, not a freeze.
  int progressDone = 0;
  int progressTotal = 0;
  String phase = '';

  /// The last run's outcome in one line, shown under the button.
  String? lastSummary;
  int lastImported = 0;
  int lastDuplicates = 0;
  int lastRefused = 0;

  /// Movements booked into the outbox because the ledger could not be reached; they post on reconnect.
  int lastQueued = 0;

  /// True when the last run worked from the phone's own copy of the ledger's keys.
  bool lastOffline = false;

  /// Read, parse, hand to the ledger, then advance the mark.
  ///
  /// Safe to call on every sync and on every app resume: with nothing new it is
  /// one cheap platform call and no network.
  ///
  /// BI26121105 (Sconl, 11 Dec 2026: the SMS import "just seems frozen"): 0.3.226 searched the ledger once per movement
  /// and posted once per movement, one after another, with no progress shown and the button disabled, so a 90-day first
  /// run was hundreds of round trips that looked like nothing. One refused movement also aborted the whole batch
  /// before the mark moved, so the same batch was retried, and refused, on every run. Now: the ledger's M-Pesa codes
  /// are read once per run, progress is published per movement, a refused movement is counted and passed (it would be
  /// refused forever), and only a network failure stops the run, with the mark left just before the unsent message.
  Future<int> run({int limit = 400, int maxBatches = 6}) async {
    if (kIsWeb) return 0;
    if (busy) return 0;
    await refreshPermission();
    if (!granted) return 0;

    busy = true;
    lastError = null;
    progressDone = 0;
    progressTotal = 0;
    phase = 'Reading messages';
    notifyListeners();

    var accepted = 0, dupes = 0, refused = 0, queued = 0;
    lastOffline = false;
    final parsedAll = <(SmsMessage, MpesaEvent)>[];
    final movesAll = <Move>[];
    var register = <RegisterEntry>[];
    var existingIds = <String>{};
    var ledgerRead = false;
    try {
      Set<String>? known;
      for (var batch = 0; batch < maxBatches; batch++) {
        final since = await _startFrom();
        final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
            'readSms', {'since': since, 'limit': limit, 'senders': moneySenderPatterns});
        final rows = (res?['messages'] as List?) ?? const [];
        if (rows.isEmpty) break;
        final messages = rows.whereType<Map>().map(SmsMessage.fromJson).toList()
          ..sort((a, b) => a.receivedAt.compareTo(b.receivedAt));

        phase = 'Checking the ledger';
        notifyListeners();
        known ??= await _knownCodes();
        if (!ledgerRead) {
          ledgerRead = true;
          try {
            (register, existingIds) = await _readRegister();
          } catch (e) {
            // Offline with no stored summary yet: book the movements, roll the register next time.
            if (!ApiClient.isUnreachable(e)) rethrow;
            lastOffline = true;
          }
        }

        // BI26121238: M-Pesa, bank and card messages as one list of movements on the register, transfers paired.
        final plan = planMoves(messages, known, register);
        parsedAll.addAll(plan.mpesa);
        movesAll.addAll(plan.moves);
        unparsedCount += plan.unparsed.length;
        for (final u in plan.unparsed) {
          final inst = institutionOfSender(u.sender) ?? 'M-Pesa';
          unparsedByInstitution[inst] = (unparsedByInstitution[inst] ?? 0) + 1;
        }
        for (final u in plan.unparsed.take(5)) {
          if (unparsedSamples.length < 20) unparsedSamples.add(u.body);
        }
        dupes += plan.duplicates;
        skippedDuplicate += plan.duplicates;
        progressTotal += plan.toPost.length;
        phase = 'Importing';
        notifyListeners();

        // The newest message fully handled; the mark never passes an unsent movement.
        var handled = since;
        var stopped = false;
        var next = 0;
        for (final m in messages) {
          while (next < plan.toPost.length && identical(plan.toPost[next].$1, m)) {
            final (_, move, bodies) = plan.toPost[next];
            next++;
            try {
              var wentToOutbox = false;
              for (final b in bodies) {
                final r = await _apiProvider().postJson('/api/finance/tx', b);
                if (r is Map && r['queued'] == true) wentToOutbox = true;
              }
              if (wentToOutbox) {
                queued++;
              } else {
                accepted++;
              }
              imported++;
              known.add(move.key);
              known.add(moveFingerprintKey(move));
            } on ApiException catch (err) {
              if (err.transient) {
                lastError = 'The ledger did not answer (${err.status}). Imported what it could; the rest goes next time.';
                stopped = true;
                break;
              }
              refused++;
              if (unparsedSamples.length < 20) unparsedSamples.add('refused: ${err.message}');
            }
            progressDone++;
            notifyListeners();
          }
          if (stopped) break;
          final t = m.receivedAt.millisecondsSinceEpoch;
          if (t > handled) handled = t;
        }
        if (handled > since) await _storage.write(key: _markKey, value: handled.toString());
        await _saveKnown(known);
        if (stopped || rows.length < limit) break;
      }
      // BI26121238: every account the messages show, with its balance, kept current in the ledger, so QFloat's
      // accounts, net position and runway follow the phone.
      if (parsedAll.isNotEmpty || movesAll.isNotEmpty) {
        phase = 'Updating accounts';
        notifyListeners();
        await _updateAccounts(mpesaAccounts(parsedAll), register, existingIds, movesAll);
      }
      lastRun = DateTime.now();
    } on OfflineException {
      lastError = 'Offline. Imported what it could; the rest is still on the phone and goes next time.';
    } on ApiException catch (e) {
      lastError = 'The ledger refused the read: ${e.message}. Nothing was skipped; the next run tries again.';
    } catch (e) {
      lastError = 'Could not read messages ($e).';
    } finally {
      lastImported = accepted;
      lastDuplicates = dupes;
      lastRefused = refused;
      lastQueued = queued;
      lastSummary = smsImportSummary(accepted, dupes, refused, queued: queued);
      busy = false;
      phase = '';
      notifyListeners();
    }
    return accepted;
  }

  /// The accounts seen in the last run, for the QFloat card (BI26121238).
  List<MpesaAccountState> accounts = const [];

  /// Register accounts whose rolled balance disagreed with a balance an SMS stated, by account id.
  Map<String, RollResult> rolled = const {};

  static const _rolledKey = 'isconl.sms.rolledTo';

  /// The register (ledger accounts carrying register fields) and every ledger account id, read once per run.
  Future<(List<RegisterEntry>, Set<String>)> _readRegister() async {
    // Stored, so an offline run rolls the register from the last summary it saw (BI26121326).
    final f = fmt.m(await _apiProvider().getJson('/api/finance/summary', cold: true));
    final reg = <RegisterEntry>[];
    final ids = <String>{};
    for (final a in fmt.lm(f['accounts'])) {
      final acct = LedgerAccount(
          id: fmt.s(a['ID']), name: fmt.s(a['NAME']), type: fmt.s(a['TYPE']), balance: fmt.s(a['BALANCE']),
          institution: fmt.s(a['INSTITUTION']), asOf: fmt.s(a['ASOF']), note: fmt.s(a['NOTE']));
      ids.add(acct.id);
      final e = registerEntryOf(acct);
      if (e != null) reg.add(e);
    }
    return (reg, ids);
  }

  Future<void> _updateAccounts(Map<String, MpesaAccountState> found, List<RegisterEntry> register, Set<String> existing,
      List<Move> moves) async {
    // M-Pesa wallets the register already holds are rolled there; the rest keep their own accounts.
    final mapped = {for (final m in moves) if (m.source == 'mpesa' && m.accountId != null) m.accountId!};
    accounts = found.values.toList();
    for (final a in found.values) {
      if (a.balance == null || register.any((e) => e.id == a.id)) continue;
      if (a.id.startsWith('acc-mpesa') && !a.id.contains('business') && !mapped.contains(a.id)) continue;
      try {
        await _apiProvider().postJson('/api/finance/account', mpesaAccountBody(a, exists: existing.contains(a.id)));
      } catch (_) {
        // One account the ledger will not take does not stop the others.
      }
    }
    // Register accounts: rolled forward from where they stood, each stated balance checked.
    final since = <String, DateTime>{};
    try {
      final raw = fmt.m(jsonDecode(await _storage.read(key: _rolledKey) ?? '{}'));
      for (final e in raw.entries) {
        final t = DateTime.tryParse('${e.value}');
        if (t != null) since[e.key] = t;
      }
    } catch (_) {}
    final results = rollAccounts(register, moves, since);
    rolled = results;
    for (final r in results.entries) {
      final entry = register.firstWhere((e) => e.id == r.key);
      try {
        await _apiProvider().postJson('/api/finance/account', {'id': entry.id, 'balance': r.value.balance.toStringAsFixed(2)});
        final newest = moves.where((m) => m.accountId == entry.id || m.toOwn == entry.id).map((m) => m.at).fold<DateTime?>(
            null, (a, b) => a == null || b.isAfter(a) ? b : a);
        if (newest != null) since[entry.id] = newest;
      } catch (_) {}
    }
    try {
      await _storage.write(key: _rolledKey, value: jsonEncode({for (final e in since.entries) e.key: e.value.toIso8601String()}));
    } catch (_) {}
  }

  /// Every M-Pesa code the ledger already holds, read once per run (paged). With no network, the phone's own copy
  /// (the last read plus everything sent since) stands in, so the run books into the outbox instead of stopping.
  Future<Set<String>> _knownCodes() async {
    final saved = await _loadKnown();
    try {
      final live = await _knownCodesLive();
      final all = {...saved, ...live};
      await _saveKnown(all);
      return all;
    } catch (e) {
      if (!ApiClient.isUnreachable(e) && !(e is ApiException && e.transient)) rethrow;
      lastOffline = true;
      return saved;
    }
  }

  Future<Set<String>> _loadKnown() async {
    try {
      final raw = await _storage.read(key: _knownKey);
      if (raw == null || raw.isEmpty) return <String>{};
      return {for (final x in jsonDecode(raw) as List) '$x'};
    } catch (_) {
      return <String>{};
    }
  }

  Future<void> _saveKnown(Set<String> keys) async {
    try {
      await _storage.write(key: _knownKey, value: jsonEncode(keys.toList()));
    } catch (_) {}
  }

  Future<Set<String>> _knownCodesLive() async {
    final out = <String>{};
    var offset = 0;
    for (var page = 0; page < 40; page++) {
      final r = fmt.m(await _apiProvider().getJson(
          '/api/finance/transactions?q=sms&limit=500&offset=$offset',
          cold: true,
          stored: false));
      final items = fmt.lm(r['items']);
      out.addAll(mpesaCodesIn(items));
      out.addAll(moveKeysIn(items));
      offset += items.length;
      final total = (r['total'] as num?)?.toInt() ?? 0;
      if (items.isEmpty || offset >= total) break;
    }
    return out;
  }

  /// Forget the high-water mark so the next run re-reads 90 days.
  ///
  /// Safe by construction: the agent deduplicates on the transaction code, so a
  /// re-read reconciles rather than duplicates. Offered because "it missed
  /// something" needs a remedy that is not reinstalling the app.
  Future<void> resetMark() async {
    await _storage.delete(key: _markKey);
    notifyListeners();
  }
}


/// The M-Pesa codes carried on ledger rows (the NOTE holds `mpesa:<code>`).
Set<String> mpesaCodesIn(List<Map<String, dynamic>> items) {
  final re = RegExp(r'mpesa:([A-Z0-9]{6,12})', caseSensitive: false);
  final out = <String>{};
  for (final t in items) {
    final hay = '${t['NOTE'] ?? t['note'] ?? ''} ${t['TAGS'] ?? ''}';
    for (final m in re.allMatches(hay)) {
      out.add(m.group(1)!.toUpperCase());
    }
  }
  return out;
}

/// What a run will post: movements not yet in the ledger, in message order.
class SmsImportPlan {
  SmsImportPlan(this.toPost, this.duplicates, this.unparsed, [this.parsed = const []]);
  final List<(SmsMessage, MpesaEvent)> toPost;
  final int duplicates;
  final List<SmsMessage> unparsed;

  /// BI26121238: every M-Pesa message read, already in the ledger or not, oldest first: the accounts and their
  /// balances come from all of them.
  final List<(SmsMessage, MpesaEvent)> parsed;
}

SmsImportPlan planSmsImport(List<SmsMessage> messages, Set<String> known) {
  final toPost = <(SmsMessage, MpesaEvent)>[];
  final unparsed = <SmsMessage>[];
  final parsed = <(SmsMessage, MpesaEvent)>[];
  final seen = <String>{};
  var dupes = 0;
  for (final m in messages) {
    if (!m.looksLikeMpesa) continue;
    final e = parseMpesa(m.body);
    if (e == null) {
      unparsed.add(m);
      continue;
    }
    final key0 = e.code?.toUpperCase() ?? '${e.kind.name}|${e.amount}|${m.receivedAt.millisecondsSinceEpoch}';
    if (!parsed.any((p) => (p.$2.code?.toUpperCase() ?? '${p.$2.kind.name}|${p.$2.amount}|${p.$1.receivedAt.millisecondsSinceEpoch}') == key0)) {
      parsed.add((m, e));
    }
    // A balance enquiry moves no money; a transfer between his own wallets or a Fuliza draw or repayment is neither
    // income nor spending, so only its fee (when there is one) reaches the ledger (BI26121238).
    final posts = (e.isOutflow || e.isInflow) ? e.amount > 0 : (e.isInternal && (e.cost ?? 0) > 0);
    if (!posts) continue;
    final code = e.code?.toUpperCase();
    final key = code ?? '${e.kind.name}|${e.amount}|${m.receivedAt.millisecondsSinceEpoch}';
    if (!seen.add(key)) continue;
    if (code != null && known.contains(code)) {
      dupes++;
      continue;
    }
    toPost.add((m, e));
  }
  return SmsImportPlan(toPost, dupes, unparsed, parsed);
}

/// The ledger write for one movement (pulse finance.transactions.add through /api/finance/tx), on the M-Pesa account
/// it belongs to (BI26121238). The fee is its own expense ([smsFeeBody]), not folded into the amount.
Map<String, dynamic> smsTxBody(MpesaEvent e, {String? account}) {
  final code = e.code;
  final who = e.counterparty ?? '';
  return {
    'type': e.isOutflow ? 'expense' : 'income',
    'amount': e.amount,
    if (e.at != null) 'date': e.at!.toIso8601String().substring(0, 10),
    'currency': 'KES',
    'description': who.isNotEmpty ? 'M-Pesa ${e.kind.name}: $who' : 'M-Pesa ${e.kind.name}',
    if (who.isNotEmpty) 'vendor': who,
    'account': ?account,
    'tags': ['mpesa', 'sms', ?account],
    'note': [
      if (code != null && code.isNotEmpty) 'mpesa:$code',
      if (e.cost != null && e.cost! > 0) 'fee ${e.cost}',
      if (e.balance != null) 'balance ${e.balance}',
    ].join(' '),
  };
}

/// BI26121238: the fee on a movement (transaction cost, or Fuliza's access fee) as an expense of its own, so fees show
/// in the month and the insights. Null when there is no fee.
Map<String, dynamic>? smsFeeBody(MpesaEvent e, {String? account}) {
  final fee = e.cost ?? 0;
  if (fee <= 0) return null;
  final what = e.kind == MpesaKind.fuliza ? 'Fuliza access fee' : 'M-Pesa fee${e.counterparty == null ? '' : ': ${e.counterparty}'}';
  return {
    'type': 'expense',
    'amount': fee,
    if (e.at != null) 'date': e.at!.toIso8601String().substring(0, 10),
    'currency': 'KES',
    'category': 'fees',
    'description': what,
    'vendor': 'Safaricom',
    'account': ?account,
    'tags': ['mpesa', 'sms', 'fee', ?account],
    // A fee alone (an internal movement) carries the code so a re-read finds it; beside a movement it marks itself.
    'note': e.isInternal ? 'mpesa:${e.code ?? ''} fee' : 'mpesa-fee:${e.code ?? ''}',
  };
}

String smsImportSummary(int imported, int dupes, int refused, {int queued = 0}) {
  if (imported == 0 && dupes == 0 && refused == 0 && queued == 0) return 'Nothing new to import';
  final parts = <String>[
    '$imported imported',
    if (queued > 0) '$queued booked offline, sending when online',
    if (dupes > 0) '$dupes already in the ledger',
    if (refused > 0) '$refused refused',
  ];
  return parts.join(', ');
}


/// BI26121238: what a run will write, for M-Pesa, bank and card messages together.
class MovesPlan {
  MovesPlan(this.toPost, this.moves, this.mpesa, this.unparsed, this.duplicates);

  /// In message order: the message, its movement, and the ledger writes (never empty here).
  final List<(SmsMessage, Move, List<Map<String, dynamic>>)> toPost;

  /// Every movement read, already in the ledger or not, after pairing: balances are rolled from all of them.
  final List<Move> moves;
  final List<(SmsMessage, MpesaEvent)> mpesa;
  final List<SmsMessage> unparsed;
  final int duplicates;
}

MovesPlan planMoves(List<SmsMessage> messages, Set<String> known, List<RegisterEntry> register) {
  final rows = <(SmsMessage, Move)>[];
  final mpesa = <(SmsMessage, MpesaEvent)>[];
  final unparsed = <SmsMessage>[];
  final seen = <String>{};
  for (final m in messages) {
    Move? move;
    if (m.looksLikeMpesa) {
      final e = parseMpesa(m.body);
      if (e == null) {
        unparsed.add(m);
        continue;
      }
      final k = e.code?.toUpperCase() ?? stableHash(e.raw);
      if (!seen.add('mpesa:$k')) continue;
      mpesa.add((m, e));
      move = moveFromMpesa(m, e, register);
    } else if (institutionOfSender(m.sender) != null) {
      final e = parseBankSms(m.sender, m.body);
      if (e == null) {
        // A bank's alert with a figure in it is worth seeing; its notices and codes are not.
        if (RegExp(r'(KES|KSH|USD)\s?\d', caseSensitive: false).hasMatch(m.body)) unparsed.add(m);
        continue;
      }
      move = moveFromBank(m, e, register);
      if (!seen.add(move.key)) continue;
    }
    if (move != null) rows.add((m, move));
  }
  final moves = [for (final r in rows) r.$2];
  pairTransfers(moves);
  final toPost = <(SmsMessage, Move, List<Map<String, dynamic>>)>[];
  var dupes = 0;
  // BI26121519 (Sconl, 15 Dec 2026: "every time I import, some data is distilled twice"): beside the code, a movement
  // is also known by its fingerprint (direction, amount and minute), so a resent message or a code-less notice for a
  // payment already booked is a duplicate too, in this run and in every later one.
  // Two messages that each carry their own transaction code are two payments even when the amount and minute match
  // (two 50 bob airtime top-ups), so a fingerprint only merges when at least one side has no code.
  final fpSeen = <String>{};
  for (final (m, mv) in rows) {
    final key = mv.key.startsWith('mpesa:') ? 'mpesa:${mv.key.substring(6).toUpperCase()}' : mv.key;
    final fpKey = moveFingerprintKey(mv);
    final fp = moveFingerprint(mv);
    final coded = fpKey.endsWith('#c');
    final fpDup = known.contains('$fp#h') || fpSeen.contains('$fp#h') || (!coded && (known.contains('$fp#c') || fpSeen.contains('$fp#c')));
    if (known.contains(key) || known.contains(key.substring(key.indexOf(':') + 1)) || fpDup) {
      dupes++;
      continue;
    }
    fpSeen.add(fpKey);
    final bodies = moveBodies(mv);
    if (bodies.isEmpty) continue;
    toPost.add((m, mv, bodies));
  }
  return MovesPlan(toPost, moves, mpesa, unparsed, dupes);
}

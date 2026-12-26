/// BI26122573 (Sconl, 25 Dec 2026): the AI seats are slate's, shown inside the Slate view only.
///
///   GET /api/slate/seats?tz=<seconds east of UTC>
///     -> {line, now, seats:[{id, provider, label, account, plan, paidBy, status, nextFreeAt, lastSeen, source,
///         limits:[{name, words, usedPct, resetsAt, runsOutAt, shouldBeFree, reportedAt}]}],
///         moved: {matched, added, notMoved:[{account, provider, reason}]} | null}
///
/// A hub from before that route still answers GET /api/accounts/seats, the older list; [AiSeats.fromOlderHub] reads it,
/// so the seats show whichever is updated first. The last answer is kept on the phone for when there is no connection.
library;

import '../api/client.dart';
import '../util/fmt.dart' as fmt;
import 'db.dart';

DateTime? _secs(dynamic v) => v is num && v > 0 ? DateTime.fromMillisecondsSinceEpoch((v * 1000).round()) : null;
DateTime? _iso(dynamic v) => v is String && v.isNotEmpty ? DateTime.tryParse(v)?.toLocal() : null;

class SeatLimit {
  const SeatLimit(this.name, {this.usedPct, this.resetsAt, this.runsOutAt, this.shouldBeFree = false});
  final String name;
  final double? usedPct;
  final DateTime? resetsAt, runsOutAt;

  /// The reset has passed and nobody has read the seat since.
  final bool shouldBeFree;
}

class AiSeat {
  const AiSeat({required this.id, required this.name, this.account = '', this.plan = '', this.paidBy = '', this.status = '', this.nextFreeAt, this.lastSeen, this.limits = const []});
  final String id, name, account, plan, paidBy, status;
  final DateTime? nextFreeAt, lastSeen;
  final List<SeatLimit> limits;
}

class AiSeats {
  const AiSeats({required this.line, required this.seats, this.notMoved = const []});
  final String line;
  final List<AiSeat> seats;

  /// Seats typed in before slate kept them, that slate would not take: (account, why).
  final List<(String, String)> notMoved;

  static AiSeats fromSlate(Map<String, dynamic> d) => AiSeats(
        line: fmt.s(d['line']),
        seats: [
          for (final x in fmt.lm(d['seats']))
            AiSeat(
              id: fmt.s(x['id']),
              name: [fmt.s(x['label']), fmt.s(x['provider'])].firstWhere((v) => v.isNotEmpty, orElse: () => 'Seat'),
              account: fmt.s(x['account']),
              plan: fmt.s(x['plan']),
              paidBy: fmt.s(x['paidBy']),
              status: fmt.s(x['status']),
              nextFreeAt: _secs(x['nextFreeAt']),
              lastSeen: _secs(x['lastSeen']),
              limits: [
                for (final l in fmt.lm(x['limits']))
                  SeatLimit(
                    [fmt.s(l['words']), fmt.s(l['name'])].firstWhere((v) => v.isNotEmpty, orElse: () => 'Limit'),
                    usedPct: l['usedPct'] is num ? (l['usedPct'] as num).toDouble() : null,
                    resetsAt: _secs(l['resetsAt']),
                    runsOutAt: _secs(l['runsOutAt']),
                    shouldBeFree: l['shouldBeFree'] == true,
                  ),
              ],
            ),
        ],
        notMoved: [for (final m in fmt.lm(fmt.m(d['moved'])['notMoved'])) (fmt.s(m['account']), fmt.s(m['reason']))],
      );

  static AiSeats fromOlderHub(Map<String, dynamic> d) {
    final seats = [
      for (final x in fmt.lm(d['items']))
        () {
          final agy = fmt.s(x['provider']) == 'agy';
          final five = x['five_hour_pct'], week = x['seven_day_pct'];
          final main = _iso(x['resets_at']) ?? _iso(x['seven_day_resets']);
          final gemini = _iso(x['gemini_resets_at']);
          final limits = [
            if (five is num || _iso(x['five_hour_resets']) != null)
              SeatLimit('5-hour limit', usedPct: five is num ? five.toDouble() : null, resetsAt: _iso(x['five_hour_resets'])),
            if (week is num || main != null) SeatLimit('Weekly limit', usedPct: week is num ? week.toDouble() : null, resetsAt: main),
            if (agy && gemini != null) SeatLimit('Gemini, weekly', resetsAt: gemini),
          ];
          return AiSeat(
            id: '${fmt.s(x['provider'])} ${fmt.s(x['account'])}',
            name: fmt.s(x['provider']),
            account: fmt.s(x['account']),
            plan: fmt.s(x['plan']),
            paidBy: fmt.s(x['paid_by']),
            // The older list calls a seat available when nobody has read it (BI26121009).
            status: limits.isEmpty && fmt.s(x['status']) == 'available' ? 'unknown' : fmt.s(x['status']),
            nextFreeAt: _iso(x['next_free_at']),
            limits: limits,
          );
        }(),
    ];
    final free = seats.where((s) => s.status == 'available').length;
    return AiSeats(line: seats.isEmpty ? '' : '$free of ${seats.length} free now.', seats: seats);
  }

  static AiSeats? read(dynamic kept) {
    final m = fmt.m(kept);
    if (m.isEmpty) return null;
    return m.containsKey('items') ? fromOlderHub(m) : fromSlate(m);
  }
}

class AiSeatsSource {
  AiSeatsSource(this.api, this.db);
  final ApiClient api;
  final AppDb db;
  static const _key = 'slate_seats';

  /// What the phone holds, with when it was read.
  Future<(AiSeats, DateTime)?> kept() async {
    final row = await db.getSnapshot(_key);
    final s = AiSeats.read(row?.$1);
    return s == null ? null : (s, row!.$2);
  }

  Future<AiSeats> load() async {
    dynamic body;
    try {
      body = await api.getJson('/api/slate/seats?tz=${DateTime.now().timeZoneOffset.inSeconds}');
    } on ApiException catch (e) {
      if (e.status != 404) rethrow;
      body = await api.getJson('/api/accounts/seats');
    }
    final m = fmt.m(body);
    await db.putSnapshot(_key, m);
    return m.containsKey('items') ? AiSeats.fromOlderHub(m) : AiSeats.fromSlate(m);
  }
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

/// BI26121333 (Sconl, 13 Dec 2026): "another such chart to plot my net worth and other related stuff in the qfloat
/// overview, also over periods of time like the mental state one."
///
/// The ledger knows today's net worth (assets less what is owed) and every movement. Walking back from today, the
/// net worth at the end of each earlier day is today's less every income after it plus every expense after it;
/// transfers between his own accounts move nothing. So the line goes back as far as the ledger's movements do, and
/// days before the first movement are left blank rather than guessed. Pure, so it is tested.
library;

/// One movement as the chart needs it.
typedef NwTx = ({String date, String type, double amount, String category});

class NetWorthSeries {
  const NetWorthSeries({
    required this.net,
    required this.income,
    required this.spend,
    required this.fees,
    required this.firstDay,
  });

  /// End-of-day net worth for each day of the range, oldest first; null before the ledger's first movement.
  final List<double?> net;

  /// Totals over the range.
  final double income, spend, fees;

  /// Index of the first day that has a value, or -1.
  final int firstDay;

  /// Share of income kept over the range, or null with no income.
  double? get savingsRate => income > 0 ? (income - spend) / income : null;

  /// Change across the days that have a value.
  double get change {
    if (firstDay < 0) return 0;
    return (net.last ?? 0) - (net[firstDay] ?? 0);
  }
}

bool _isFee(NwTx t) => t.category.toLowerCase().contains('fee');

/// The last [days] days ending [today], from today's [netNow] and the ledger's movements.
NetWorthSeries netWorthSeries(double netNow, List<NwTx> txs, DateTime today, int days) {
  final end = DateTime(today.year, today.month, today.day);
  final start = end.subtract(Duration(days: days - 1));
  // Net flow per calendar day (income +, expense -), keyed by YYYY-MM-DD.
  final flow = <String, double>{};
  String? earliest;
  var income = 0.0, spend = 0.0, fees = 0.0;
  for (final t in txs) {
    if (t.date.length < 10) continue;
    final day = t.date.substring(0, 10);
    final d = DateTime.tryParse(day);
    if (d == null) continue;
    final a = t.amount.abs();
    final signed = t.type == 'income' ? a : (t.type == 'expense' ? -a : 0.0);
    if (signed == 0) continue;
    flow[day] = (flow[day] ?? 0) + signed;
    if (earliest == null || day.compareTo(earliest) < 0) earliest = day;
    if (!d.isBefore(start) && !d.isAfter(end)) {
      if (t.type == 'income') income += a;
      if (t.type == 'expense') {
        spend += a;
        if (_isFee(t)) fees += a;
      }
    }
  }
  String key(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  final firstMove = earliest == null ? null : DateTime.parse(earliest);
  final net = List<double?>.filled(days, null);
  var running = netNow;
  // Flows dated after today (a future-dated entry) are already in today's figure; take them off first.
  for (final e in flow.entries) {
    final d = DateTime.tryParse(e.key);
    if (d != null && d.isAfter(end)) running -= e.value;
  }
  for (var i = days - 1; i >= 0; i--) {
    final d = start.add(Duration(days: i));
    if (firstMove == null && i < days - 1) break; // no movements at all: today's figure alone
    if (firstMove != null && d.isBefore(firstMove.subtract(const Duration(days: 1)))) break;
    net[i] = running;
    running -= flow[key(d)] ?? 0;
  }
  final first = net.indexWhere((v) => v != null);
  return NetWorthSeries(net: net, income: income, spend: spend, fees: fees, firstDay: first);
}

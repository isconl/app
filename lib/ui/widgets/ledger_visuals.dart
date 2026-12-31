import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'privacy_veil.dart';

import '../../data/ledger_data.dart';
import '../../theme.dart';
import 'entity_logo.dart';
import '../../util/fmt.dart' as fmt;

/// BI26121105 (Sconl, 11 Dec 2026: the ledger view should be "more aesthetic instead of just a list of inflows and
/// outflows"). The Transactions tab reads as a picture first: money in, out and net for what is loaded, a bar per day
/// (in above the line, out below), where the money went by envelope, then the movements grouped under their day.

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

/// "Friday, December 11" for a `YYYY-MM-DD` date (the year only when it is not [thisYear]).
String ledgerDayLabel(String date, {int? thisYear}) {
  final d = DateTime.tryParse(date.length >= 10 ? date.substring(0, 10) : date);
  if (d == null) return date.isEmpty ? 'No date' : date;
  final y = thisYear ?? DateTime.now().year;
  return '${_weekdays[d.weekday - 1]}, ${_months[d.month - 1]} ${d.day}${d.year == y ? '' : ' ${d.year}'}';
}

/// Money in, out and net over a set of movements (transfers move nothing).
class FlowTotals {
  const FlowTotals(this.inflow, this.outflow);
  final double inflow, outflow;
  double get net => inflow - outflow;

  static FlowTotals of(Iterable<Tx> txs) {
    var i = 0.0, o = 0.0;
    for (final t in txs) {
      if (t.isIncome) i += t.amount;
      if (t.isExpense) o += t.amount;
    }
    return FlowTotals(i, o);
  }
}

/// One day of movements, newest day first.
class TxDay {
  TxDay(this.date, this.items);
  final String date;
  final List<Tx> items;
  FlowTotals get totals => FlowTotals.of(items);
}

List<TxDay> groupTxByDay(List<Tx> txs) {
  final order = <String>[];
  final by = <String, List<Tx>>{};
  for (final t in txs) {
    final k = t.date.length >= 10 ? t.date.substring(0, 10) : t.date;
    if (!by.containsKey(k)) order.add(k);
    (by[k] ??= []).add(t);
  }
  order.sort((a, b) => b.compareTo(a));
  return [for (final k in order) TxDay(k, by[k]!)];
}

/// Outflow by envelope, largest first.
List<(String, double)> outflowByCategory(Iterable<Tx> txs) {
  final m = <String, double>{};
  for (final t in txs.where((t) => t.isExpense)) {
    final c = t.category.isEmpty || t.category == '-' ? 'Uncategorised' : t.category;
    m[c] = (m[c] ?? 0) + t.amount;
  }
  final out = m.entries.map((e) => (e.key, e.value)).toList()..sort((a, b) => b.$2.compareTo(a.$2));
  return out;
}

/// Where a movement came from, read off its note and description.
String txSource(Tx t) {
  final n = '${t.note} ${t.description}'.toLowerCase();
  if (n.contains('mpesa:') || n.startsWith('m-pesa')) return 'M-Pesa';
  if (n.contains('receipt')) return 'Receipt';
  return '';
}

IconData txIcon(Tx t) {
  if (t.type == 'transfer') return Icons.swap_horiz_rounded;
  if (t.isIncome) return Icons.south_west_rounded;
  final c = t.category.toLowerCase();
  if (c.contains('food') || c.contains('grocer')) return Icons.restaurant_rounded;
  if (c.contains('transport') || c.contains('fuel')) return Icons.directions_bus_rounded;
  if (c.contains('rent') || c.contains('house')) return Icons.home_rounded;
  if (c.contains('airtime') || c.contains('data') || c.contains('internet')) return Icons.wifi_rounded;
  if (c.contains('health')) return Icons.favorite_rounded;
  if (c.contains('subscri') || c.contains('hosting')) return Icons.cloud_rounded;
  if (c.contains('saving') || c.contains('invest')) return Icons.savings_rounded;
  return Icons.north_east_rounded;
}

/// In, out and net in three tiles.
class FlowStrip extends StatelessWidget {
  const FlowStrip({super.key, required this.totals, this.currency = 'KES', this.caption = ''});
  final FlowTotals totals;
  final String currency;
  final String caption;

  @override
  Widget build(BuildContext context) {
    Widget tile(String label, double v, Color color, Key key) => Expanded(
          child: Container(
            key: key,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.border)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: T.tiny.copyWith(color: C.text3, letterSpacing: 0.6)),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: VeilText(fmt.money(v, currency: currency), style: T.w600(T.body2).copyWith(color: color)),
              ),
            ]),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        tile('IN', totals.inflow, C.moneyIn, const Key('flow-in')),
        const SizedBox(width: 8),
        tile('OUT', totals.outflow, C.moneyOut, const Key('flow-out')),
        const SizedBox(width: 8),
        tile('NET', totals.net, totals.net >= 0 ? C.moneyIn : C.moneyOut, const Key('flow-net')),
      ]),
      if (caption.isNotEmpty)
        Padding(padding: const EdgeInsets.only(top: 6), child: Text(caption, style: T.monoSmall.copyWith(color: C.text3))),
    ]);
  }
}

/// A bar per day, oldest left: money in rises above the line in green, money out drops below it.
class DailyFlowBars extends StatelessWidget {
  const DailyFlowBars({super.key, required this.days, this.maxDays = 21});
  final List<TxDay> days;
  final int maxDays;

  @override
  Widget build(BuildContext context) {
    final shown = days.take(maxDays).toList().reversed.toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const Key('daily-flow-bars'),
      height: 120,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: CustomPaint(painter: _BarsPainter([for (final d in shown) d.totals], C.moneyIn, C.moneyOut, C.border))),
        const SizedBox(height: 6),
        Row(children: [
          Text(ledgerDayLabel(shown.first.date).split(',').last.trim(), style: T.monoSmall.copyWith(color: C.text3)),
          const Spacer(),
          Text(ledgerDayLabel(shown.last.date).split(',').last.trim(), style: T.monoSmall.copyWith(color: C.text3)),
        ]),
      ]),
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter(this.days, this.inColor, this.outColor, this.lineColor);
  final List<FlowTotals> days;
  final Color inColor, outColor, lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final peak = days.fold<double>(1, (m, d) => math.max(m, math.max(d.inflow, d.outflow)));
    final mid = size.height / 2;
    canvas.drawLine(Offset(0, mid), Offset(size.width, mid), Paint()..color = lineColor..strokeWidth = 1);
    final slot = size.width / days.length;
    final w = math.max(2.0, math.min(14.0, slot * 0.6));
    for (var i = 0; i < days.length; i++) {
      final x = slot * i + (slot - w) / 2;
      final up = (days[i].inflow / peak) * (mid - 2);
      final down = (days[i].outflow / peak) * (mid - 2);
      final r = Radius.circular(w / 2.5);
      if (up > 0) canvas.drawRRect(RRect.fromRectAndCorners(Rect.fromLTWH(x, mid - up, w, up), topLeft: r, topRight: r), Paint()..color = inColor);
      if (down > 0) canvas.drawRRect(RRect.fromRectAndCorners(Rect.fromLTWH(x, mid, w, down), bottomLeft: r, bottomRight: r), Paint()..color = outColor.withValues(alpha: 0.7));
    }
  }

  @override
  bool shouldRepaint(covariant _BarsPainter old) => old.days != days;
}

/// Where the money went: the top envelopes as proportional bars.
class CategoryBars extends StatelessWidget {
  const CategoryBars({super.key, required this.rows, this.currency = 'KES', this.top = 5});
  final List<(String, double)> rows;
  final String currency;
  final int top;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();
    final shown = rows.take(top).toList();
    final peak = shown.first.$2 <= 0 ? 1.0 : shown.first.$2;
    final palette = [C.green, C.blue, C.amber, C.violet, C.text3];
    return Container(
      key: const Key('category-bars'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('WHERE IT WENT', style: T.tiny.copyWith(color: C.text3, letterSpacing: 0.6)),
        const SizedBox(height: 10),
        for (var i = 0; i < shown.length; i++) ...[
          Row(children: [
            Expanded(child: Text(shown[i].$1, style: T.small, maxLines: 1, overflow: TextOverflow.ellipsis)),
            VeilText(fmt.money(shown[i].$2, currency: currency), style: T.monoSmall),
          ]),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (shown[i].$2 / peak).clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: C.border,
              color: palette[i % palette.length],
            ),
          ),
          if (i < shown.length - 1) const SizedBox(height: 10),
        ],
      ]),
    );
  }
}

/// A day's heading: the long date and that day's net.
class TxDayHeader extends StatelessWidget {
  const TxDayHeader({super.key, required this.day, this.currency = 'KES'});
  final TxDay day;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final net = day.totals.net;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
      child: Row(children: [
        Expanded(child: Text(ledgerDayLabel(day.date), style: T.w600(T.small).copyWith(color: C.text2))),
        VeilText('${net >= 0 ? '+' : '-'}${fmt.money(net.abs(), currency: currency)}', style: T.monoSmall.copyWith(color: net >= 0 ? C.moneyIn : C.moneyOut)),
      ]),
    );
  }
}

/// One movement: an icon disc, what and where from, and the signed amount.
class TxTile extends StatelessWidget {
  const TxTile({super.key, required this.tx, required this.onTap, this.accountName = ''});
  final Tx tx;
  final VoidCallback onTap;

  /// The account it moved on (its institution's logo stands in when the payee has none).
  final String accountName;

  @override
  Widget build(BuildContext context) {
    final t = tx;
    final income = t.isIncome;
    final title = t.description.isEmpty ? (t.category.isEmpty ? '(no description)' : t.category) : t.description;
    final sub = [t.category == '-' ? '' : t.category, txSource(t)].where((x) => x.isNotEmpty).join(' · ');
    final sign = income ? '+' : (t.isExpense ? '-' : '');
    return InkWell(
      key: Key('tx-${t.id}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(children: [
          // BI26121242: the payee's or the account's own logo where it is known, the icon disc otherwise.
          EntityLogo(
            text: '${t.vendor} ${t.description} ${t.note} $accountName',
            fallback: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(shape: BoxShape.circle, color: (income ? C.moneyIn : C.moneyOut).withValues(alpha: 0.14)),
              child: Icon(txIcon(t), size: 17, color: income ? C.moneyIn : C.moneyOut),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: T.small, maxLines: 1, overflow: TextOverflow.ellipsis),
              if (sub.isNotEmpty) Text(sub, style: T.tiny.copyWith(color: C.text3), maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          const SizedBox(width: 8),
          VeilText('$sign${fmt.money(t.amount, currency: t.currency.isEmpty ? 'KES' : t.currency)}',
              style: T.mono.copyWith(color: income ? C.moneyIn : C.moneyOut)),
        ]),
      ),
    );
  }
}

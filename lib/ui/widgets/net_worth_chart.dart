/// BI26121333: net worth over time on QFloat's overview, with the same ranges as the mental state chart (7d, 28d, 84d,
/// 1y, 10y), and beneath it what moved over the range: money in, money out, fees and the share kept. The line is
/// rebuilt from the ledger's movements (lib/services/net_worth.dart), read once and kept on the phone, so it draws
/// offline. Sits inside QFloat's privacy veil.
library;

import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'privacy_veil.dart';

import '../../api/client.dart';
import '../../services/net_worth.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import 'rhythm_charts.dart' show moodRanges;

/// Every movement the ledger holds, newest first, a page at a time (the client keeps the last answer for offline).
Future<List<NwTx>> loadLedgerMoves(ApiClient api, {int max = 5000}) async {
  final out = <NwTx>[];
  var offset = 0;
  while (out.length < max) {
    final r = fmt.m(await api.getJson('/api/finance/transactions?limit=500${offset > 0 ? '&offset=$offset' : ''}'));
    final items = fmt.lm(r['items']);
    for (final m in items) {
      out.add((date: fmt.s(m['DATE']), type: fmt.s(m['TYPE']), amount: fmt.d(m['AMOUNT']), category: fmt.s(m['CATEGORY'])));
    }
    offset += items.length;
    if (items.isEmpty || offset >= fmt.i(r['total'])) break;
  }
  return out;
}

class NetWorthChart extends StatefulWidget {
  const NetWorthChart({super.key, required this.netNow, required this.currency, this.api, this.moves, this.today});
  final double netNow;
  final String currency;
  final ApiClient? api;

  /// For tests: the movements, instead of reading them.
  final List<NwTx>? moves;
  final DateTime? today;

  @override
  State<NetWorthChart> createState() => _NetWorthChartState();
}

class _NetWorthChartState extends State<NetWorthChart> {
  int _range = 1;
  List<NwTx>? _moves;
  String? _error;

  @override
  void initState() {
    super.initState();
    _moves = widget.moves;
    if (_moves == null && widget.api != null) {
      loadLedgerMoves(widget.api!).then((m) {
        if (mounted) setState(() => _moves = m);
      }).catchError((Object e) {
        if (mounted) setState(() => _error = '$e');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final days = moodRanges[_range].$2;
    final today = widget.today ?? DateTime.now();
    final s = netWorthSeries(widget.netNow, _moves ?? const [], today, days);
    final spots = [for (var i = 0; i < s.net.length; i++) if (s.net[i] != null) FlSpot(i.toDouble(), s.net[i]!)];
    final values = spots.map((p) => p.y);
    final lo = values.isEmpty ? 0.0 : values.reduce(math.min);
    final hi = values.isEmpty ? 1.0 : values.reduce(math.max);
    final pad = math.max((hi - lo) * 0.12, hi.abs() * 0.02 + 1);
    final up = s.change >= 0;
    String money(double v) => fmt.money(v, currency: widget.currency);
    return Container(
      key: const Key('net-worth-chart'),
      margin: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(Sz.rCard), border: Border.all(color: C.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text('NET WORTH OVER TIME', style: T.monoSmall.copyWith(fontSize: 10, color: C.text3, letterSpacing: 0.9)),
          const Spacer(),
          if (s.firstDay >= 0)
            VeilText('${up ? '+' : ''}${money(s.change)}', style: T.monoSmall.copyWith(color: up ? C.green : C.amber)),
        ]),
        const SizedBox(height: 8),
        Wrap(runSpacing: 4, children: [
          for (var i = 0; i < moodRanges.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                key: Key('nw-range-${moodRanges[i].$1}'),
                label: Text(moodRanges[i].$1, style: T.tiny),
                selected: _range == i,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => setState(() => _range = i),
              ),
            ),
        ]),
        const SizedBox(height: 8),
        SizedBox(
          height: 150,
          child: _moves == null && _error == null
              ? Center(child: Text('Reading the ledger…', style: T.small.copyWith(color: C.text3)))
              : spots.length < 2
                  ? Center(
                      key: const Key('nw-empty'),
                      child: Text(
                        _error != null && _moves == null
                            ? 'The ledger could not be read yet; the line draws once it has been.'
                            : 'Not enough movements in this range to draw a line.',
                        textAlign: TextAlign.center,
                        style: T.small.copyWith(color: C.text3),
                      ),
                    )
                  : VeilValue(child: LineChart(
                      key: const Key('nw-line'),
                      LineChartData(
                        minX: 0,
                        maxX: (days - 1).toDouble(),
                        minY: lo - pad,
                        maxY: hi + pad,
                        gridData: FlGridData(
                          drawVerticalLine: false,
                          getDrawingHorizontalLine: (_) => FlLine(color: C.border.withValues(alpha: 0.5), strokeWidth: 0.6),
                        ),
                        borderData: FlBorderData(show: false),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 18,
                              interval: math.max(1, (days / 4).floorToDouble()),
                              getTitlesWidget: (v, _) {
                                final d = today.subtract(Duration(days: days - 1 - v.round()));
                                return Text('${d.day}/${d.month}', style: T.tiny.copyWith(color: C.text3, fontSize: 9));
                              },
                            ),
                          ),
                        ),
                        lineTouchData: LineTouchData(
                          touchTooltipData: LineTouchTooltipData(
                            getTooltipItems: (items) => [
                              for (final it in items)
                                LineTooltipItem(
                                  '${() {
                                    final d = today.subtract(Duration(days: days - 1 - it.x.round()));
                                    return '${d.day}/${d.month}';
                                  }()}\n${money(it.y)}',
                                  T.tiny.copyWith(color: C.text),
                                ),
                            ],
                          ),
                        ),
                        lineBarsData: [
                          LineChartBarData(
                            spots: spots,
                            isCurved: true,
                            curveSmoothness: 0.25,
                            preventCurveOverShooting: true,
                            color: up ? C.green : C.amber,
                            barWidth: 2,
                            dotData: const FlDotData(show: false),
                            belowBarData: BarAreaData(
                              show: true,
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [(up ? C.green : C.amber).withValues(alpha: 0.22), Colors.transparent],
                              ),
                            ),
                          ),
                        ],
                      ),
                    )),
        ),
        const SizedBox(height: 10),
        Row(children: [
          _stat('In', money(s.income), C.green),
          _stat('Out', money(s.spend), C.text2),
          _stat('Fees', money(s.fees), C.amber),
          _stat('Kept', s.savingsRate == null ? '-' : '${(s.savingsRate! * 100).round()}%', C.blue),
        ]),
      ]),
    );
  }

  static Widget _stat(String label, String value, Color color) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label.toUpperCase(), style: T.monoSmall.copyWith(fontSize: 9, color: C.text3, letterSpacing: 0.8)),
          const SizedBox(height: 2),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: VeilText(value, style: T.monoSmall.copyWith(color: color))),
        ]),
      );
}

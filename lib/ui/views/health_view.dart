/// BI26121006: sleep, steps and heart rate from Health Connect (the Oraimo Watch 5 Lite through the Oraimo Health app,
/// or any watch that writes there). Opens from the Sleep tile on the Systems dashboard.
library;

import 'package:flutter/material.dart';

import '../../data/analytics.dart' show Analytics;
import '../../services/health_metrics.dart';
import '../../theme.dart';
import '../widgets/common.dart';

class HealthView extends StatefulWidget {
  const HealthView({super.key});

  @override
  State<HealthView> createState() => _HealthViewState();
}

class _HealthViewState extends State<HealthView> {
  final _hm = HealthMetrics.instance;
  HealthAccess? _access;
  bool _busy = false;
  ({int? lastNight, int? avg7, List<double> trend})? _gauges;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final a = await _hm.access();
      if (a == HealthAccess.ready) await _hm.read();
      final g = await sleepFromGauges(Analytics.instance);
      if (mounted) {
        setState(() {
          _access = a;
          _gauges = g;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connect() async {
    if (_access == HealthAccess.notInstalled || _access == HealthAccess.needsUpdate) {
      await _hm.install();
    } else {
      await _hm.connect();
    }
    await _refresh();
  }

  String _hhmm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final r = _hm.last.value;
    final g = _gauges;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.all(Sz.pad),
        children: [
          if (_access == null && _busy) const Padding(padding: EdgeInsets.all(24), child: Center(child: MiniSpinner())),
          if (_access != null && _access != HealthAccess.ready) _connectPanel(),
          if (g != null && (g.lastNight != null || g.avg7 != null)) ...[
            const SectionLabel('Sleep'),
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                KvRow('Last night', sleepLabel(g.lastNight) ?? 'not recorded'),
                KvRow('7-night average', sleepLabel(g.avg7) ?? '-'),
                if (r != null && r.nights.isNotEmpty) ...[
                  KvRow('In bed', '${_hhmm(r.nights.last.start)} to ${_hhmm(r.nights.last.end)}'),
                  if (r.nights.last.deepMin > 0) KvRow('Deep', sleepLabel(r.nights.last.deepMin)!),
                  if (r.nights.last.remMin > 0) KvRow('REM', sleepLabel(r.nights.last.remMin)!),
                  if (r.nights.last.lightMin > 0) KvRow('Light', sleepLabel(r.nights.last.lightMin)!),
                  if (r.nights.last.awakeMin > 0) KvRow('Awake', '${r.nights.last.awakeMin} min'),
                ],
              ]),
            ),
            const SizedBox(height: 12),
            Panel(child: _nightBars(g.trend)),
          ],
          if (r != null) ...[
            const SizedBox(height: 12),
            const SectionLabel('Today'),
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                KvRow('Steps', r.stepsToday?.toString() ?? 'not recorded'),
                KvRow('Resting heart rate', r.restingHr == null ? 'not recorded' : '${r.restingHr} bpm'),
                if (r.avgHrToday != null)
                  KvRow('Heart rate', '${r.avgHrToday} bpm average, ${r.minHrToday} to ${r.maxHrToday}'),
              ]),
            ),
            const SizedBox(height: 12),
            Text(
              r.sources.isEmpty
                  ? 'Read ${_hhmm(r.readAt)}. Nothing from a watch yet: in the Oraimo Health app, turn on Google Fit or '
                      'Health Connect sync, then pull to refresh.'
                  : 'Read ${_hhmm(r.readAt)} from ${r.sources.join(', ')}.',
              style: T.small.copyWith(color: C.text3),
            ),
          ],
          if (_access == HealthAccess.ready && r == null && !_busy)
            const EmptyState('Nothing read yet', 'Pull to refresh. Sleep shows after the first night the watch records.',
                icon: Icons.bedtime_outlined),
          const SizedBox(height: 16),
          Text(
            'Read only from Health Connect, on this phone. Only the daily figures (sleep, steps, resting heart rate) '
            'sync to your account so your other phone sees them; nothing is shared.',
            style: T.small.copyWith(color: C.text3),
          ),
        ],
      ),
    );
  }

  Widget _connectPanel() {
    final (title, hint, button) = switch (_access!) {
      HealthAccess.unsupported => ('Android only', 'Health Connect is on Android phones.', null),
      HealthAccess.notInstalled => (
          'Health Connect is not installed',
          'Install it from the Play Store, then allow the Oraimo Health app to write sleep, steps and heart rate.',
          'Install Health Connect'
        ),
      HealthAccess.needsUpdate => ('Health Connect needs an update', 'Update it from the Play Store.', 'Update'),
      _ => (
          'Connect your watch',
          'The Oraimo Watch syncs to the Oraimo Health app. Allow that app to write to Health Connect (or Google Fit), '
              'then let iSconl read sleep, steps and heart rate.',
          'Allow reading'
        ),
    };
    return Panel(
      margin: const EdgeInsets.only(bottom: Sz.cardGap),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: T.w600(T.body2.copyWith(color: C.text))),
        const SizedBox(height: 6),
        Text(hint, style: T.small.copyWith(color: C.text2)),
        if (button != null) ...[
          const SizedBox(height: 10),
          FilledButton(onPressed: _busy ? null : _connect, child: Text(button)),
        ],
      ]),
    );
  }

  /// Seven bars, oldest left, hours slept each night, with a faint line at 7 hours.
  Widget _nightBars(List<double> hours) {
    const maxH = 10.0;
    final now = DateTime.now();
    const days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return SizedBox(
      height: 110,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < hours.length; i++)
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
              Text(hours[i] > 0 ? hours[i].toStringAsFixed(1) : '', style: T.small.copyWith(color: C.text3, fontSize: 10)),
              const SizedBox(height: 2),
              Container(
                height: 70 * (hours[i].clamp(0, maxH) / maxH),
                margin: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  color: hours[i] >= 7 ? C.green : C.text3.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(height: 4),
              Text(days[now.subtract(Duration(days: hours.length - 1 - i)).weekday - 1],
                  style: T.small.copyWith(color: C.text3, fontSize: 10)),
            ]),
          ),
      ]),
    );
  }
}

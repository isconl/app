import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/ai_seats.dart';
import '../../theme.dart';
import '../widgets/common.dart';

/// BI26122573: every AI seat with its limits: how much is used, and when each comes back, counted down and by the clock.
/// It shows what the phone holds at once, then reads slate, and again each minute while it is open.
class SlateSeatsTab extends StatefulWidget {
  const SlateSeatsTab({super.key, required this.source, this.clock});
  final AiSeatsSource source;
  final DateTime Function()? clock;

  @override
  State<SlateSeatsTab> createState() => _SlateSeatsTabState();
}

class _SlateSeatsTabState extends State<SlateSeatsTab> {
  AiSeats? _seats;
  DateTime? _readAt;
  Object? _error;
  Timer? _tick;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _start();
    _tick = Timer.periodic(const Duration(minutes: 1), (_) => _load());
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    final kept = await widget.source.kept().catchError((_) => null);
    if (mounted && _seats == null && kept != null) {
      setState(() {
        _seats = kept.$1;
        _readAt = kept.$2;
      });
    }
    await _load();
  }

  Future<void> _load() async {
    try {
      final s = await widget.source.load();
      if (!mounted) return;
      setState(() {
        _seats = s;
        _readAt = _now();
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  static (Color, String) _status(AiSeat s) => switch (s.status) {
        'available' || 'free' => (C.green, 'Free now'),
        'partial' => (C.amber, 'Partly free'),
        'waiting' || 'spent' => (C.red, 'Waiting'),
        _ => (C.text3, 'No reading'),
      };

  Widget _limit(SeatLimit l, DateTime now) {
    final pct = l.usedPct;
    final colour = pct == null ? C.text3 : (pct >= 90 ? C.red : pct >= 70 ? C.amber : C.green);
    final back = l.shouldBeFree || (l.resetsAt != null && !l.resetsAt!.isAfter(now))
        ? 'should be free now'
        : l.resetsAt == null
            ? ''
            : 'resets in ${untilLabel(l.resetsAt, now)} (${whenLabel(l.resetsAt!)})';
    final out = l.runsOutAt != null && l.runsOutAt!.isAfter(now) ? 'at this rate runs out ${whenLabel(l.runsOutAt!)}' : '';
    final note = [back, out].where((x) => x.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(l.name, style: T.small.copyWith(color: C.text2))),
          Text(pct == null ? 'no reading' : '${pct.round()}% used', style: T.small.copyWith(color: pct == null ? C.text3 : C.text)),
        ]),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(value: pct == null ? 0 : (pct / 100).clamp(0, 1), minHeight: 6, color: colour, backgroundColor: C.surface),
        ),
        if (note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(note, style: T.tiny.copyWith(color: C.text3))),
      ]),
    );
  }

  Widget _box({Key? key, required List<Widget> children}) => Container(
        key: key,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  @override
  Widget build(BuildContext context) {
    final all = _seats;
    if (all == null) {
      return _error == null
          ? const Center(child: CircularProgressIndicator())
          : const EmptyState('The seats could not be read', 'They show here once the phone reaches slate.', icon: Icons.cloud_off_rounded);
    }
    final now = _now();
    return ListView(padding: const EdgeInsets.only(top: 8, bottom: 96), children: [
      if (all.line.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Text(all.line, key: const Key('seats-line'), style: T.body2.copyWith(color: C.text)),
        ),
      if (_error != null && _readAt != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Text('Not reached just now. Read ${whenLabel(_readAt!)}.', key: const Key('seats-kept'), style: T.small.copyWith(color: C.amber)),
        ),
      if (all.seats.isEmpty) const EmptyState('No AI seats yet', 'A seat appears when slate hears from an AI account.', icon: Icons.smart_toy_rounded),
      for (final s in all.seats)
        _box(key: Key('seat-${s.id}'), children: [
          Row(children: [
            StatusDot(_status(s).$1, glow: s.status == 'available'),
            const SizedBox(width: 8),
            Expanded(child: Text(s.name, style: T.body.copyWith(fontWeight: FontWeight.w700))),
            Text(_status(s).$2, style: T.small.copyWith(color: _status(s).$1)),
          ]),
          if ([s.account, s.plan, s.paidBy].any((x) => x.isNotEmpty))
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text([s.account, s.plan, if (s.paidBy.isNotEmpty) 'paid by ${s.paidBy}'].where((x) => x.isNotEmpty).join(' · '),
                  style: T.small.copyWith(color: C.text3)),
            ),
          if (s.nextFreeAt != null && s.nextFreeAt!.isAfter(now) && s.status != 'available')
            Padding(padding: const EdgeInsets.only(top: 4), child: Text('Free in ${untilLabel(s.nextFreeAt, now)} (${whenLabel(s.nextFreeAt!)})', style: T.small)),
          for (final l in s.limits) _limit(l, now),
        ]),
      for (final (account, why) in all.notMoved)
        _box(key: Key('seat-not-moved-$account'), children: [
          Text('$account did not move to slate', style: T.body2.copyWith(color: C.amber)),
          Text(why, style: T.small.copyWith(color: C.text2)),
        ]),
    ]);
  }
}

/// BI26121214: hub Today's timer. Time anything; tag work with the engagement or practice it was for; see where the
/// hours went today and this week. Kept on the phone (lib/services/activity_timer.dart), so it works offline.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:isconl/ui/widgets/centered_card.dart';

import '../../app_scope.dart';
import '../../services/activity_timer.dart';
import '../../theme.dart';
import 'common.dart';

class ActivityTimerCard extends StatefulWidget {
  const ActivityTimerCard({super.key, this.timer});

  /// Tests pass their own; the app keeps one for the running app.
  final ActivityTimer? timer;

  static ActivityTimer? _shared;
  static ActivityTimer of(BuildContext context) => _shared ??= ActivityTimer(AppScope.of(context).db);

  @override
  State<ActivityTimerCard> createState() => _ActivityTimerCardState();
}

class _ActivityTimerCardState extends State<ActivityTimerCard> {
  ActivityTimer? _timer;
  ActivityTimer get _t => _timer!;
  Timer? _tick;
  bool _week = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_timer != null) return;
    // The shared timer needs the app's database, read from the scope once it is there (never in initState).
    _timer = widget.timer ?? ActivityTimerCard.of(context);
    _t.load();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _t.running != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  String _clock(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
  }

  Future<void> _startSheet() async {
    final label = TextEditingController();
    var work = true;
    var engagement = timerEngagements.first;
    final go = await showCenteredCard<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: C.bgRaised,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(key: const Key('timer-sheet'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Time something', style: T.title),
            const SizedBox(height: 12),
            TextField(
              key: const Key('timer-label'),
              controller: label,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(hintText: 'What are you doing? (a call, reading, the gym)'),
            ),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              key: const Key('timer-kind'),
              segments: const [
                ButtonSegment(value: true, label: Text('Work'), icon: Icon(Icons.work_outline_rounded)),
                ButtonSegment(value: false, label: Text('Personal'), icon: Icon(Icons.self_improvement_rounded)),
              ],
              selected: {work},
              onSelectionChanged: (v) => set(() => work = v.first),
            ),
            if (work) ...[
              const SizedBox(height: 12),
              Text('For', style: T.small.copyWith(color: C.text3)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final e in timerEngagements)
                  ChoiceChip(
                    key: Key('timer-eng-$e'),
                    label: Text(e),
                    selected: engagement == e,
                    onSelected: (_) => set(() => engagement = e),
                  ),
              ]),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('timer-go'),
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Start'),
            ),
          ]),
        ),
      ),
    );
    if (go != true) return;
    await _t.start(label: label.text.isEmpty ? (work ? engagement : 'personal') : label.text, work: work, engagement: engagement);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _t,
      builder: (context, _) {
        final run = _t.running;
        final now = DateTime.now();
        final sums = _week ? _t.week() : _t.today();
        final total = sums.values.fold(Duration.zero, (a, b) => a + b);
        final most = sums.isEmpty ? 1 : sums.values.first.inSeconds.clamp(1, 1 << 31);
        return Panel(
          key: const Key('activity-timer'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.timer_outlined, size: 18, color: C.green),
              const SizedBox(width: 8),
              Expanded(child: Text('Timer', style: T.title)),
              if (run == null)
                FilledButton.icon(
                  key: const Key('timer-start'),
                  onPressed: _startSheet,
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: const Text('Start'),
                )
              else
                FilledButton.icon(
                  key: const Key('timer-stop'),
                  style: FilledButton.styleFrom(backgroundColor: C.red, foregroundColor: Colors.white),
                  onPressed: _t.stop,
                  icon: const Icon(Icons.stop_rounded, size: 18),
                  label: const Text('Stop'),
                ),
            ]),
            if (run != null) ...[
              const SizedBox(height: 12),
              Text(_clock(run.length(now)), key: const Key('timer-elapsed'), style: T.headline.copyWith(fontSize: 34, fontFeatures: const [FontFeature.tabularFigures()])),
              Text(run.work ? '${run.label} · ${run.engagement}' : run.label, style: T.small.copyWith(color: C.text2)),
            ] else if (_t.recent().isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final r in _t.recent())
                  ActionChip(
                    avatar: const Icon(Icons.replay_rounded, size: 16),
                    label: Text(r.work ? '${r.label} · ${r.engagement}' : r.label, overflow: TextOverflow.ellipsis),
                    onPressed: () => _t.start(label: r.label, work: r.work, engagement: r.engagement),
                  ),
              ]),
            ],
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: Text('WHERE THE HOURS WENT',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: T.label.copyWith(color: C.text3, letterSpacing: 0.9, fontSize: 10)),
              ),
              for (final (week, word) in const [(false, 'Today'), (true, '7 days')])
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: ChoiceChip(
                    key: Key('timer-range-${week ? 'week' : 'today'}'),
                    visualDensity: VisualDensity.compact,
                    label: Text(word, style: T.tiny),
                    selected: _week == week,
                    onSelected: (_) => setState(() => _week = week),
                  ),
                ),
            ]),
            const SizedBox(height: 8),
            if (sums.isEmpty)
              Text('Nothing timed yet.', style: T.small.copyWith(color: C.text3))
            else ...[
              for (final e in sums.entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    SizedBox(width: 84, child: Text(e.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small)),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(value: e.value.inSeconds / most, minHeight: 8, color: timerEngagements.contains(e.key) ? C.green : C.cyan, backgroundColor: C.surface),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(width: 72, child: Text(hoursWords(e.value), textAlign: TextAlign.right, style: T.small.copyWith(color: C.text2))),
                  ]),
                ),
              const SizedBox(height: 4),
              Text('Total ${hoursWords(total)}', key: const Key('timer-total'), style: T.small.copyWith(color: C.text3)),
            ],
          ]),
        );
      },
    );
  }
}

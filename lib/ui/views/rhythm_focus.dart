import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/focus_session.dart';
import '../../services/habit_plan.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../widgets/common.dart';
import '../widgets/dashboard/space_dashboard.dart';

/// BI26121102 (Sconl, 11 Dec 2026: "build out the full focus session"): Rhythm's Focus destination. Pick what the
/// session is for, how long, and the habit it serves; the ring counts down, pauses and extends; the end comes as an
/// alert even with the app closed; a finished session asks what it produced and books its minutes.
class FocusPanel extends StatefulWidget {
  const FocusPanel({super.key, required this.habits, this.store});
  final List<Map<String, dynamic>> habits;
  final FocusStore? store;

  @override
  State<FocusPanel> createState() => _FocusPanelState();
}

class _FocusPanelState extends State<FocusPanel> {
  FocusStore get _f => widget.store ?? FocusStore.instance;
  final _intent = TextEditingController();
  int _minutes = 50;
  String _habit = '';
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _f.addListener(_changed);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _f.run != null && !_f.run!.paused) {
        setState(() {});
        if (_f.run!.remaining(DateTime.now()) <= 0) _finish(auto: true);
      }
    });
    final deep = widget.habits.where((h) => habitSource(h) == HabitSource.focus && !habitArchived(h)).toList();
    if (deep.isNotEmpty) {
      _habit = fmt.s(deep.first['id']);
      final t = habitTarget(deep.first);
      if (FocusStore.presets.contains(t)) _minutes = t;
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _f.removeListener(_changed);
    _intent.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  bool _finishing = false;

  Future<void> _finish({bool auto = false}) async {
    if (_finishing) return;
    _finishing = true;
    final outcome = TextEditingController();
    final r = _f.run;
    if (r == null) {
      _finishing = false;
      return;
    }
    if (auto) await _f.pause();
    if (!mounted) return;
    final keep = await showFormSheet<bool>(
      context,
      title: auto ? 'Time is up' : 'End the session',
      builder: (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(r.session.intent.isEmpty ? 'What did it produce?' : '${r.session.intent}: what did it produce?', style: T.body2),
        const SizedBox(height: 10),
        Field(label: 'Outcome', controller: outcome, hint: 'one line, optional', autofocus: true),
        FilledButton(key: const Key('focus-save'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Save the session')),
        const SizedBox(height: 6),
        if (auto)
          OutlinedButton(
            onPressed: () async {
              Navigator.pop(ctx, null);
              await _f.extend(10);
              await _f.resume();
            },
            child: const Text('Keep going, 10 more minutes'),
          ),
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Discard it')),
      ]),
    );
    if (keep == true) {
      final s = await _f.stop(outcome: outcome.text);
      if (mounted && s != null) toast(context, '${s.secs ~/ 60} min focused${s.completed ? ', complete' : ''}');
    } else if (keep == false) {
      await _f.discard();
    }
    _finishing = false;
  }

  @override
  Widget build(BuildContext context) {
    final r = _f.run;
    final totals = _f.totals();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (r == null) _setup() else _running(r),
      const SizedBox(height: 14),
      SpaceDashboard(
        key: const Key('focus-dashboard'),
        hero: DashHero(
          main: DashStat(label: 'Focused today', value: totals.todayMin.toDouble(), format: (v) => dashMins(v), icon: Icons.center_focus_strong_rounded,
              sub: '${totals.todaySessions} session${totals.todaySessions == 1 ? '' : 's'}'),
          second: DashStat(label: 'day streak', value: totals.streak.toDouble(), format: (v) => '${v.round()} d', icon: Icons.local_fire_department_rounded, color: C.amber),
        ),
        side: [
          DashStat(label: 'This week', value: totals.weekMin.toDouble(), format: (v) => dashMins(v), icon: Icons.date_range_rounded, color: C.cyan),
          DashStat(label: 'Run to the end', value: (totals.completion ?? 0) * 100, format: (v) => totals.completion == null ? '-' : '${v.round()}%',
              icon: Icons.flag_rounded, color: C.violet),
        ],
        tri: [
          DashStat(label: 'sessions, all', value: totals.totalAll.toDouble()),
          DashStat(label: 'run to the end', value: totals.completedAll.toDouble(), color: C.violet),
          DashStat(label: 'today', value: totals.todaySessions.toDouble(), color: C.cyan),
        ],
        blocks: [
          DashBlock(title: 'Last 14 days', caption: 'Minutes focused per day.', child: DashBars(values: totals.last14, format: dashMins)),
        ],
      ),
      const SectionLabel('Sessions'),
      if (_f.history.isEmpty)
        const EmptyState('No sessions yet', 'Start one above: a clear intent and a set time.', icon: Icons.timer_outlined)
      else
        for (final s in _f.history.reversed.take(30))
          Padding(
            padding: const EdgeInsets.only(bottom: Sz.cardGap),
            child: Panel(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: [
                Icon(s.completed ? Icons.check_circle_rounded : Icons.timelapse_rounded, size: 18, color: s.completed ? C.greenBright : C.amber),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.intent.isEmpty ? 'Focus' : s.intent, style: T.w500(T.body2.copyWith(color: C.text))),
                    if (s.outcome.isNotEmpty) Text(s.outcome, style: T.small.copyWith(color: C.text2)),
                    Text('${fmt.shortDate(fmt.isoDate(s.startedAt))} · ${hm(s.startedAt.hour * 60 + s.startedAt.minute)} · ${s.secs ~/ 60} of ${s.plannedMin} min',
                        style: T.tiny),
                  ]),
                ),
              ]),
            ),
          ),
    ]);
  }

  Widget _setup() {
    final linkable = [for (final h in widget.habits) if (!habitArchived(h) && !serverDerivedHabits.contains(fmt.s(h['id']))) h];
    return Panel(
      key: const Key('focus-setup'),
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Start a focus session', style: T.title),
        const SizedBox(height: 4),
        Text('One thing, a set time, the phone face down.', style: T.small.copyWith(color: C.text2)),
        const SizedBox(height: 14),
        Field(label: 'What is it for', controller: _intent, hint: 'e.g. Draft the Dubai leverage memo'),
        Segmented(
          label: 'How long',
          options: [for (final m in FocusStore.presets) '$m min'],
          value: '$_minutes min',
          onChanged: (v) => setState(() => _minutes = int.parse(v.split(' ').first)),
        ),
        if (linkable.isNotEmpty)
          Segmented(
            label: 'Counts toward',
            options: ['None', for (final h in linkable) fmt.s(h['title'])],
            value: _habit.isEmpty ? 'None' : fmt.s(linkable.firstWhere((h) => fmt.s(h['id']) == _habit, orElse: () => {'title': 'None'})['title']),
            onChanged: (v) => setState(() => _habit = v == 'None' ? '' : fmt.s(linkable.firstWhere((h) => fmt.s(h['title']) == v)['id'])),
          ),
        FilledButton.icon(
          key: const Key('focus-start'),
          onPressed: () => _f.start(intent: _intent.text, minutes: _minutes, habitId: _habit),
          icon: const Icon(Icons.play_arrow_rounded),
          label: Text('Start $_minutes minutes'),
        ),
      ]),
    );
  }

  Widget _running(FocusRun r) {
    final now = DateTime.now();
    final left = math.max(0, r.remaining(now));
    final total = r.session.plannedMin * 60;
    final share = total == 0 ? 0.0 : (1 - left / total).clamp(0.0, 1.0);
    final mm = (left ~/ 60).toString().padLeft(2, '0'), ss = (left % 60).toString().padLeft(2, '0');
    return Panel(
      key: const Key('focus-running'),
      padding: const EdgeInsets.all(18),
      child: Column(children: [
        Text(r.session.intent.isEmpty ? 'Focus' : r.session.intent, style: T.title, textAlign: TextAlign.center),
        const SizedBox(height: 16),
        SizedBox(
          width: 190,
          height: 190,
          child: Stack(alignment: Alignment.center, children: [
            SizedBox(
              width: 190,
              height: 190,
              child: CircularProgressIndicator(value: share, strokeWidth: 10, color: r.paused ? C.amber : C.greenBright, backgroundColor: C.surface),
            ),
            Column(mainAxisSize: MainAxisSize.min, children: [
              Text('$mm:$ss', key: const Key('focus-clock'), style: T.headline.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
              Text(r.paused ? 'paused' : 'ends ${hm(now.add(Duration(seconds: left)).hour * 60 + now.add(Duration(seconds: left)).minute)}', style: T.tiny),
            ]),
          ]),
        ),
        const SizedBox(height: 16),
        Wrap(spacing: 10, runSpacing: 8, alignment: WrapAlignment.center, children: [
          FilledButton.tonalIcon(
            key: const Key('focus-pause'),
            onPressed: r.paused ? _f.resume : _f.pause,
            icon: Icon(r.paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
            label: Text(r.paused ? 'Resume' : 'Pause'),
          ),
          OutlinedButton(onPressed: () => _f.extend(10), child: const Text('+10 min')),
          FilledButton.icon(key: const Key('focus-stop'), onPressed: _finish, icon: const Icon(Icons.stop_rounded), label: const Text('End')),
        ]),
      ]),
    );
  }
}

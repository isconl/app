import 'package:flutter/material.dart';
import 'package:slate_ui/slate_ui.dart' show RowSummary, SlateClient, TodayData;

import '../../app_scope.dart';
import '../../services/slate_hub_client.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../shell.dart' show SecondaryScreen;
import '../views/slate.dart';
import '../views/slate_decisions.dart';
import 'common.dart';

/// BI26121005 (Sconl, 10 Dec 2026, on Real Talk module 08): Compass carries the weekly shape the module asks for:
/// plan three things on Monday, check them on Friday. The three are sprint goals whose note starts with the ISO week
/// (`week:2026-W50`), so they live in scope's plans with everything else, sync across phones, and need no new route.

/// ISO 8601 week key for [d], e.g. `2026-W50`.
String isoWeekKey(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  final thursday = day.add(Duration(days: 4 - day.weekday));
  final firstThursday = DateTime(thursday.year, 1, 4);
  final week1Monday = firstThursday.subtract(Duration(days: firstThursday.weekday - 1));
  final week = thursday.difference(week1Monday).inDays ~/ 7 + 1;
  return '${thursday.year}-W${week.toString().padLeft(2, '0')}';
}

/// The note prefix that ties a plan to a week.
String weekTag(DateTime d) => 'week:${isoWeekKey(d)}';

/// This week's three, in the order they were added.
List<Map<String, dynamic>> weekThree(List<Map<String, dynamic>> plans, DateTime now) {
  final tag = weekTag(now);
  return plans.where((p) => fmt.s(p['NOTE']).startsWith(tag)).toList()
    ..sort((a, b) => fmt.s(a['CREATED_AT']).compareTo(fmt.s(b['CREATED_AT'])));
}

/// Monday to Thursday is plan time; Friday on is check time.
bool isCheckDay(DateTime now) => now.weekday >= DateTime.friday;

class CompassWeek extends StatefulWidget {
  const CompassWeek({super.key, required this.plans, this.now});
  final List<Map<String, dynamic>> plans;
  final DateTime? now;

  @override
  State<CompassWeek> createState() => _CompassWeekState();
}

class _CompassWeekState extends State<CompassWeek> {
  final _field = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _add(DateTime now) async {
    final title = _field.text.trim();
    if (title.isEmpty || _busy) return;
    setState(() => _busy = true);
    final res = await AppScope.of(context).mutations.addPlan(title: title, horizon: 'sprint', note: '${weekTag(now)} (one of this week\'s three)');
    if (!mounted) return;
    setState(() => _busy = false);
    if (res.ok) {
      _field.clear();
    } else {
      toast(context, res.error ?? 'Could not add', error: true);
    }
  }

  Future<void> _mark(Map<String, dynamic> p, String status) async {
    final res = await AppScope.of(context).mutations.setPlanStatus(fmt.s(p['ID']), status);
    if (!mounted) return;
    if (!res.ok) toast(context, res.error ?? 'Could not save', error: true);
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.now ?? DateTime.now();
    final three = weekThree(widget.plans, now);
    final check = isCheckDay(now);
    final done = three.where((p) => fmt.s(p['STATUS']) == 'achieved').length;
    return Panel(
      key: const Key('compass-week'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('This week · ${isoWeekKey(now)}', style: T.label)),
          Text(check ? 'Friday check · $done of ${three.length} done' : 'Plan Monday, check Friday', style: T.tiny),
        ]),
        const SizedBox(height: 8),
        if (three.isEmpty)
          Text(check ? 'No three were set this week. Set next week\'s on Monday.' : 'Three things that make this week count. Name them now.',
              style: T.small.copyWith(color: C.text2)),
        for (final p in three)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              Icon(
                switch (fmt.s(p['STATUS'])) {
                  'achieved' => Icons.check_circle_rounded,
                  'missed' => Icons.cancel_outlined,
                  _ => Icons.radio_button_unchecked_rounded,
                },
                size: 18,
                color: switch (fmt.s(p['STATUS'])) { 'achieved' => C.green, 'missed' => C.red, _ => C.text3 },
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(fmt.s(p['TITLE']), style: T.body)),
              if (check && fmt.s(p['STATUS']) == 'active') ...[
                TextButton(onPressed: () => _mark(p, 'achieved'), child: const Text('Done')),
                TextButton(onPressed: () => _mark(p, 'missed'), child: const Text('Missed')),
              ],
            ]),
          ),
        if (three.length < 3 && !check)
          Row(children: [
            Expanded(
              child: TextField(
                key: const Key('compass-week-field'),
                controller: _field,
                decoration: InputDecoration(isDense: true, hintText: 'Thing ${three.length + 1} of 3'),
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _add(now),
              ),
            ),
            IconButton(tooltip: 'Add', icon: const Icon(Icons.add_rounded), onPressed: _busy ? null : () => _add(now)),
          ]),
      ]),
    );
  }
}

/// BI26121005: what slate holds for Sconl, on the planning page: decisions and hands steps waiting on him, and the day's
/// pace. Read through hub (the app holds no slate token); a failed read says so in one line.
class CompassSlate extends StatefulWidget {
  const CompassSlate({super.key, this.client});
  final SlateClient? client;

  @override
  State<CompassSlate> createState() => _CompassSlateState();
}

class _CompassSlateState extends State<CompassSlate> {
  Future<(List<RowSummary>, List<RowSummary>, TodayData?)>? _load;

  Future<(List<RowSummary>, List<RowSummary>, TodayData?)> _fetch(SlateClient c) async {
    final results = await Future.wait<Object?>([
      c.decisions().catchError((_) => <RowSummary>[]),
      c.rows(type: 'manual').catchError((_) => <RowSummary>[]),
      c.today().then<TodayData?>((t) => t).catchError((_) => null),
    ]);
    return (results[0] as List<RowSummary>, results[1] as List<RowSummary>, results[2] as TodayData?);
  }

  void _push(String title, Widget child) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => SecondaryScreen(title: title, child: child)));

  @override
  Widget build(BuildContext context) {
    _load ??= _fetch(widget.client ?? HubSlateClient(AppScope.of(context).api));
    return FutureBuilder<(List<RowSummary>, List<RowSummary>, TodayData?)>(
      future: _load,
      builder: (context, snap) {
        final data = snap.data;
        return Panel(
          key: const Key('compass-slate'),
          margin: const EdgeInsets.only(bottom: 12),
          onTap: () {
            SlateView.remembered = SlateTab.asks;
            _push('xSlate', const SlateView());
          },
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Expanded(child: Text('From slate', style: T.label)),
              if (data?.$3 != null) Text('${data!.$3!.closedToday} closed today · ${data.$3!.inFlight} in flight', style: T.tiny),
            ]),
            const SizedBox(height: 6),
            if (data == null)
              Text(snap.hasError ? 'slate could not be read just now.' : 'Reading slate...', style: T.small.copyWith(color: C.text3))
            else ...[
              InkWell(
                onTap: () => _push('Decisions & Risks', const DecisionsView()),
                child: Text('${data.$1.length} waiting on your call', style: T.body.copyWith(fontWeight: FontWeight.w600)),
              ),
              const SizedBox(height: 4),
              Text('${data.$2.length} hands steps', style: T.small.copyWith(color: C.text2)),
              for (final r in data.$2.take(3))
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('· ${r.title}', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small),
                ),
            ],
          ]),
        );
      },
    );
  }
}

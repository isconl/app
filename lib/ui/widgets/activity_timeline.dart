/// BI26121216 (Sconl, 12 Dec 2026: "the activities view here looks basic and mundane... improve it, make it more
/// elegant, detailed, aesthetic, elaborate, granular", and "ensure they are propagated across the whole app, all the
/// activity views"). One timeline every Activity destination draws with: days as headers with their totals, each entry
/// a coloured icon on a thread, its title, a detail line, the time or duration, and filter chips by kind.
library;

import 'package:flutter/material.dart';

import '../../theme.dart';

/// One thing that happened.
class ActivityEntry {
  const ActivityEntry({
    required this.day,
    required this.kind,
    required this.title,
    this.detail,
    this.at,
    this.duration,
    this.icon,
    this.color,
    this.count,
  });

  /// The calendar day it belongs to (time of day ignored).
  final DateTime day;

  /// A short kind used for the filter chips and the default icon: visit, time, change, habit, lesson, money, note ...
  final String kind;
  final String title;
  final String? detail;
  final DateTime? at;
  final Duration? duration;
  final IconData? icon;
  final Color? color;
  final int? count;
}

/// The icon and colour a kind takes when an entry names none.
(IconData, Color) activityLook(String kind) => switch (kind) {
      'visit' => (Icons.login_rounded, const Color(0xFF58A6FF)),
      'time' => (Icons.timer_outlined, C.cyan),
      'change' => (Icons.edit_rounded, C.amber),
      'queued' => (Icons.cloud_upload_outlined, C.text3),
      'habit' => (Icons.check_circle_rounded, C.greenBright),
      'sleep' => (Icons.bedtime_rounded, const Color(0xFFA371F7)),
      'lesson' || 'study' => (Icons.menu_book_rounded, C.greenBright),
      'focus' => (Icons.center_focus_strong_rounded, C.cyan),
      'steps' => (Icons.directions_walk_rounded, const Color(0xFFA371F7)),
      'money' => (Icons.payments_rounded, C.green),
      'note' => (Icons.sticky_note_2_rounded, C.amber),
      _ => (Icons.circle_rounded, C.text3),
    };

String activityDayLabel(DateTime d, DateTime today) {
  final a = DateTime(d.year, d.month, d.day), t = DateTime(today.year, today.month, today.day);
  final diff = t.difference(a).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${wd[a.weekday - 1]} ${a.day} ${mo[a.month - 1]}${a.year == t.year ? '' : ' ${a.year}'}';
}

String activityDuration(Duration d) {
  final m = d.inMinutes;
  if (m < 1) return '${d.inSeconds}s';
  if (m < 60) return '${m}m';
  return '${m ~/ 60}h ${(m % 60).toString().padLeft(2, '0')}m';
}

class ActivityTimeline extends StatefulWidget {
  const ActivityTimeline({
    super.key,
    required this.entries,
    this.emptyText = 'Nothing recorded yet.',
    this.kindLabels = const {},
    this.today,
    this.scrollable = true,
    this.padding = const EdgeInsets.fromLTRB(14, 6, 14, 96),
  });

  final List<ActivityEntry> entries;
  final String emptyText;

  /// Chip labels by kind (a kind not named shows capitalised).
  final Map<String, String> kindLabels;
  final DateTime? today;

  /// False when the timeline sits inside a view that already scrolls.
  final bool scrollable;
  final EdgeInsets padding;

  @override
  State<ActivityTimeline> createState() => _ActivityTimelineState();
}

class _ActivityTimelineState extends State<ActivityTimeline> {
  String? _kind;

  String _label(String k) => widget.kindLabels[k] ?? (k.isEmpty ? k : '${k[0].toUpperCase()}${k.substring(1)}');

  @override
  Widget build(BuildContext context) {
    final today = widget.today ?? DateTime.now();
    final kinds = <String>[];
    for (final e in widget.entries) {
      if (!kinds.contains(e.kind)) kinds.add(e.kind);
    }
    final shown = _kind == null ? widget.entries : widget.entries.where((e) => e.kind == _kind).toList();
    final byDay = <DateTime, List<ActivityEntry>>{};
    for (final e in shown) {
      byDay.putIfAbsent(DateTime(e.day.year, e.day.month, e.day.day), () => []).add(e);
    }
    final days = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
    final children = <Widget>[
      if (kinds.length > 1)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                key: const Key('activity-filter-all'),
                label: Text('All · ${widget.entries.length}', style: T.tiny),
                selected: _kind == null,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => setState(() => _kind = null),
              ),
            ),
            for (final k in kinds)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  key: Key('activity-filter-$k'),
                  avatar: Icon(activityLook(k).$1, size: 14, color: activityLook(k).$2),
                  label: Text(_label(k), style: T.tiny),
                  selected: _kind == k,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => setState(() => _kind = _kind == k ? null : k),
                ),
              ),
          ]),
        ),
      if (days.isEmpty)
        Padding(
          key: const Key('activity-empty'),
          padding: const EdgeInsets.all(20),
          child: Text(widget.emptyText, style: T.body2.copyWith(color: C.text2)),
        ),
      for (final d in days) _DayCard(day: d, label: activityDayLabel(d, today), entries: byDay[d]!),
    ];
    if (!widget.scrollable) {
      return Padding(padding: widget.padding, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children));
    }
    return ListView(key: const Key('activity-timeline'), padding: widget.padding, children: children);
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard({required this.day, required this.label, required this.entries});
  final DateTime day;
  final String label;
  final List<ActivityEntry> entries;

  @override
  Widget build(BuildContext context) {
    final total = entries.fold<Duration>(Duration.zero, (a, e) => e.kind == 'time' && e.duration != null ? a + e.duration! : a);
    final sorted = [...entries]..sort((a, b) => (b.at ?? b.day).compareTo(a.at ?? a.day));
    return Container(
      key: Key('activity-day-${day.year}-${day.month}-${day.day}'),
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.border)),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text(label, style: T.w600(T.body2)),
          const Spacer(),
          Text(
            [
              '${entries.length} item${entries.length == 1 ? '' : 's'}',
              if (total > Duration.zero) activityDuration(total),
            ].join(' · '),
            style: T.tiny.copyWith(color: C.text3),
          ),
        ]),
        const SizedBox(height: 6),
        for (var i = 0; i < sorted.length; i++) _Row(e: sorted[i], last: i == sorted.length - 1),
      ]),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.e, required this.last});
  final ActivityEntry e;
  final bool last;

  String _two(int n) => n.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    final look = activityLook(e.kind);
    final icon = e.icon ?? look.$1;
    final color = e.color ?? look.$2;
    final trailing = e.duration != null
        ? activityDuration(e.duration!)
        : (e.at != null ? '${_two(e.at!.hour)}:${_two(e.at!.minute)}' : (e.count != null ? '×${e.count}' : ''));
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 28,
          child: Column(children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(color: color.withValues(alpha: 0.16), shape: BoxShape.circle, border: Border.all(color: color.withValues(alpha: 0.5))),
              child: Icon(icon, size: 13, color: color),
            ),
            if (!last) Expanded(child: Container(width: 1.4, color: C.border)),
          ]),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10, top: 2),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e.title, style: T.small.copyWith(color: C.text, fontWeight: FontWeight.w600)),
              if (e.detail != null && e.detail!.isNotEmpty) Text(e.detail!, style: T.tiny.copyWith(color: C.text3)),
            ]),
          ),
        ),
        if (trailing.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 3, left: 8),
            child: Text(trailing, style: T.monoSmall.copyWith(color: color)),
          ),
      ]),
    );
  }
}

/// BI26121216 (Sconl, 12 Dec 2026: "the activities view here looks basic and mundane... improve it, make it more
/// elegant, detailed, aesthetic, elaborate, granular", and "ensure they are propagated across the whole app, all the
/// activity views"). One timeline every Activity destination draws with: days as headers with their totals, each entry
/// a coloured icon on a thread, its title, a detail line, the time or duration, and filter chips by kind.
library;

import 'dart:math' as math;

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
      'visit' => (Icons.door_front_door_outlined, const Color(0xFF58A6FF)),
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


// ─────────────────────────────────────────────────────────────────────────────────────────────────────────────────────
// BI26121240 (Sconl, 12 Dec 2026: "I absolutely love the activity view here [iSpark] ... implement the same elegance in
// the activity view across the whole app"). iSpark's Activity reads as: a live card when something is running, a
// gradient card with an accent bar, an uppercase title, a caption of active days and streaks and a calendar heat map,
// then every entry on the timeline. [ActivityPage] is that layout, and every Activity destination draws with it.
// ─────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

/// The iSpark card: a soft gradient from the accent, a short accent bar and an uppercase title, then a caption.
class ActivityCard extends StatelessWidget {
  const ActivityCard({super.key, required this.title, this.caption, required this.child, this.accent = C.greenBright, this.trailing});
  final String title;
  final String? caption;
  final Widget child;
  final Color accent;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        decoration: BoxDecoration(
          color: C.panel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: C.border),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [accent.withValues(alpha: 0.06), C.panel],
          ),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(width: 3, height: 14, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 8),
            Expanded(child: Text(title.toUpperCase(), style: T.label.copyWith(letterSpacing: 0.9, color: C.text2))),
            ?trailing,
          ]),
          if (caption != null) ...[
            const SizedBox(height: 6),
            Text(caption!, style: T.tiny.copyWith(color: C.text3)),
          ],
          const SizedBox(height: 12),
          child,
        ]),
      );
}

/// Active days, the current streak and the best streak over the days that had anything, counted back from [today].
({int active, int streak, int best}) activityStreaks(Iterable<DateTime> days, DateTime today, {int window = 365}) {
  final t = DateTime(today.year, today.month, today.day);
  final set = <int>{};
  for (final d in days) {
    final n = t.difference(DateTime(d.year, d.month, d.day)).inDays;
    if (n >= 0 && n < window) set.add(n);
  }
  var streak = 0;
  // A streak still counts when today is empty so far: it runs from yesterday.
  var i = set.contains(0) ? 0 : 1;
  while (set.contains(i)) {
    streak++;
    i++;
  }
  var best = 0, run = 0;
  for (var k = window - 1; k >= 0; k--) {
    if (set.contains(k)) {
      run++;
      best = math.max(best, run);
    } else {
      run = 0;
    }
  }
  return (active: set.length, streak: streak, best: best);
}

/// How much happened on a day: its entries, and a minute of time counts a little more, so busy days stand out.
Map<DateTime, double> activityWeights(List<ActivityEntry> entries) {
  final out = <DateTime, double>{};
  for (final e in entries) {
    final d = DateTime(e.day.year, e.day.month, e.day.day);
    final w = 1.0 + (e.duration == null ? 0 : e.duration!.inMinutes / 10) + ((e.count ?? 1) - 1) * 0.25;
    out[d] = (out[d] ?? 0) + w;
  }
  return out;
}

/// A calendar heat map like iSpark's year: one square a day, weeks as columns, today outlined in amber, the newest
/// week at the right. [weeks] sets the span (53 is a year).
class ActivityHeatmap extends StatelessWidget {
  const ActivityHeatmap({super.key, required this.weights, required this.today, this.weeks = 53});
  final Map<DateTime, double> weights;
  final DateTime today;
  final int weeks;

  static Color shade(double v) => v <= 0 ? C.surface : Color.lerp(const Color(0xFF0E4429), const Color(0xFF39D353), v)!;

  @override
  Widget build(BuildContext context) {
    final t = DateTime(today.year, today.month, today.day);
    final span = weeks * 7 - (7 - t.weekday);
    final first = t.subtract(Duration(days: span - 1));
    final lead = first.weekday - 1;
    final values = List<double>.generate(span, (i) => weights[first.add(Duration(days: i))] ?? 0);
    final max = values.fold<double>(0, math.max);
    final cols = ((span + lead) / 7).ceil();
    return LayoutBuilder(builder: (context, c) {
      final cell = math.max(9.0, math.min(18.0, (c.maxWidth - 2) / cols));
      final grid = SizedBox(
        key: const Key('activity-heatmap'),
        width: cell * cols,
        height: cell * 7,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOut,
          builder: (_, a, _) => CustomPaint(painter: _HeatPainter(values, lead, cell, max, a)),
        ),
      );
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SingleChildScrollView(scrollDirection: Axis.horizontal, reverse: true, child: grid),
        const SizedBox(height: 8),
        Row(children: [
          Text('Less', style: T.tiny.copyWith(color: C.text3, fontSize: 9)),
          const SizedBox(width: 4),
          for (final v in const [0.0, 0.25, 0.5, 0.75, 1.0])
            Container(
              width: 9,
              height: 9,
              margin: const EdgeInsets.symmetric(horizontal: 1.5),
              decoration: BoxDecoration(color: shade(v), borderRadius: BorderRadius.circular(2)),
            ),
          const SizedBox(width: 4),
          Text('More', style: T.tiny.copyWith(color: C.text3, fontSize: 9)),
        ]),
      ]);
    });
  }
}

class _HeatPainter extends CustomPainter {
  _HeatPainter(this.v, this.lead, this.cell, this.max, this.t);
  final List<double> v;
  final int lead;
  final double cell, max, t;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint();
    final shown = (v.length * t).round();
    for (var i = 0; i < v.length; i++) {
      final pos = i + lead;
      final x = (pos ~/ 7) * cell, y = (pos % 7) * cell;
      final s = v[i] > 0 && max > 0 ? 0.25 + 0.75 * math.sqrt(v[i] / max) : 0.0;
      p.color = i < shown ? ActivityHeatmap.shade(s) : C.surface;
      final r = RRect.fromRectAndRadius(Rect.fromLTWH(x + 1, y + 1, cell - 2, cell - 2), const Radius.circular(2));
      canvas.drawRRect(r, p);
      if (i == v.length - 1) {
        canvas.drawRRect(r, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = C.amber);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HeatPainter o) => o.v != v || o.t != t || o.cell != cell;
}

/// Every Activity destination's page: an optional live card on top, the summary card (caption of active days and
/// streaks, and the heat map, or a [map] the view brings), anything the view adds, then the timeline.
class ActivityPage extends StatelessWidget {
  const ActivityPage({
    super.key,
    required this.title,
    required this.entries,
    this.top = const [],
    this.middle = const [],
    this.map,
    this.caption,
    this.weeks = 53,
    this.windowDays,
    this.accent = C.greenBright,
    this.emptyText = 'Nothing recorded yet.',
    this.kindLabels = const {},
    this.today,
    this.scrollable = true,
    this.padding = const EdgeInsets.fromLTRB(14, 10, 14, 96),
  });

  /// The summary card's title, e.g. "Study activity".
  final String title;
  final List<ActivityEntry> entries;

  /// Cards above the summary (iSpark's Now card, QFloat's SMS import).
  final List<Widget> top;

  /// Cards between the summary and the timeline.
  final List<Widget> middle;

  /// A heat map the view draws itself (iSpark's minutes per day); otherwise one is drawn from [entries].
  final Widget? map;

  /// The summary caption; otherwise active days and streaks counted from [entries].
  final String? caption;
  final int weeks;

  /// How many days the entries cover, named in the caption ("in 30 days") when it is not a year.
  final int? windowDays;
  final Color accent;
  final String emptyText;
  final Map<String, String> kindLabels;
  final DateTime? today;
  final bool scrollable;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final now = today ?? DateTime.now();
    String cap() {
      final s = activityStreaks(entries.map((e) => e.day), now, window: weeks * 7);
      final span = windowDays == null || windowDays! >= 365 ? 'this year' : 'in the last $windowDays days';
      return '${s.active} active day${s.active == 1 ? '' : 's'} $span · streak ${s.streak} d (best ${s.best})';
    }

    final children = <Widget>[
      ...top,
      ActivityCard(
        key: const Key('activity-summary'),
        title: title,
        caption: caption ?? cap(),
        accent: accent,
        child: map ?? ActivityHeatmap(weights: activityWeights(entries), today: now, weeks: weeks),
      ),
      ...middle,
      ActivityTimeline(
        scrollable: false,
        padding: const EdgeInsets.only(top: 4),
        today: now,
        kindLabels: kindLabels,
        emptyText: emptyText,
        entries: entries,
      ),
    ];
    if (!scrollable) {
      return Padding(padding: padding, child: Column(key: const Key('activity-page'), crossAxisAlignment: CrossAxisAlignment.stretch, children: children));
    }
    return ListView(key: const Key('activity-page'), padding: padding, children: children);
  }
}

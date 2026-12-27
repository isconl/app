import 'package:flutter/material.dart';

import '../../../theme.dart';
import '../../../util/fmt.dart' as fmt;
import '../data/module_order.dart';
import '../../../ui/widgets/common.dart';
import '../../../ui/widgets/gap_column.dart';
import 'learning.dart' show LearningGroup, moduleStatusColor;

/// BI26122364 (Sconl, 23 Dec 2026: "improve the ispark campus ui, make it more powerful and more beautiful"). The
/// head of Campus, on the shell with no card around it: where he left off, every track's progress as a chip that
/// also filters, a search over every course and module on the phone, and the courses of the chosen track with a
/// bar each. Everything reads the learning payload already on the phone, so it works offline. The study pick, read
/// later, recall and campus bands follow below it (built by the caller).
class CampusHead extends StatefulWidget {
  const CampusHead({super.key, required this.courses, required this.tracks, required this.coursesForTrack, required this.onOpen});

  final List<Map<String, dynamic>> courses;
  final List<LearningGroup> tracks;
  final Map<String, List<Map<String, dynamic>>> coursesForTrack;

  /// Opens a module (course id, lesson file).
  final void Function(String courseId, String lesson) onOpen;

  @override
  State<CampusHead> createState() => _CampusHeadState();
}

String courseIdOf(Map<String, dynamic> c) => fmt.s(c['ID']).isEmpty ? fmt.s(c['id']) : fmt.s(c['ID']);

/// Done and total modules of a course.
(int, int) courseProgress(Map<String, dynamic> c) {
  final ls = fmt.lm(c['lessons']);
  return (ls.where((l) => fmt.s(l['status']).toLowerCase() == 'done').length, ls.length);
}

/// Where he left off: the newest module he is learning or has opened, else the first unread one of the most
/// advanced course. Null when nothing is started.
({Map<String, dynamic> course, Map<String, dynamic> lesson})? continuePoint(List<Map<String, dynamic>> courses) {
  ({Map<String, dynamic> course, Map<String, dynamic> lesson})? best;
  var bestAt = '';
  for (final c in courses) {
    for (final l in fmt.lm(c['lessons'])) {
      final st = fmt.s(l['status']).toLowerCase();
      if (st != 'learning' && st != 'opened') continue;
      final at = fmt.s(l['updated']).isNotEmpty ? fmt.s(l['updated']) : fmt.s(l['opened']);
      if (best == null || at.compareTo(bestAt) > 0) {
        best = (course: c, lesson: l);
        bestAt = at;
      }
    }
  }
  if (best != null) return best;
  Map<String, dynamic>? top;
  var topPct = -1.0;
  for (final c in courses) {
    final (d, n) = courseProgress(c);
    if (n == 0 || d == n) continue;
    final pct = d / n;
    if (pct > topPct) {
      top = c;
      topPct = pct;
    }
  }
  if (top == null || topPct <= 0) return null;
  final next = orderedModules(fmt.lm(top['lessons'])).firstWhere((l) => fmt.s(l['status']).toLowerCase() != 'done');
  return (course: top, lesson: next);
}

class _CampusHeadState extends State<CampusHead> {
  String? _track;
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final cont = continuePoint(widget.courses);
    final shown = _track == null ? widget.courses : (widget.coursesForTrack[_track] ?? const []);
    final q = _q.trim().toLowerCase();
    final hits = <({Map<String, dynamic> course, Map<String, dynamic> lesson})>[];
    if (q.length >= 2) {
      for (final c in widget.courses) {
        for (final l in fmt.lm(c['lessons'])) {
          if (fmt.s(l['title']).toLowerCase().contains(q) || fmt.s(c['TITLE']).toLowerCase().contains(q)) {
            hits.add((course: c, lesson: l));
            if (hits.length >= 12) break;
          }
        }
        if (hits.length >= 12) break;
      }
    }
    return GapColumn(key: const Key('campus-head'), children: [
      if (cont != null) _continue(cont),
      _trackChips(),
      TextField(
        key: const Key('campus-search'),
        onChanged: (v) => setState(() => _q = v),
        style: T.body2,
        decoration: InputDecoration(
          isDense: true,
          prefixIcon: const Icon(Icons.search_rounded, size: 18),
          hintText: 'Search every course and module',
          hintStyle: T.small.copyWith(color: C.text3),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(Sz.rMd), borderSide: const BorderSide(color: C.border)),
        ),
      ),
      if (q.length >= 2)
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (hits.isEmpty) Text('Nothing on this phone matches.', style: T.small.copyWith(color: C.text3)),
          for (final h in hits)
            InkWell(
              key: Key('campus-hit-${courseIdOf(h.course)}-${fmt.s(h.lesson['file'])}'),
              onTap: () => widget.onOpen(courseIdOf(h.course), fmt.s(h.lesson['file'])),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  Container(width: 6, height: 6, decoration: BoxDecoration(shape: BoxShape.circle, color: moduleStatusColor(fmt.s(h.lesson['status']), C.green))),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(fmt.s(h.lesson['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: T.body2.copyWith(color: C.text)),
                      Text(fmt.s(h.course['TITLE']), style: T.tiny.copyWith(color: C.text3)),
                    ]),
                  ),
                ]),
              ),
            ),
        ])
      else
        _courseBars(shown),
    ]);
  }

  Widget _continue(({Map<String, dynamic> course, Map<String, dynamic> lesson}) p) {
    final (d, n) = courseProgress(p.course);
    final pct = n == 0 ? 0.0 : d / n;
    return InkWell(
      key: const Key('campus-continue'),
      borderRadius: BorderRadius.circular(Sz.rMd),
      onTap: () => widget.onOpen(courseIdOf(p.course), fmt.s(p.lesson['file'])),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          SizedBox(
            width: 52,
            height: 52,
            child: Stack(alignment: Alignment.center, children: [
              CircularProgressIndicator(value: pct, strokeWidth: 4, color: C.green, backgroundColor: C.surface),
              Text('${(pct * 100).round()}%', style: T.tiny.copyWith(color: C.text)),
            ]),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('CONTINUE', style: T.label.copyWith(color: C.green, letterSpacing: 0.9, fontSize: 10)),
              const SizedBox(height: 2),
              Text(fmt.s(p.lesson['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: T.title),
              Text('${fmt.s(p.course['TITLE'])} · $d of $n read', style: T.small.copyWith(color: C.text2)),
            ]),
          ),
          const Icon(Icons.play_circle_fill_rounded, color: C.green, size: 32),
        ]),
      ),
    );
  }

  Widget _trackChips() => SizedBox(
        height: 70,
        child: ListView(
          key: const Key('campus-tracks'),
          scrollDirection: Axis.horizontal,
          children: [
            for (final g in widget.tracks)
              Padding(
                padding: const EdgeInsets.only(right: Sz.cardGap),
                child: InkWell(
                  key: Key('campus-track-${g.id}'),
                  borderRadius: BorderRadius.circular(Sz.rMd),
                  onTap: () => setState(() => _track = _track == g.id ? null : g.id),
                  child: Container(
                    width: 132,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: _track == g.id ? g.color.withValues(alpha: 0.18) : Colors.transparent,
                      borderRadius: BorderRadius.circular(Sz.rMd),
                      border: Border.all(color: _track == g.id ? g.color : C.border),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Text(g.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.w600(T.small).copyWith(color: C.text)),
                      Text('${(widget.coursesForTrack[g.id] ?? const []).length} courses · ${g.progressPct}%', style: T.tiny.copyWith(color: C.text3)),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(value: g.progressPct / 100, minHeight: 3, color: g.color, backgroundColor: C.surface),
                      ),
                    ]),
                  ),
                ),
              ),
          ],
        ),
      );

  Widget _courseBars(List<Map<String, dynamic>> shown) {
    final sorted = [...shown]..sort((a, b) {
        final (da, na) = courseProgress(a);
        final (db, nb) = courseProgress(b);
        final pa = na == 0 ? 0.0 : da / na, pb = nb == 0 ? 0.0 : db / nb;
        // In progress first (most read first), then not started, then finished.
        int rank(double p) => p > 0 && p < 1 ? 0 : p == 0 ? 1 : 2;
        final r = rank(pa).compareTo(rank(pb));
        return r != 0 ? r : pb.compareTo(pa);
      });
    if (sorted.isEmpty) return Text('No courses in this track yet.', style: T.small.copyWith(color: C.text3));
    return Column(key: const Key('campus-courses'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel(_track == null ? 'Courses' : 'Courses in this track'),
      for (final c in sorted.take(_track == null ? 6 : 50))
        Builder(builder: (context) {
          final (d, n) = courseProgress(c);
          final next = orderedModules(fmt.lm(c['lessons'])).where((l) => fmt.s(l['status']).toLowerCase() != 'done').firstOrNull;
          return InkWell(
            key: Key('campus-course-${courseIdOf(c)}'),
            onTap: next == null ? null : () => widget.onOpen(courseIdOf(c), fmt.s(next['file'])),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(fmt.s(c['TITLE']).isEmpty ? courseIdOf(c) : fmt.s(c['TITLE']), maxLines: 1, overflow: TextOverflow.ellipsis, style: T.body2.copyWith(color: C.text))),
                  Text('$d/$n', style: T.monoSmall.copyWith(color: d == n && n > 0 ? C.green : C.text3)),
                ]),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(value: n == 0 ? 0 : d / n, minHeight: 3, color: C.green, backgroundColor: C.surface),
                ),
              ]),
            ),
          );
        }),
    ]);
  }
}

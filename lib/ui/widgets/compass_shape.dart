/// BI26121329 (Sconl, 13 Dec 2026): the compass is "my center for all planning, from events, to focus to key dates
/// ... the source of truth for the time blocks and the themes ... make it more understandable and usable".
///
/// The top of the compass, per the notes architecture (section 5): one plain sentence on what the page is for, then
/// Today's shape (one bar from midnight to midnight coloured by block, now marked), then the Blocks themselves, each
/// editable in place (name, start, end, note; saved through vault's blocks.save, queued offline), then Ahead: the next
/// key dates. Every other view that shows blocks reads the same `/api/blocks` snapshot this edits.
library;

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../theme.dart';
import '../../util/day_blocks.dart';
import '../../util/fmt.dart' as fmt;
import '../../util/key_dates.dart';
import 'common.dart';

/// One block as the compass draws it. Pure, so it is tested.
class ShapeBlock {
  const ShapeBlock({required this.id, required this.name, required this.axis, required this.start, required this.end, this.note = ''});
  final String id, name, axis, note;

  /// Minutes after midnight. [end] may be before [start] (Rest runs 21:00 to 05:00).
  final int start, end;

  bool get wraps => end <= start;
  int get minutes => wraps ? end + 1440 - start : end - start;
  String get span => '${clock(start)} to ${clock(end)}';

  static String clock(int m) => '${(m ~/ 60 % 24).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

  /// `HH:MM` to minutes, or null.
  static int? parse(String s) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(s.trim());
    if (m == null) return null;
    final h = int.parse(m.group(1)!), mi = int.parse(m.group(2)!);
    if (h > 23 || mi > 59) return null;
    return h * 60 + mi;
  }

  bool covers(int minute) => wraps ? (minute >= start || minute < end) : (minute >= start && minute < end);

  Color get color => Color(kAxisToneHex[axis] ?? 0xFF7C828D);

  static ShapeBlock? from(Map<String, dynamic> b) {
    int? n(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    final start = n(b['start'] ?? b['START']), end = n(b['end'] ?? b['END']);
    if (start == null || end == null) return null;
    return ShapeBlock(
      id: fmt.s(b['id'] ?? b['ID']),
      name: fmt.s(b['name'] ?? b['NAME']).isEmpty ? 'Block' : fmt.s(b['name'] ?? b['NAME']),
      axis: fmt.s(b['axis'] ?? b['AXIS']).toLowerCase(),
      start: start,
      end: end,
      note: fmt.s(b['note'] ?? b['NOTE']),
    );
  }
}

/// The day's blocks in clock order, from the `/api/blocks` answer, or the default day when there is none yet.
List<ShapeBlock> shapeBlocks(dynamic blocksAnswer) {
  final raw = fmt.lm(fmt.m(blocksAnswer)['blocks']);
  final src = raw.isNotEmpty ? raw : kDefaultDayBlocks;
  return [for (final b in src) ?ShapeBlock.from(b)]..sort((a, b) => a.start.compareTo(b.start));
}

/// The block that holds [minute], if any.
ShapeBlock? blockAt(List<ShapeBlock> blocks, int minute) {
  for (final b in blocks) {
    if (b.covers(minute)) return b;
  }
  return null;
}

/// The validation the server applies, before a change is sent: start and end read as HH:MM, and only Rest may
/// cross midnight. Returns the reason, or null when the change is fine.
String? blockEditProblem(ShapeBlock b, String start, String end) {
  final s = ShapeBlock.parse(start), e = ShapeBlock.parse(end);
  if (s == null) return 'Start must read as HH:MM';
  if (e == null) return 'End must read as HH:MM';
  if (e <= s && b.axis != 'rest') return 'A block has to end after it starts';
  return null;
}

class CompassShape extends StatelessWidget {
  const CompassShape({super.key, this.now});

  /// For tests.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([services.store.day, services.store.dates]),
      builder: (context, _) {
        final blocks = shapeBlocks(services.store.day.value);
        final t = now ?? DateTime.now();
        final minute = t.hour * 60 + t.minute;
        final current = blockAt(blocks, minute);
        final ahead = pickKeyDates(fmt.lm(fmt.m(services.store.dates.value)['dates']), t, count: 3);
        return Column(key: const Key('compass-shape'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Your days are shaped here: blocks, themes and what is coming.', style: T.small.copyWith(color: C.text3)),
          const SizedBox(height: 14),
          _label("TODAY'S SHAPE"),
          const SizedBox(height: 6),
          _DayBar(blocks: blocks, minute: minute, onTap: (b) => editBlock(context, b)),
          const SizedBox(height: 6),
          Text(
            current == null ? 'Between blocks' : 'Now: ${current.name}, until ${ShapeBlock.clock(current.end)}',
            style: T.tiny.copyWith(color: C.text2),
          ),
          const SizedBox(height: 16),
          _label('BLOCKS · ${blocks.length}'),
          const SizedBox(height: 4),
          for (final b in blocks)
            InkWell(
              key: Key('compass-block-${b.id.isEmpty ? b.name : b.id}'),
              borderRadius: BorderRadius.circular(10),
              onTap: b.id.isEmpty ? null : () => editBlock(context, b),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
                child: Row(children: [
                  Container(width: 4, height: 26, decoration: BoxDecoration(color: b.color, borderRadius: BorderRadius.circular(2))),
                  const SizedBox(width: 10),
                  SizedBox(width: 96, child: Text(b.span, style: T.monoSmall.copyWith(color: C.text3))),
                  Expanded(
                    child: Text(b.name,
                        style: T.body2.copyWith(fontWeight: identical(b, current) ? FontWeight.w700 : null, color: identical(b, current) ? C.text : C.text2)),
                  ),
                  if (b.id.isNotEmpty) const Icon(Icons.edit_outlined, size: 15, color: C.text3),
                ]),
              ),
            ),
          if (ahead.isNotEmpty) ...[
            const SizedBox(height: 14),
            _label('AHEAD'),
            const SizedBox(height: 4),
            for (final d in ahead)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(children: [
                  const Icon(Icons.event_rounded, size: 15, color: C.text3),
                  const SizedBox(width: 10),
                  Expanded(child: Text(d.title, style: T.small)),
                  Text(d.daysAway == 0 ? 'today' : 'in ${d.daysAway} d', style: T.monoSmall.copyWith(color: C.text3)),
                ]),
              ),
          ],
        ]);
      },
    );
  }

  static Widget _label(String s) => Text(s, style: T.monoSmall.copyWith(fontSize: 10, color: C.text3, letterSpacing: 0.8));

  /// Edit one block in place: name, start, end and note. Saved through `/api/blocks` (queued when offline), then the
  /// day is read again so every view shows the change.
  static Future<void> editBlock(BuildContext context, ShapeBlock b) async {
    if (b.id.isEmpty) return;
    final services = AppScope.of(context);
    final name = TextEditingController(text: b.name);
    final start = TextEditingController(text: ShapeBlock.clock(b.start));
    final end = TextEditingController(text: ShapeBlock.clock(b.end));
    final note = TextEditingController(text: b.note);
    String? problem;
    await showFormSheet<void>(
      context,
      title: 'Edit ${b.name}',
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Field(label: 'Name', controller: name),
          Row(children: [
            Expanded(child: Field(label: 'Start (HH:MM)', controller: start, keyboardType: TextInputType.datetime)),
            const SizedBox(width: 10),
            Expanded(child: Field(label: 'End (HH:MM)', controller: end, keyboardType: TextInputType.datetime)),
          ]),
          Field(label: 'Note', controller: note, hint: 'optional'),
          if (problem != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(problem!, style: T.small.copyWith(color: C.red))),
          FilledButton(
            key: const Key('compass-block-save'),
            onPressed: () async {
              final why = blockEditProblem(b, start.text, end.text);
              if (why != null) {
                setSheet(() => problem = why);
                return;
              }
              Navigator.pop(ctx);
              try {
                final r = fmt.m(await services.api.postJson('/api/blocks', {
                  'id': b.id,
                  'name': name.text.trim(),
                  'start': start.text.trim(),
                  'end': end.text.trim(),
                  'note': note.text.trim(),
                }));
                if (context.mounted) toast(context, r['queued'] == true ? 'Saved here; it goes to the server when the network is back' : '${name.text.trim()} saved');
                await services.store.day.refresh();
              } catch (e) {
                if (context.mounted) toast(context, 'Could not save: $e', error: true);
              }
            },
            child: const Text('Save'),
          ),
        ]),
      ),
    );
  }
}

/// One bar from midnight to midnight, a segment per block in its colour, a line at now.
class _DayBar extends StatelessWidget {
  const _DayBar({required this.blocks, required this.minute, required this.onTap});
  final List<ShapeBlock> blocks;
  final int minute;
  final void Function(ShapeBlock) onTap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      double x(int m) => w * (m / 1440);
      final segs = <Widget>[];
      for (final b in blocks) {
        final parts = b.wraps ? [(b.start, 1440), (0, b.end)] : [(b.start, b.end)];
        for (final (s, e) in parts) {
          segs.add(Positioned(
            left: x(s),
            width: (x(e) - x(s) - 1).clamp(1.0, w),
            top: 0,
            bottom: 0,
            child: GestureDetector(
              onTap: b.id.isEmpty ? null : () => onTap(b),
              child: Container(decoration: BoxDecoration(color: b.color.withValues(alpha: b.covers(minute) ? 1 : 0.55), borderRadius: BorderRadius.circular(4))),
            ),
          ));
        }
      }
      return SizedBox(
        height: 30,
        child: Stack(clipBehavior: Clip.none, children: [
          ...segs,
          Positioned(left: x(minute) - 1, width: 2, top: -4, bottom: -4, child: Container(color: C.text)),
        ]),
      );
    });
  }
}

/// BI26122576: the time converter. One tap from iSignal's world clock card or the list of every country. Set a time in
/// any city, by slider, by typing it or in words, and every pinned city shows its own at once; tap another city's time to
/// set that one instead. The arithmetic and its honesty about clock changes live in util/time_convert.dart.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme.dart';
import '../../util/time_convert.dart';
import '../../util/world_clock.dart';
import 'centered_card.dart';
import 'common.dart';
import 'world_clock.dart' show WorldClockPins;

Future<void> showTimeConverter(BuildContext context, {DateTime Function()? now}) => showCenteredCard<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.bgRaised,
      builder: (_) => TimeConverter(now: now ?? DateTime.now),
    );

/// The button that opens it.
class ConvertTimeButton extends StatelessWidget {
  const ConvertTimeButton({super.key, this.now});
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Convert a time',
        onTap: () => showTimeConverter(context, now: now),
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(Sz.rButton),
          onTap: () => showTimeConverter(context, now: now),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(color: C.greenBg, borderRadius: BorderRadius.circular(9)),
              child: Text('Convert', textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3), style: T.small.copyWith(color: C.greenBright, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
      );
}

class TimeConverter extends StatefulWidget {
  const TimeConverter({super.key, required this.now});
  final DateTime Function() now;

  @override
  State<TimeConverter> createState() => _TimeConverterState();
}

class _TimeConverterState extends State<TimeConverter> {
  final _words = TextEditingController();
  WorldCity _city = homeCity;
  late DateTime _wall = _quarter(wallAt(homeCity, widget.now()).wall);

  /// Which of the two instants, in the hour a clock change repeats. Null until he says.
  int? _which;
  ReadResult? _read;

  static DateTime _quarter(DateTime t) => DateTime.utc(t.year, t.month, t.day, t.hour, t.minute ~/ 15 * 15);

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  List<WorldCity> get _cities {
    final pinned = [homeCity, ...WorldClockPins.instance.cities.where((c) => c.id != homeCity.id)];
    return [if (!pinned.any((c) => c.id == _city.id)) _city, ...pinned];
  }

  void _set(WorldCity c, DateTime wall, {int? which, bool words = false}) => setState(() {
        _city = c;
        _wall = wall;
        _which = which;
        if (!words) {
          _words.clear();
          _read = null;
        }
      });

  void _typed(String s) {
    final r = readTime(s, here: _city, now: widget.now());
    setState(() => _read = s.trim().isEmpty ? null : r);
    if (r.readings.length == 1) _set(r.readings.single.place, r.readings.single.wall, words: true);
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: _wall.hour, minute: _wall.minute), initialEntryMode: TimePickerEntryMode.input);
    if (t != null) _set(_city, DateTime.utc(_wall.year, _wall.month, _wall.day, t.hour, t.minute));
  }

  Future<void> _pickDay() async {
    final d = await showDatePicker(context: context, initialDate: DateTime(_wall.year, _wall.month, _wall.day), firstDate: DateTime(_wall.year - 2), lastDate: DateTime(_wall.year + 5));
    if (d != null) _set(_city, DateTime.utc(d.year, d.month, d.day, _wall.hour, _wall.minute));
  }

  /// Another city takes over the setting, at the same moment.
  void _take(WorldCity c, DateTime instant) {
    final wall = wallAt(c, instant).wall;
    final at = instantsOf(c, wall);
    _set(c, wall, which: at.length > 1 ? at.indexOf(instant.toUtc()) : null);
  }

  @override
  Widget build(BuildContext context) {
    final at = instantsOf(_city, _wall);
    final instant = switch (at.length) { 0 => null, 1 => at.single, _ => _which == null ? null : at[_which!] };
    final today = wallAt(_city, widget.now()).wall;
    final gap = DateTime.utc(_wall.year, _wall.month, _wall.day).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
    final read = _read;
    final asking = read != null && read.readings.length > 1;
    Widget note(String s, {Key? key, Color color = C.amber}) => Padding(
          key: key,
          padding: const EdgeInsets.only(top: 8),
          child: Text(s, style: T.small.copyWith(color: color, height: 1.4)),
        );
    Widget pick(Key key, String label, VoidCallback onTap) => ActionChip(key: key, label: Text(label, style: T.small.copyWith(color: C.text)), onPressed: onTap, backgroundColor: C.surface, side: const BorderSide(color: C.borderMid));
    return SingleChildScrollView(
      key: const Key('time-converter'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Convert a time', style: T.title),
        const SizedBox(height: 10),
        TextField(
          key: const Key('convert-words'),
          controller: _words,
          style: T.body2.copyWith(color: C.text),
          autocorrect: false,
          decoration: const InputDecoration(hintText: '3pm Dubai, or 14:00 GMT Tuesday', prefixIcon: Icon(Icons.edit_rounded, size: 18), isDense: true),
          onChanged: _typed,
        ),
        if (read != null && read.problem.isNotEmpty) note(read.problem, key: const Key('convert-problem'), color: C.text2),
        if (read != null && read.readings.length == 1)
          note(['Read as ${read.readings.single.label}.', if (read.readings.single.note.isNotEmpty) read.readings.single.note].join(' '), key: const Key('convert-read'), color: C.text2),
        if (asking) ...[
          note('Which one do you mean?', key: const Key('convert-ask')),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final (i, r) in read.readings.take(8).indexed)
              pick(Key('convert-reading-$i'), r.label, () {
                _set(r.place, r.wall, words: true);
                setState(() => _read = ReadResult([r]));
              }),
          ]),
        ],
        // While a phrase is unclear no times show, so an old answer is never taken for the new one.
        if (!asking) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(Sz.rCard), border: Border.all(color: C.green.withValues(alpha: 0.5))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
                PopupMenuButton<String>(
                  key: const Key('convert-city'),
                  tooltip: 'Change the city',
                  onSelected: (id) => _set(placeOf(id), _wall),
                  itemBuilder: (_) => [for (final c in convertPlaces) PopupMenuItem(value: c.id, child: Text(c.city))],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(child: Text(_city.city, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.w600(T.body2).copyWith(color: C.text))),
                      const Icon(Icons.expand_more_rounded, size: 18, color: C.text2),
                    ]),
                  ),
                ),
                TextButton(
                  key: const Key('convert-day'),
                  onPressed: _pickDay,
                  child: Text(switch (gap) { 0 => 'Today, ', 1 => 'Tomorrow, ', -1 => 'Yesterday, ', _ => '' } + dayLine(_wall) + (_wall.year == today.year ? '' : ' ${_wall.year}')),
                ),
              ]),
              Semantics(
                button: true,
                label: '${clock12(_wall)} in ${_city.city}, tap to type a time',
                excludeSemantics: true,
                onTap: _pickTime,
                child: InkWell(
                  key: const Key('convert-time'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: _pickTime,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(clock12(_wall), style: T.headline.copyWith(fontSize: 34, fontWeight: FontWeight.w800, color: C.text, fontFeatures: const [FontFeature.tabularFigures()])),
                  ),
                ),
              ),
              Slider(
                key: const Key('convert-slider'),
                value: (_wall.hour * 4 + _wall.minute ~/ 15).toDouble(),
                max: 95,
                inactiveColor: C.borderMid,
                divisions: 95,
                semanticFormatterCallback: (v) => clock12(DateTime.utc(2000, 1, 1, v.round() ~/ 4, v.round() % 4 * 15)),
                onChanged: (v) => _set(_city, DateTime.utc(_wall.year, _wall.month, _wall.day, v.round() ~/ 4, v.round() % 4 * 15)),
              ),
            ]),
          ),
          if (at.isEmpty) note(skippedLine(_city, _wall), key: const Key('convert-skipped')),
          if (at.length > 1) ...[
            note('${clock12(_wall)} happens twice in ${_city.city} on ${dayLine(_wall)}: the clocks go back. Which one?', key: const Key('convert-twice')),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (var i = 0; i < 2; i++)
                pick(Key('convert-which-$i'), '${_which == i ? '✓ ' : ''}${i == 0 ? 'The first' : 'The second'} (${wallAt(_city, at[i]).zone})', () => setState(() => _which = i)),
            ]),
          ],
          if (instant != null) ...[
            const SizedBox(height: 10),
            for (final c in _cities)
              if (c.id != _city.id) _line(c, instant, today),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const Key('convert-copy'),
              icon: const Icon(Icons.copy_rounded, size: 17),
              label: const Text('Copy for a message'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: copyLine(instant, [_city, for (final c in _cities) if (c.id != _city.id) c])));
                if (context.mounted) toast(context, 'Copied.');
              },
            ),
          ],
        ],
      ]),
    );
  }

  Widget _line(WorldCity c, DateTime instant, DateTime today) {
    final w = wallAt(c, instant);
    final part = partOfDay(c, w.wall);
    final day = dayWord(w.wall, _wall, today);
    final shade = switch (part) {
      PartOfDay.working => C.greenBright,
      PartOfDay.night => C.text3,
      PartOfDay.evening || PartOfDay.early => C.amber,
      PartOfDay.weekend => C.text2,
    };
    return Semantics(
      button: true,
      label: '${c.city}, ${clock12(w.wall)}, ${[if (day.isNotEmpty) day, part.word].join(', ')}. Tap to set this one.',
      excludeSemantics: true,
      onTap: () => _take(c, instant),
      child: InkWell(
        key: Key('convert-row-${c.id}'),
        borderRadius: BorderRadius.circular(10),
        onTap: () => _take(c, instant),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.city, style: T.body2.copyWith(color: C.text)),
                Text([part.word, w.zone, if (day.isNotEmpty) day].join(' · '), style: T.tiny.copyWith(color: shade)),
              ]),
            ),
            const SizedBox(width: 10),
            Text(clock12(w.wall),
                key: Key('convert-time-${c.id}'),
                style: T.w600(T.body).copyWith(color: part == PartOfDay.night ? C.text3 : C.text, fontFeatures: const [FontFeature.tabularFigures()])),
          ]),
        ),
      ),
    );
  }
}

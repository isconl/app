import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../theme.dart';
import '../../util/equicycle.dart';
import '../../util/equicycle_grid.dart';
import '../../util/key_dates.dart';
import '../../util/fmt.dart' as fmt;
import '../widgets/common.dart';
import '../../services/weather.dart';

/// Calendar > Equicycle on the phone (BI26100135): a cycle as 4 rows of 7 (D01 always a Sunday), sprints I and II told apart by a faint tint, today
/// lit, the Gregorian date small in every cell; a season band; the Stillweek as its own band in a long year; sun events on their
/// day; moon and rains overlays that can be switched off; and a year view with all 13 cycles in a scrolling column. Everything
/// comes from the calendar service through [EquicycleGrids]; nothing here does calendar arithmetic.
class EquicycleGridView extends StatefulWidget {
  const EquicycleGridView({super.key, required this.byDay, required this.selected, required this.onSelect, this.grids, this.startYear, this.startPage, this.onGregorian, this.onPlanner, this.dayCard, this.remindersOn = false, this.onReminders});

  /// Events by `YYYY-MM-DD`, for the dot on a day that has any.
  final Map<String, List<Map<String, dynamic>>> byDay;
  final DateTime? selected;
  final ValueChanged<DateTime> onSelect;

  /// A grid store to read (tests pass their own); the app's shared one by default.
  final EquicycleGrids? grids;

  /// Where to open instead of today's cycle (tests, deep links).
  final int? startYear;
  final int? startPage;

  /// BI26112935: the fifth toggle switches the calendar to the Gregorian month. Null hides nothing; it does nothing.
  final VoidCallback? onGregorian;

  /// 5 Dec 2026: the view toggle cycles cycle, year, planner; the planner is drawn by the calendar, so this hands over.
  final VoidCallback? onPlanner;

  /// BI26121329: the Reminders toggle in the row (shows or hides the day's reminders under the grid).
  final bool remindersOn;
  final VoidCallback? onReminders;

  /// 5 Dec 2026: the selected day's weather and events, shown above the grid (under the cycle line), not below it.
  final Widget? dayCard;

  @override
  State<EquicycleGridView> createState() => _EquicycleGridViewState();
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _short(String iso) => '${int.parse(iso.substring(8, 10))} ${_months[int.parse(iso.substring(5, 7)) - 1]}';

/// BI26111593: one colour per kind of thing on a day, the same in the grid's dot row, the legend and the day's list.
const eqRainsBlue = Color(0xFF58A6FF);
const eqEquinoxPurple = Color(0xFFBC8CFF);
Color eqMarkColor(String kind) => switch (kind) {
      'event' => C.green,
      'event-microsoft' => C.cyan,
      'rains' => eqRainsBlue,
      'solstice' => C.amber,
      'equinox' => eqEquinoxPurple,
      'new-moon' => C.text3,
      'full-moon' => C.text,
      _ when kind.startsWith('kd:') => keyDateColor(kind.substring(3)),
      _ => C.text2,
    };

/// BI26112919: a small coloured icon per kind of thing on a day, in place of the dots.
IconData eqMarkIcon(String kind) => switch (kind) {
      'event' => Icons.event_rounded,
      'event-microsoft' => Icons.groups_rounded,
      'rains' => Icons.water_drop_rounded,
      'solstice' => Icons.wb_sunny_rounded,
      'equinox' => Icons.contrast_rounded,
      'new-moon' => Icons.brightness_3_rounded,
      'full-moon' => Icons.circle,
      'kd:birthday' => Icons.cake_rounded,
      'kd:anniversary' => Icons.favorite_rounded,
      'kd:deadline' => Icons.flag_rounded,
      _ when kind.startsWith('kd:') => Icons.star_rounded,
      _ => Icons.circle,
    };

/// Sprint I and II (the data says A and B). BI26112935 (Sconl, 29 Nov 2026): no marker column at the side any more; the
/// grid is split in two, each half under a very faint tint of its colour, a hairline between them.
const eqSprintA = Color(0xFF3FB950);
const eqSprintB = Color(0xFF58A6FF);

/// The name a sprint is shown by: I for the first, II for the second, whatever the data spells it as.
String eqSprintName(Object? s) => switch ('$s'.trim().toUpperCase()) {
      'A' || '1' || 'I' => 'I',
      'B' || '2' || 'II' => 'II',
      final x => x,
    };

/// BI26112935: one round icon toggle, the five of them in one row above the grid.
class EqIconToggle extends StatelessWidget {
  const EqIconToggle({super.key, required this.icon, required this.tip, required this.on, required this.onTap});
  final IconData icon;
  final String tip;
  final bool on;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tip,
        child: Semantics(
          button: true,
          toggled: on,
          label: tip,
          child: InkResponse(
            onTap: onTap,
            radius: 22,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: on ? NavTint.bg : Colors.transparent,
                border: Border.all(color: on ? NavTint.border : Colors.transparent),
              ),
              child: Icon(icon, size: 18, color: on ? NavTint.fg : C.text3),
            ),
          ),
        ),
      );
}

class _EquicycleGridViewState extends State<EquicycleGridView> {
  int? _year;
  int _page = 1;
  bool _yearView = false;
  bool _moon = true;
  // BI26112935: one weather switch (the forecast on each day and the rains), in place of the rains alone.
  bool _weather = true;

  EquicycleGrids get _store => widget.grids ?? EquicycleGrids.instance;

  @override
  void initState() {
    super.initState();
    _store.addListener(_changed);
    WeatherService.instance.addListener(_changed);
  }

  @override
  void dispose() {
    _store.removeListener(_changed);
    WeatherService.instance.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _initPosition() {
    if (_year != null) return;
    if (widget.startYear != null) {
      _year = widget.startYear;
      _page = widget.startPage ?? 1;
      return;
    }
    final pos = EquicycleYears.instance.positionFor(DateTime.now());
    _year = pos?.year ?? DateTime.now().year;
    _page = pos == null ? 1 : (pos.stillweek ? 14 : pos.cycle);
  }

  void _step(int delta) {
    final next = eqPageStep(_year!, _page, delta, (y) => _store.gridFor(y)?.pages ?? 0);
    setState(() {
      _year = next.year;
      _page = next.page;
    });
  }

  @override
  Widget build(BuildContext context) {
    _initPosition();
    final services = AppScope.of(context);
    final grid = _store.gridFor(_year!);
    // Ask for the year (once; the store ignores a repeat while one is in flight). A year already shown is refreshed too.
    WidgetsBinding.instance.addPostFrameCallback((_) => _store.ensure(services.api, services.db, _year!));
    if (grid == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: _store.failed(_year!)
              ? Text('The calendar service did not answer, and there is no saved copy of this year yet.', style: T.small, textAlign: TextAlign.center)
              : const MiniSpinner(),
        ),
      );
    }
    final page = _page.clamp(1, grid.pages);
    final todayKey = fmt.isoDate(DateTime.now());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _controls(grid, page),
        if (widget.dayCard != null) ...[const SizedBox(height: 6), widget.dayCard!],
        const SizedBox(height: 8),
        if (_yearView)
          for (var p = 1; p <= grid.pages; p++) _block(grid, p, todayKey, small: true)
        else ...[
          _weekdays(),
          _block(grid, page, todayKey),
        ],
        // 5 Dec 2026 (Sconl): the key sits under the grid, and the sprints need none (they are named in the grid).
        _legend(),
      ],
    );
  }

  /// BI26101810: the Cycle, Year, Moon and Rains chips are selected in the nav's subtle green (NavTint), not the
  /// stronger chip green, so the strip matches the bottom navigation.
  Widget _controls(EqGrid grid, int page) {
    final base = Theme.of(context);
    return Theme(
      data: base.copyWith(
        chipTheme: base.chipTheme.copyWith(
          selectedColor: NavTint.bg,
          checkmarkColor: NavTint.fg,
          labelStyle: base.chipTheme.labelStyle,
          side: WidgetStateBorderSide.resolveWith(
              (states) => BorderSide(color: states.contains(WidgetState.selected) ? NavTint.border : C.border)),
        ),
      ),
      child: _controlsWrap(grid, page),
    );
  }

  Widget _controlsWrap(EqGrid grid, int page) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        if (!_yearView) ...[
          IconButton(key: const Key('eq-prev'), visualDensity: VisualDensity.compact, icon: const Icon(Icons.chevron_left_rounded), onPressed: () => _step(-1)),
          Flexible(
            child: Text('${grid.year} · ${page == 14 ? 'Stillweek' : 'C${page.toString().padLeft(2, '0')}'} of ${grid.yearLabel}',
                key: const Key('eq-where'), maxLines: 1, overflow: TextOverflow.ellipsis, style: T.w600(T.small)),
          ),
          IconButton(key: const Key('eq-next'), visualDensity: VisualDensity.compact, icon: const Icon(Icons.chevron_right_rounded), onPressed: () => _step(1)),
        ] else
          Flexible(
            child: Text('Year ${grid.yearLabel}: ${_short(grid.start)} ${grid.start.substring(0, 4)} to ${_short(grid.end)} ${grid.end.substring(0, 4)}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: T.w600(T.small)),
          ),
        const Spacer(),
        TextButton(key: const Key('eq-today'), onPressed: () => setState(() => _year = null), child: const Text('Today')),
      ]),
      // BI26112935 (Sconl, 29 Nov 2026): the toggles are five minimal icons in one row: cycle, year, moon, weather, and
      // the switch to the Gregorian month (it used to be a pill beside the cycle word, which needs the room).
      Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        // 5 Dec 2026 (Sconl): one button toggles the view, cycle, then year, then the planner, then back.
        EqIconToggle(
          key: const Key('eq-view'),
          icon: _yearView ? Icons.calendar_view_month_rounded : Icons.view_week_rounded,
          tip: _yearView ? 'Year view, tap for the planner' : 'Cycle view, tap for the year',
          on: true,
          onTap: () {
            if (!_yearView) {
              setState(() => _yearView = true);
            } else if (widget.onPlanner != null) {
              setState(() => _yearView = false);
              widget.onPlanner!();
            } else {
              setState(() => _yearView = false);
            }
          },
        ),
        EqIconToggle(key: const Key('eq-moon'), icon: Icons.nightlight_round, tip: 'Moon', on: _moon, onTap: () => setState(() => _moon = !_moon)),
        EqIconToggle(
          key: const Key('eq-weather'),
          icon: Icons.wb_cloudy_rounded,
          tip: grid.rainsLocation.isEmpty ? 'Weather' : 'Weather and the rains (${grid.rainsLocation})',
          on: _weather,
          onTap: () => setState(() => _weather = !_weather),
        ),
        if (widget.onReminders != null)
          EqIconToggle(key: const Key('eq-reminders'), icon: Icons.task_alt_rounded, tip: 'Reminders', on: widget.remindersOn, onTap: widget.onReminders),
        EqIconToggle(key: const Key('eq-to-gregorian'), icon: Icons.swap_horiz_rounded, tip: 'Gregorian month', on: false, onTap: widget.onGregorian),
      ]),
    ]);
  }

  Widget _legend() {
    Widget item(Widget leading, String label) => Row(mainAxisSize: MainAxisSize.min, children: [leading, const SizedBox(width: 4), Text(label, style: T.tiny.copyWith(color: C.text3))]);
    Widget dot(String kind) => Icon(eqMarkIcon(kind), size: 11, color: eqMarkColor(kind));
    return Padding(padding: const EdgeInsets.only(top: 2), child: Wrap(key: const Key('eq-legend'), spacing: 12, runSpacing: 4, children: [
      item(dot('event'), 'event'),
      item(const Icon(Icons.wb_cloudy_rounded, size: 11, color: Color(0xFFE3B341)), 'weather'),
      if (_weather) item(dot('rains'), 'rains'),
      item(dot('solstice'), 'solstice'),
      item(dot('equinox'), 'equinox'),
      if (_moon) ...[item(dot('new-moon'), 'new moon'), item(dot('full-moon'), 'full moon')],
    ]));
  }

  Widget _weekdays() => Row(spacing: 3, children: [
        for (final d in const ['S', 'M', 'T', 'W', 'T', 'F', 'S']) Expanded(child: Center(child: Text(d, style: T.monoSmall.copyWith(color: C.text3)))),
      ]);

  Color _seasonTint(String season) => switch (season) {
        '1' => C.greenBg,
        // BI26101810: no yellow in the strip; the second season wears the nav's subtle green like the first.
        '2' => NavTint.bg,
        '3' => const Color(0x22BC8CFF),
        '4' => const Color(0x2258A6FF),
        _ => C.surface,
      };

  Widget _block(EqGrid grid, int page, String todayKey, {bool small = false}) {
    final stillweek = page == 14;
    final cycle = stillweek ? null : grid.cycles[page - 1];
    final days = stillweek ? grid.stillweek! : cycle!.days;
    final season = cycle?.season ?? 'sw';
    final title = stillweek ? 'Stillweek' : 'C${cycle!.cycle.toString().padLeft(2, '0')}';
    final rows = <Widget>[];
    String? lastSprint;
    for (var w = 0; w * 7 < days.length; w++) {
      final week = days.skip(w * 7).take(7).toList();
      final sprint = week.first.sprint;
      final starts = sprint != lastSprint && (sprint == 'A' || sprint == 'B');
      lastSprint = sprint;
      // 5 Dec 2026 (Sconl): each sprint named in small plain text at its top left, no tint, no colour.
      // BI26121211 (Sconl, 12 Dec 2026): a little more room between sprint I and sprint II.
      if (starts && rows.isNotEmpty) rows.add(SizedBox(key: Key('eq-sprint-gap-${week.first.date}'), height: small ? 4 : 10));
      if (starts && !small) {
        rows.add(Padding(
          key: Key('eq-sprint-label-${week.first.date}'),
          padding: const EdgeInsets.fromLTRB(4, 3, 0, 1),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text('sprint ${eqSprintName(sprint).toLowerCase()}', style: T.tiny.copyWith(fontSize: 9.5, color: C.text3, letterSpacing: 0.4)),
          ),
        ));
      }
      rows.add(Container(
        key: Key('eq-sprint-${week.first.date}'),
        child: IntrinsicHeight(
          child: Row(spacing: 3, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final c in week) Expanded(child: _cell(c, grid, todayKey, small)),
          ]),
        ),
      ));
    }
    return Container(
      key: Key(stillweek ? 'eq-band-sw' : 'eq-band-c${cycle!.cycle}'),
      margin: const EdgeInsets.only(bottom: 10),
      // BI26122577 (Sconl, 25 Dec 2026): no edge around the grid; its line, padding and outer gaps go to the days.
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // BI26112916 (Sconl, 29 Nov 2026): the cycle view is the date grid alone; the title row (C06 · theme · season)
        // only labels each block in the year view, where there are thirteen of them.
        if (small)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(color: _seasonTint(season), borderRadius: BorderRadius.circular(5)),
            child: Text(title, style: T.w600(T.tiny)),
          ),
        Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Column(children: rows)),
      ]),
    );
  }

  Widget _cell(EqCell c, EqGrid grid, String todayKey, bool small) {
    final isToday = c.date == todayKey;
    final isSel = widget.selected != null && fmt.isoDate(widget.selected!) == c.date;
    final items = widget.byDay[c.date] ?? const [];
    final past = c.date.compareTo(todayKey) < 0;
    final date = DateTime.parse(c.date);
    final weather = _weather ? WeatherService.instance.dayOf(c.date) : null;
    final dots = <String>{
      if (items.any((e) => fmt.s(e['source']) != 'microsoft' && fmt.s(e['source']) != 'keydate')) 'event',
      // BI26111595: a key date wears its kind's colour (birthday violet, deadline amber, ...).
      for (final e in items.where((e) => fmt.s(e['source']) == 'keydate')) 'kd:${fmt.s(e['kind'])}',
      if (items.any((e) => fmt.s(e['source']) == 'microsoft')) 'event-microsoft',
      for (final m in grid.marksFor(c.date, rains: _weather, moon: _moon)) m.kind,
    };
    return GestureDetector(
      key: Key('eq-cell-${c.date}'),
      onTap: () => widget.onSelect(date),
      child: Container(
        height: small ? 36 : 56,
        margin: const EdgeInsets.symmetric(vertical: 1.5),
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
        decoration: BoxDecoration(
          color: isSel || isToday ? C.greenBg : C.surface,
          // A radius needs a uniform border, so the rains are a bar inside the cell, not a thicker bottom edge.
          border: Border.all(color: isToday || isSel ? C.green : C.border),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Opacity(
          opacity: past && !isToday ? 0.62 : 1,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(c.day.toString().padLeft(2, '0'), maxLines: 1, softWrap: false, overflow: TextOverflow.clip, style: T.w600(small ? T.tiny : T.small).copyWith(color: isToday ? C.greenBright : C.text2)),
            Text(small ? '${date.day}' : '${date.day} ${_months[date.month - 1]}', maxLines: 1, softWrap: false, overflow: TextOverflow.clip, style: T.monoSmall.copyWith(color: C.text3, fontSize: small ? 7 : 8)),
            // BI26112919: small coloured icons under the date, one per kind of thing on the day (events, key dates, the
            // weather, the rains, a solstice or equinox, the moon). Tapping the day lists each with the day's events.
            SizedBox(
              key: Key('eq-dots-${c.date}'),
              height: small ? 6 : 11,
              // BI26122362 (Sconl, 23 Dec 2026): the icons never leave the cell. As many as fit the cell's width show,
              // then a "+", and the row is clipped as a last guard at any screen width.
              child: ClipRect(
                child: LayoutBuilder(builder: (context, box) {
                  final kinds = [if (!small && weather != null) '__weather', ...dots];
                  final step = small ? 5.5 : 11.0;
                  var fit = (box.maxWidth / step).floor();
                  if (fit < kinds.length) fit = (fit - 1).clamp(0, kinds.length);
                  final shown = kinds.take(fit).toList();
                  return Row(mainAxisSize: MainAxisSize.min, children: [
                    for (final k in shown)
                      Padding(
                        padding: const EdgeInsets.only(right: 1.5),
                        child: small
                            ? StatusDot(eqMarkColor(k), size: 4)
                            : k == '__weather'
                                ? Icon(weatherLook(weather!.code).icon, size: 9.5, color: weatherLook(weather.code).color)
                                : Icon(eqMarkIcon(k), size: 9.5, color: eqMarkColor(k)),
                      ),
                    if (shown.length < kinds.length && !small)
                      Text('+', style: T.tiny.copyWith(fontSize: 8, color: C.text3)),
                  ]);
                }),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

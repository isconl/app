/// BI26112930: iSignal's Overview, in the shared dashboard layout.
///
/// The one metric that matters on a calendar is what today holds, so the square shows today's events with where the
/// day sits in the cycle beneath. Beside it: the next seven days and how many of them are free. The strip: the time
/// block on now, the weather now at your place, and today's rain chance. Then the next 30 days, day by day, with the
/// busiest day and the free days after it; the week's weather; the hours iSignal is opened; and the agenda.
library;

import 'package:flutter/material.dart';

import '../widgets/reminders_card.dart';
import '../widgets/key_dates_strip.dart';
import '../widgets/world_clock.dart';

import '../../services/cycle_word.dart';
import '../../services/weather.dart';
import '../../theme.dart';
import '../../util/day_blocks.dart';
import '../../util/equicycle.dart';
import '../../util/fmt.dart' as fmt;
import '../widgets/dashboard/space_dashboard.dart';
import '../widgets/dashboard/space_overview.dart' show AnalyticsBuilder, SpaceUsage;

/// The numbers, worked out from the events by day and the blocks. Pure, so it is tested.
class SignalNumbers {
  SignalNumbers(Map<String, List<Map<String, dynamic>>> byDay, List<Map<String, dynamic>> blocks, DateTime now)
      : today = byDay[fmt.isoDate(now)] ?? const [],
        next30 = [for (var i = 0; i < 30; i++) (byDay[fmt.isoDate(DateTime(now.year, now.month, now.day + i))] ?? const []).length.toDouble()],
        block = _blockAt(blocks, now),
        nextBlock = _blockAt(blocks, now, next: true);

  final List<Map<String, dynamic>> today;
  final List<double> next30;
  final Map<String, dynamic>? block, nextBlock;

  int get week => next30.take(7).fold(0.0, (a, b) => a + b).round();
  int get freeThisWeek => next30.take(7).where((v) => v == 0).length;
  int get month => next30.fold(0.0, (a, b) => a + b).round();
  int get busiestOffset {
    var at = 0;
    for (var i = 1; i < next30.length; i++) {
      if (next30[i] > next30[at]) at = i;
    }
    return at;
  }

  int get freeDays30 => next30.where((v) => v == 0).length;

  /// BI26121602: the busiest of the next seven days (0 is today) and its event count.
  int get busiestWeekOffset {
    var at = 0;
    for (var i = 1; i < next30.length && i < 7; i++) {
      if (next30[i] > next30[at]) at = i;
    }
    return at;
  }

  int get busiestWeekCount => next30.isEmpty ? 0 : next30[busiestWeekOffset].round();

  /// The next timed event today that has not started, or null.
  Map<String, dynamic>? nextToday(DateTime now) {
    final hm = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final timed = [for (final e in today) if (fmt.s(e['time']).isNotEmpty && fmt.s(e['time']).compareTo(hm) >= 0) e]
      ..sort((a, b) => fmt.s(a['time']).compareTo(fmt.s(b['time'])));
    return timed.isEmpty ? null : timed.first;
  }

  static Map<String, dynamic>? _blockAt(List<Map<String, dynamic>> blocks, DateTime now, {bool next = false}) {
    final m = now.hour * 60 + now.minute;
    bool inside(int s, int e) => s <= e ? (m >= s && m < e) : (m >= s || m < e);
    final list = blocks.isEmpty ? kDefaultDayBlocks : blocks;
    for (var i = 0; i < list.length; i++) {
      final b = list[i];
      final s = fmt.i(b['start'], fmt.i(b['START'])), e = fmt.i(b['end'], fmt.i(b['END']));
      if (inside(s, e)) return next ? list[(i + 1) % list.length] : b;
    }
    return null;
  }

  static String clock(int m) => '${(m ~/ 60 % 24).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
  static String blockName(Map<String, dynamic>? b) => b == null ? '-' : fmt.s(b['name'] ?? b['NAME']);
  static int blockStart(Map<String, dynamic>? b) => b == null ? 0 : fmt.i(b['start'], fmt.i(b['START']));
  static int blockEnd(Map<String, dynamic>? b) => b == null ? 0 : fmt.i(b['end'], fmt.i(b['END']));
}

class ISignalDashboard extends StatelessWidget {
  const ISignalDashboard({super.key, required this.byDay, required this.blocks, required this.agenda, this.onOpenTab});
  final Map<String, List<Map<String, dynamic>>> byDay;
  final List<Map<String, dynamic>> blocks;
  final Widget agenda;
  final void Function(String tab)? onOpenTab;

  Widget _events(List<Map<String, dynamic>> list) => list.isEmpty
      ? Text('Nothing on.', style: T.small.copyWith(color: C.text3))
      : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final e in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                SizedBox(width: 52, child: Text(fmt.s(e['time']).isEmpty ? 'all day' : fmt.s(e['time']), style: T.monoSmall)),
                Expanded(child: Text(fmt.s(e['title']), style: T.body2)),
              ]),
            ),
        ]);

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final n = SignalNumbers(byDay, blocks, now);
    final pos = EquicycleYears.instance.positionFor(now);
    final word = CycleWordService.instance.value?.word;
    final next = n.nextToday(now);
    return ListenableBuilder(
      listenable: Listenable.merge([WeatherService.instance, CycleWordService.instance]),
      builder: (context, _) {
        final w = WeatherService.instance;
        final todayW = w.dayOf(fmt.isoDate(now));
        final week = [for (var i = 0; i < 7; i++) w.dayOf(fmt.isoDate(DateTime(now.year, now.month, now.day + i)))];
        return AnalyticsBuilder(
          days: 30,
          builder: (context, a) {
            final u = SpaceUsage('calendar', a);
            final peak = dashPeakHour(u.hours);
            final busiest = DateTime(now.year, now.month, now.day + n.busiestOffset);
            return SpaceDashboard(
              layout: DashLayout.mirror,
              key: const Key('isignal-dashboard'),
              // BI26120503: the world clock, three working markets side by side, near the top.
              // BI26121211: the key dates get the same entry strip, right under it.
              // BI26121322: today's reminders under them, chips to check off, never time blocks.
              // BI26121329 (Sconl, 13 Dec 2026): the key dates sit just above the weather strip.
              top: const Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                WorldClockStrip(),
                SizedBox(height: 8),
                RemindersCard(),
              ]),
              beforeTri: const KeyDatesStrip(),
              hero: DashHero(
                main: DashStat(
                  label: 'Today',
                  value: n.today.length.toDouble(),
                  format: (v) => '${v.round()} event${v.round() == 1 ? '' : 's'}',
                  icon: Icons.today_rounded,
                  sub: next == null ? (n.today.isEmpty ? 'a clear day' : 'nothing more timed today') : 'next ${fmt.s(next['time'])} ${fmt.s(next['title'])}',
                  detail: (_) => _events(n.today),
                ),
                second: pos == null || pos.stillweek
                    ? null
                    : DashStat(
                        label: 'of cycle ${pos.cycle}${word == null ? '' : ' · $word'}',
                        value: pos.day.toDouble(),
                        format: (v) => 'Day ${v.round()}',
                        icon: Icons.blur_circular_rounded,
                        color: C.amber,
                        sub: 'sprint ${pos.sprint}, day ${pos.sprintDay}',
                        onTap: onOpenTab == null ? null : () => onOpenTab!('Compass'),
                      ),
              ),
              side: [
                DashStat(
                  label: 'Next 7 days',
                  value: n.week.toDouble(),
                  icon: Icons.date_range_rounded,
                  color: const Color(0xFF58A6FF),
                  sub: '${n.month} in the next 30',
                  onTap: onOpenTab == null ? null : () => onOpenTab!('Equicycle'),
                ),
                // BI26121602 (Sconl, 16 Dec 2026): the busiest day this week, named, with its event count, in place of the
                // free days card.
                DashStat(
                  label: n.busiestWeekCount == 0 ? 'Busiest day' : 'Busiest: ${busiestDayName(now, n.busiestWeekOffset)}',
                  value: n.busiestWeekCount.toDouble(),
                  format: (v) => n.busiestWeekCount == 0 ? '-' : '${v.round()} ${v.round() == 1 ? 'event' : 'events'}',
                  icon: Icons.local_fire_department_rounded,
                  color: C.amber,
                  sub: n.busiestWeekCount == 0 ? 'a clear week' : 'busiest of the next 7 days',
                  onTap: onOpenTab == null ? null : () => onOpenTab!('Equicycle'),
                ),
              ],
              // BI26121211 (Sconl, 12 Dec 2026): all three tiles are weather, with icons and colour by value.
              tri: [
                DashStat(
                  label: w.now == null ? 'weather not fetched' : '${weatherLook(w.now!.code).label}, ${w.place.name}',
                  value: w.now?.temp ?? 0,
                  format: (v) => w.now == null ? '-' : '${v.round()}°',
                  icon: w.now == null ? Icons.cloud_off_rounded : weatherLook(w.now!.code).icon,
                  color: w.now == null ? C.text3 : weatherLook(w.now!.code).color,
                ),
                DashStat(
                  label: 'rain chance today',
                  value: (todayW?.rainChance ?? 0).toDouble(),
                  format: (v) => todayW == null ? '-' : '${v.round()}%',
                  icon: Icons.water_drop_rounded,
                  color: rainTone(todayW?.rainChance),
                ),
                DashStat(
                  label: w.now == null ? 'wind' : 'wind, feels ${w.now!.feels.round()}°',
                  value: w.now?.wind ?? 0,
                  format: (v) => w.now == null ? '-' : '${v.round()} km/h',
                  icon: Icons.air_rounded,
                  color: windTone(w.now?.wind),
                ),
              ],
              blocks: [
                DashBlock(
                  title: 'The week ahead',
                  caption: w.fetchedAt == null ? 'Forecast for ${w.place.name}, from the last copy kept.' : 'Forecast for ${w.place.name}.',
                  accent: C.amber,
                  child: Row(children: [
                    for (var i = 0; i < 7; i++)
                      Expanded(
                        child: Column(children: [
                          Text(['M', 'T', 'W', 'T', 'F', 'S', 'S'][DateTime(now.year, now.month, now.day + i).weekday - 1],
                              style: T.tiny.copyWith(color: i == 0 ? C.amber : C.text3)),
                          const SizedBox(height: 4),
                          Icon(week[i] == null ? Icons.remove_rounded : weatherLook(week[i]!.code).icon,
                              size: 18, color: week[i] == null ? C.text3 : weatherLook(week[i]!.code).color),
                          const SizedBox(height: 4),
                          Text(week[i] == null ? '' : '${week[i]!.max.round()}°', style: T.tiny.copyWith(color: C.text2)),
                          Text(week[i] == null ? '' : '${week[i]!.rainChance}%', style: T.tiny.copyWith(color: const Color(0xFF58A6FF), fontSize: 9)),
                        ]),
                      ),
                  ]),
                  pair: [
                    DashStat(
                      label: 'High today',
                      value: todayW?.max ?? 0,
                      format: (v) => todayW == null ? '-' : '${v.round()}°',
                      sub: todayW == null ? null : 'low ${todayW.min.round()}°',
                      icon: Icons.thermostat_rounded,
                      color: C.amber,
                    ),
                    DashStat(
                      label: 'Feels like',
                      value: w.now?.feels ?? 0,
                      format: (v) => w.now == null ? '-' : '${v.round()}°',
                      sub: w.now == null ? null : 'wind ${w.now!.wind.round()} km/h',
                      icon: Icons.air_rounded,
                      color: C.cyan,
                    ),
                  ],
                ),
                DashBlock(title: 'Agenda', caption: 'The next two weeks.', accent: C.text3, child: agenda),
                DashBlock(
                  title: 'Next 30 days',
                  caption: 'Events per day from today; the busiest is ${fmt.weekdayDate(busiest)}.',
                  accent: const Color(0xFF58A6FF),
                  child: _Forward(values: n.next30),
                  onTap: onOpenTab == null ? null : () => onOpenTab!('Equicycle'),
                  pair: [
                    DashStat(
                      label: 'Busiest day',
                      value: n.next30.isEmpty ? 0 : n.next30[n.busiestOffset],
                      format: (v) => '${v.round()} events',
                      sub: fmt.weekdayDate(busiest),
                      icon: Icons.local_fire_department_rounded,
                      color: C.amber,
                      detail: (_) => _events(byDay[fmt.isoDate(busiest)] ?? const []),
                    ),
                    DashStat(
                      label: 'Next block',
                      value: SignalNumbers.blockStart(n.nextBlock).toDouble(),
                      format: (v) => SignalNumbers.clock(v.round()),
                      sub: SignalNumbers.blockName(n.nextBlock),
                      icon: Icons.view_timeline_rounded,
                      color: Color(kAxisToneHex[fmt.s(n.nextBlock?['axis'])] ?? 0xFF7C828D),
                      onTap: onOpenTab == null ? null : () => onOpenTab!('Planner'),
                    ),
                  ],
                ),
                DashBlock(
                  title: 'How you use iSignal',
                  caption: peak == null ? 'Visits and time, last 30 days.' : 'Last 30 days. Opened most around $peak:00.',
                  accent: C.greenBright,
                  child: DashBars(values: u.monthSecs, format: dashSecs),
                  pair: [
                    DashStat(label: 'Time this week', value: u.weekSecs.toDouble(), format: dashSecs, icon: Icons.timer_outlined,
                        delta: dashChange(u.weekSecs, u.prevWeekSecs)),
                    DashStat(label: 'Day streak', value: u.streak.toDouble(), format: (v) => '${v.round()} d', icon: Icons.local_fire_department_rounded, color: C.amber,
                        sub: '${a.last(30).count('act:calendar')} changes in 30 days'),
                  ],
                ),
              ],
            );
          },
        );
      },
    );
  }
}

/// BI26121211: rain chance tone, from dry grey to deep blue.
Color rainTone(int? pct) {
  if (pct == null) return C.text3;
  if (pct >= 70) return const Color(0xFF1F6FEB);
  if (pct >= 40) return const Color(0xFF58A6FF);
  if (pct >= 15) return const Color(0xFF9CC9FF);
  return C.text2;
}

/// BI26121211: wind tone, calm green to strong amber and red.
Color windTone(double? kmh) {
  if (kmh == null) return C.text3;
  if (kmh >= 40) return const Color(0xFFF85149);
  if (kmh >= 20) return C.amber;
  return C.greenBright;
}

/// Bars reading forward from today (today first, in amber).
class _Forward extends StatelessWidget {
  const _Forward({required this.values});
  final List<double> values;

  @override
  Widget build(BuildContext context) => Transform.flip(flipX: true, child: DashBars(values: values.reversed.toList(), color: const Color(0xFF58A6FF)));
}

/// "Today", "Tomorrow" or the weekday name for [offset] days after [now]. Pure, so it is tested.
String busiestDayName(DateTime now, int offset) {
  if (offset == 0) return 'Today';
  if (offset == 1) return 'Tomorrow';
  final d = DateTime(now.year, now.month, now.day).add(Duration(days: offset));
  return const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][d.weekday - 1];
}

/// BI26112929: what to notify and when, worked out without a clock or a plugin so it is tested on its own.
library;

import 'weather.dart';

/// One notification to schedule.
class PlannedNotice {
  const PlannedNotice({required this.at, required this.title, required this.body});
  final DateTime at;
  final String title;
  final String body;
}

String _hm(int minuteOfDay) {
  final m = minuteOfDay % 1440;
  return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
}

int _num(Object? v, [int fallback = 0]) => v is num ? v.toInt() : (int.tryParse('$v') ?? fallback);

/// The block starts in the next [horizon], each [leadMin] minutes early. [blocks] are the `/api/blocks` rows
/// (start and end in minutes of the day; a block may run past midnight). At most [cap] come back, soonest first.
List<PlannedNotice> planBlockNotices(
  List<Map<String, dynamic>> blocks,
  DateTime now, {
  int leadMin = 5,
  Duration horizon = const Duration(hours: 36),
  int cap = 32,
}) {
  final out = <PlannedNotice>[];
  final midnight = DateTime(now.year, now.month, now.day);
  for (var day = 0; day < 3; day++) {
    for (final b in blocks) {
      final start = _num(b['start'] ?? b['START'], -1);
      final end = _num(b['end'] ?? b['END'], start);
      if (start < 0) continue;
      final name = '${b['name'] ?? b['NAME'] ?? 'Block'}';
      final third = '${b['third'] ?? b['THIRD'] ?? ''}';
      final begins = midnight.add(Duration(days: day, minutes: start));
      final at = begins.subtract(Duration(minutes: leadMin));
      if (!at.isAfter(now) || at.isAfter(now.add(horizon))) continue;
      final len = (end - start) % 1440;
      out.add(PlannedNotice(
        at: at,
        title: leadMin == 0 ? '$name starts now' : '$name in $leadMin min',
        body: [
          '${_hm(start)} to ${_hm(end)}',
          if (len > 0) len >= 60 ? '${len ~/ 60} h${len % 60 == 0 ? '' : ' ${len % 60} min'}' : '$len min',
          if (third.isNotEmpty) third,
        ].join(' · '),
      ));
    }
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out.take(cap).toList();
}

/// The morning forecast: the next [minuteOfDay] that is still ahead, for that day's forecast. Null when the
/// forecast has no row for that day.
PlannedNotice? planMorningWeather(Map<String, WeatherDay> days, DateTime now, int minuteOfDay, String placeName) {
  var at = DateTime(now.year, now.month, now.day).add(Duration(minutes: minuteOfDay));
  if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
  final key = '${at.year.toString().padLeft(4, '0')}-${at.month.toString().padLeft(2, '0')}-${at.day.toString().padLeft(2, '0')}';
  final d = days[key];
  if (d == null) return null;
  final look = weatherLook(d.code);
  return PlannedNotice(
    at: at,
    title: '${look.label}, ${d.max.round()}° / ${d.min.round()}°',
    body: [
      placeName,
      d.rainChance >= 30 ? '${d.rainChance}% chance of rain, take an umbrella' : '${d.rainChance}% chance of rain',
    ].join(' · '),
  );
}

/// Rain is coming when an hour in the next two (from [now]) reaches [threshold] percent. Returns that hour and a
/// sentence, or null. The caller keeps the last alert time so this fires at most once in three hours.
({DateTime hour, String text})? rainComing(List<WeatherHour> hours, DateTime now, {int threshold = 60}) {
  for (final h in hours) {
    if (h.at.isBefore(now.subtract(const Duration(minutes: 59)))) continue;
    if (h.at.isAfter(now.add(const Duration(hours: 2)))) break;
    if (h.rainChance >= threshold) {
      final mins = h.at.difference(now).inMinutes;
      final when = mins <= 0 ? 'this hour' : 'around ${_hm(h.at.hour * 60 + h.at.minute)}';
      return (hour: h.at, text: '${h.rainChance}% chance of ${h.code >= 51 ? weatherLook(h.code).label.toLowerCase() : 'rain'} $when.');
    }
  }
  return null;
}

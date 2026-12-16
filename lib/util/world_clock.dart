/// BI26120101 (Sconl, 1 Dec 2026): the world clock's cities, in his order, and the arithmetic behind each card.
///
/// Order: the three markets WABBA is working (UAE, Romania, Bulgaria), then South Africa, Estonia, the other seven of
/// the ten markets, then France. Times come from the IANA database through the `timezone` package, so daylight saving
/// is right on every date and nothing needs the network. IANA no longer carries invented abbreviations (Dubai is "+04"
/// there), so each city names its own standard and summer abbreviation here.
library;

import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class WorldCity {
  const WorldCity({
    required this.id,
    required this.city,
    required this.country,
    required this.zone,
    required this.std,
    required this.summer,
    required this.about,
    required this.group,
  });

  final String id;
  final String city;
  final String country;

  /// IANA zone name, e.g. Europe/Bucharest.
  final String zone;

  /// Abbreviation in standard time and in summer time (the same when the zone keeps no summer time).
  final String std;
  final String summer;

  /// One line on why this place is on the clock.
  final String about;

  /// 'main' for the three working markets, 'next' for South Africa and Estonia, 'markets' for the rest of the ten,
  /// 'europe' for France.
  final String group;
}

/// Sconl's own clock, the one every difference is measured from.
const homeCity = WorldCity(
  id: 'nairobi',
  city: 'Nairobi',
  country: 'Kenya',
  zone: 'Africa/Nairobi',
  std: 'EAT',
  summer: 'EAT',
  about: 'Home: where the team is found and the day starts.',
  group: 'home',
);

const worldCities = <WorldCity>[
  WorldCity(
    id: 'dubai', city: 'Dubai', country: 'United Arab Emirates', zone: 'Asia/Dubai', std: 'GST', summer: 'GST',
    about: 'First market: the Gulf hub, scored highest of the ten (25).', group: 'main'),
  WorldCity(
    id: 'bucharest', city: 'Bucharest', country: 'Romania', zone: 'Europe/Bucharest', std: 'EET', summer: 'EEST',
    about: 'First market: EU member, second of the ten (21).', group: 'main'),
  WorldCity(
    id: 'sofia', city: 'Sofia', country: 'Bulgaria', zone: 'Europe/Sofia', std: 'EET', summer: 'EEST',
    about: 'First market: EU member, third of the ten (20).', group: 'main'),
  WorldCity(
    id: 'johannesburg', city: 'Johannesburg', country: 'South Africa', zone: 'Africa/Johannesburg', std: 'SAST',
    summer: 'SAST', about: 'Africa\'s deepest business market; no summer time.', group: 'next'),
  WorldCity(
    id: 'tallinn', city: 'Tallinn', country: 'Estonia', zone: 'Europe/Tallinn', std: 'EET', summer: 'EEST',
    about: 'Where the network company is registered and the founders sit.', group: 'next'),
  WorldCity(
    id: 'istanbul', city: 'Istanbul', country: 'Türkiye', zone: 'Europe/Istanbul', std: 'TRT', summer: 'TRT',
    about: 'One of the ten markets (18); a bridge between Europe and the Gulf.', group: 'markets'),
  WorldCity(
    id: 'athens', city: 'Athens', country: 'Greece', zone: 'Europe/Athens', std: 'EET', summer: 'EEST',
    about: 'One of the ten markets; EU member.', group: 'markets'),
  WorldCity(
    id: 'cairo', city: 'Cairo', country: 'Egypt', zone: 'Africa/Cairo', std: 'EET', summer: 'EEST',
    about: 'One of the ten markets; summer time again since 2023.', group: 'markets'),
  WorldCity(
    id: 'budapest', city: 'Budapest', country: 'Hungary', zone: 'Europe/Budapest', std: 'CET', summer: 'CEST',
    about: 'One of the ten markets; EU member.', group: 'markets'),
  WorldCity(
    id: 'kuwait', city: 'Kuwait City', country: 'Kuwait', zone: 'Asia/Kuwait', std: 'AST', summer: 'AST',
    about: 'One of the ten markets; Gulf, no summer time.', group: 'markets'),
  WorldCity(
    id: 'doha', city: 'Doha', country: 'Qatar', zone: 'Asia/Qatar', std: 'AST', summer: 'AST',
    about: 'One of the ten markets; Gulf, no summer time.', group: 'markets'),
  WorldCity(
    id: 'riyadh', city: 'Riyadh', country: 'Saudi Arabia', zone: 'Asia/Riyadh', std: 'AST', summer: 'AST',
    about: 'One of the ten markets; the Gulf\'s largest economy.', group: 'markets'),
  WorldCity(
    id: 'paris', city: 'Paris', country: 'France', zone: 'Europe/Paris', std: 'CET', summer: 'CEST',
    about: 'One of Europe\'s largest economies; a French-speaking bridge to Europe.', group: 'europe'),
];

bool _tzReady = false;

/// Loads the zone database once; safe to call any number of times.
void ensureWorldClockZones() {
  if (_tzReady) return;
  try {
    tz.getLocation('Africa/Nairobi');
  } catch (_) {
    tzdata.initializeTimeZones();
  }
  _tzReady = true;
}

/// A city's clock at one instant.
class CityTime {
  CityTime(this.city, this.local, this.offset, this.dst);

  final WorldCity city;

  /// Wall-clock time in the city (fields read as local; the DateTime itself is UTC-flagged).
  final DateTime local;
  final Duration offset;
  final bool dst;

  String get abbreviation => dst ? city.summer : city.std;

  /// "UTC+4", "UTC+5:30", "UTC" .
  String get utcLabel => utcOffsetLabel(offset);

  bool get isDay => local.hour >= 6 && local.hour < 18;
}

String utcOffsetLabel(Duration d) {
  if (d == Duration.zero) return 'UTC';
  final sign = d.isNegative ? '-' : '+';
  final m = d.inMinutes.abs();
  final h = m ~/ 60, r = m % 60;
  return 'UTC$sign$h${r == 0 ? '' : ':${r.toString().padLeft(2, '0')}'}';
}

/// "same as Nairobi", "1 h behind Nairobi", "1 h ahead of Nairobi".
String differenceLabel(Duration city, Duration home, {String homeName = 'Nairobi'}) {
  final diff = city - home;
  if (diff == Duration.zero) return 'same time as $homeName';
  final m = diff.inMinutes.abs();
  final h = m ~/ 60, r = m % 60;
  final amount = r == 0 ? '$h h' : (h == 0 ? '$r min' : '$h h $r min');
  return diff.isNegative ? '$amount behind $homeName' : '$amount ahead of $homeName';
}

CityTime cityTimeAt(WorldCity city, DateTime instant) {
  ensureWorldClockZones();
  final loc = tz.getLocation(city.zone);
  final t = tz.TZDateTime.from(instant.toUtc(), loc);
  final zone = t.timeZone;
  final local = DateTime.utc(t.year, t.month, t.day, t.hour, t.minute, t.second);
  return CityTime(city, local, Duration(milliseconds: zone.offset), zone.isDst);
}

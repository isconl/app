/// BI26112920: weather, live and accurate.
///
/// Sconl, 29 Nov 2026: "update the weather system to be updating in realtime and accurately". Nothing in the fleet
/// served weather (the web console's slot was a placeholder), so the app reads it straight from Open-Meteo: free, no
/// key, national weather service models, current conditions updated every 15 minutes and a 16-day daily forecast. The
/// request carries only a city's coordinates (Nairobi by default, rounded to two decimals), never the phone's own
/// position or anything about the person. The last answer is kept so the calendar shows it offline, marked with its
/// age, and it refreshes every 15 minutes while the app is open and whenever it comes back to the front.
///
/// BI26112929: "accurate to my location". With the location toggle on (Alerts settings) the app asks Android for a
/// coarse position (the network fix, never GPS tracking), rounds it to two decimals (about a kilometre) and sends only
/// that; with it off, or the permission refused, it stays on Nairobi. An hourly rain-chance strip (the next 12 hours)
/// feeds the rain-coming notification.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'here.dart' show nearestTown;

class WeatherDay {
  const WeatherDay({required this.date, required this.code, required this.max, required this.min, required this.rainChance});
  final String date;
  final int code;
  final double max, min;
  final int rainChance;
}

class WeatherNow {
  const WeatherNow({required this.temp, required this.code, required this.feels, required this.wind, required this.at});
  final double temp, feels, wind;
  final int code;
  final DateTime at;
}

class WeatherPlace {
  const WeatherPlace(this.name, this.lat, this.lon);
  final String name;
  final double lat, lon;
  static const nairobi = WeatherPlace('Nairobi', -1.29, 36.82);

  /// The phone's position, rounded to two decimals before it is kept or sent anywhere.
  /// BI26120611: named after the nearest known town within 40 km ("Kisumu"), else "Your location".
  factory WeatherPlace.here(double lat, double lon) =>
      WeatherPlace(nearestTown(lat, lon) ?? 'Your location', (lat * 100).roundToDouble() / 100, (lon * 100).roundToDouble() / 100);
}

/// One hour of the short forecast.
class WeatherHour {
  const WeatherHour({required this.at, required this.rainChance, required this.code});
  final DateTime at;
  final int rainChance;
  final int code;
}

/// Where the last answer is kept between launches.
abstract class WeatherCache {
  Future<String?> read();
  Future<void> write(String json);
}

class WeatherService extends ChangeNotifier {
  WeatherService({http.Client? client, this.place = WeatherPlace.nairobi, DateTime Function()? clock})
      : _client = client ?? http.Client(),
        _clock = clock ?? DateTime.now;

  static final WeatherService instance = WeatherService();

  final http.Client _client;
  final DateTime Function() _clock;
  WeatherPlace place;
  WeatherCache? cache;

  /// BI26112929: where the forecast should be for; null keeps [place] as it is. Set by the notification centre.
  Future<WeatherPlace?> Function()? locate;

  /// BI26120502: the phone's position as it changes (a coarse fix, only after a move of a few kilometres), so moving
  /// city changes the forecast at once rather than at the next 15-minute refresh. Set by the notification centre.
  Stream<WeatherPlace> Function()? watch;
  StreamSubscription<WeatherPlace>? _watching;

  /// Re-subscribes to [watch] (the location switch or permission changed).
  void rewatch() {
    _watching?.cancel();
    _watching = null;
    final w = watch;
    if (w == null || !_started || _timer == null) return;
    try {
      _watching = w().listen((p) {
        if (_km(p, place) >= 3) {
          place = p;
          refresh(skipLocate: true);
        }
      }, onError: (_) {});
    } catch (_) {}
  }

  static double _km(WeatherPlace a, WeatherPlace b) {
    // Small distances: an equirectangular estimate is plenty.
    final x = (b.lon - a.lon) * math.pi / 180 * math.cos((a.lat + b.lat) / 2 * math.pi / 180);
    final y = (b.lat - a.lat) * math.pi / 180;
    return 6371 * math.sqrt(x * x + y * y);
  }

  /// BI26121002 (Sconl, 10 Dec 2026: "focus on fixing the weather location"): true once the forecast is for a real
  /// fix of the phone. Until then every resume tries again at once, rather than waiting out the 5-minute gate, and the
  /// calendar says plainly that the place is a fallback.
  bool located = false;

  WeatherNow? now;
  final Map<String, WeatherDay> days = {};
  final List<WeatherHour> hours = [];

  /// Called after every successful refresh (the notification centre plans the weather alerts from it).
  void Function()? onFresh;
  DateTime? fetchedAt;
  String? error;
  Timer? _timer;
  bool _loading = false;
  bool _started = false;
  AppLifecycleListener? _life;

  static const refreshEvery = Duration(minutes: 15);

  /// Starts the 15-minute refresh (once) and loads the kept copy.
  void start({WeatherCache? cache}) {
    if (_timer != null || _started) return;
    _started = true;
    // Widget tests have no network and must not leave a timer running.
    if (WidgetsBinding.instance.runtimeType.toString().contains('Test')) return;
    this.cache ??= cache;
    _restore();
    refresh();
    _timer = Timer.periodic(refreshEvery, (_) => refresh());
    rewatch();
    _life = AppLifecycleListener(onResume: () {
      if (!located || fetchedAt == null || _clock().difference(fetchedAt!) > const Duration(minutes: 5)) refresh();
    });
  }

  Uri get _url => Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': place.lat.toStringAsFixed(2),
        'longitude': place.lon.toStringAsFixed(2),
        'current': 'temperature_2m,apparent_temperature,weather_code,wind_speed_10m',
        'daily': 'weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max',
        'hourly': 'precipitation_probability,weather_code',
        'forecast_hours': '12',
        'timezone': 'auto',
        'forecast_days': '16',
      });

  Future<void> refresh({bool skipLocate = false}) async {
    if (_loading) return;
    _loading = true;
    try {
      final find = skipLocate ? null : locate;
      if (find != null) {
        try {
          final here = await find().timeout(const Duration(seconds: 20));
          if (here != null) {
            place = here;
            located = !identical(here, WeatherPlace.nairobi);
            // The position stream is subscribed at start, often before the permission was granted, and then never
            // again: subscribe now that a fix works, so moving town updates the forecast.
            if (located && _watching == null) rewatch();
          }
        } catch (_) {
          // No fix in time: the last place stands.
        }
      }
      final r = await _client.get(_url).timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) throw Exception('weather answered ${r.statusCode}');
      apply(jsonDecode(r.body), at: _clock());
      error = null;
      // BI26120502: the place is kept with the forecast, so after a restart with no fix the last place stands.
      await cache?.write(jsonEncode({'place': {'name': place.name, 'lat': place.lat, 'lon': place.lon}, 'body': jsonDecode(r.body)}));
      onFresh?.call();
    } catch (e) {
      error = 'Weather could not refresh; showing the last forecast.';
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> _restore() async {
    try {
      final raw = await cache?.read();
      if (raw != null && days.isEmpty) {
        final j = jsonDecode(raw);
        if (j is Map && j.containsKey('body')) {
          final p = j['place'];
          if (p is Map && p['lat'] is num && p['lon'] is num && place == WeatherPlace.nairobi) {
            place = WeatherPlace('${p['name'] ?? 'Your location'}', (p['lat'] as num).toDouble(), (p['lon'] as num).toDouble());
          }
          apply(j['body'], at: null);
        } else {
          apply(j, at: null);
        }
        notifyListeners();
      }
    } catch (_) {}
  }

  /// Reads an Open-Meteo answer. [at] null keeps the kept copy's own time unknown (shown as not fresh).
  void apply(Object? j, {DateTime? at}) {
    if (j is! Map) return;
    final cur = j['current'];
    if (cur is Map && cur['temperature_2m'] is num) {
      now = WeatherNow(
        temp: (cur['temperature_2m'] as num).toDouble(),
        feels: (cur['apparent_temperature'] as num?)?.toDouble() ?? (cur['temperature_2m'] as num).toDouble(),
        code: (cur['weather_code'] as num?)?.toInt() ?? 0,
        wind: (cur['wind_speed_10m'] as num?)?.toDouble() ?? 0,
        at: DateTime.tryParse('${cur['time']}') ?? at ?? _clock(),
      );
    }
    final d = j['daily'];
    if (d is Map && d['time'] is List) {
      final t = d['time'] as List;
      List<num?> col(String k) => d[k] is List ? (d[k] as List).map((v) => v is num ? v : null).toList() : List.filled(t.length, null);
      final code = col('weather_code'), mx = col('temperature_2m_max'), mn = col('temperature_2m_min'), rain = col('precipitation_probability_max');
      days.clear();
      for (var i = 0; i < t.length; i++) {
        days['${t[i]}'] = WeatherDay(
          date: '${t[i]}',
          code: code[i]?.toInt() ?? 0,
          max: mx[i]?.toDouble() ?? 0,
          min: mn[i]?.toDouble() ?? 0,
          rainChance: rain[i]?.toInt() ?? 0,
        );
      }
    }
    final h = j['hourly'];
    if (h is Map && h['time'] is List) {
      final t = h['time'] as List;
      final rain = h['precipitation_probability'] is List ? h['precipitation_probability'] as List : const [];
      final code = h['weather_code'] is List ? h['weather_code'] as List : const [];
      hours.clear();
      for (var i = 0; i < t.length; i++) {
        final when = DateTime.tryParse('${t[i]}');
        if (when == null) continue;
        hours.add(WeatherHour(
          at: when,
          rainChance: i < rain.length && rain[i] is num ? (rain[i] as num).toInt() : 0,
          code: i < code.length && code[i] is num ? (code[i] as num).toInt() : 0,
        ));
      }
    }
    if (at != null) fetchedAt = at;
  }

  WeatherDay? dayOf(String iso) => days[iso];

  @override
  void dispose() {
    _timer?.cancel();
    _life?.dispose();
    super.dispose();
  }
}

/// WMO weather code to an icon, a colour and a word.
({IconData icon, Color color, String label}) weatherLook(int code) => switch (code) {
      0 => (icon: Icons.wb_sunny_rounded, color: const Color(0xFFF2CC60), label: 'Clear'),
      1 || 2 => (icon: Icons.wb_cloudy_rounded, color: const Color(0xFFE3B341), label: code == 1 ? 'Mostly clear' : 'Partly cloudy'),
      3 => (icon: Icons.cloud_rounded, color: const Color(0xFF8B949E), label: 'Overcast'),
      45 || 48 => (icon: Icons.foggy, color: const Color(0xFF8B949E), label: 'Fog'),
      51 || 53 || 55 || 56 || 57 => (icon: Icons.grain_rounded, color: const Color(0xFF79C0FF), label: 'Drizzle'),
      61 || 63 || 80 || 81 => (icon: Icons.water_drop_rounded, color: const Color(0xFF58A6FF), label: 'Rain'),
      65 || 82 || 66 || 67 => (icon: Icons.umbrella_rounded, color: const Color(0xFF388BFD), label: 'Heavy rain'),
      71 || 73 || 75 || 77 || 85 || 86 => (icon: Icons.ac_unit_rounded, color: const Color(0xFFCAE8FF), label: 'Snow'),
      95 || 96 || 99 => (icon: Icons.thunderstorm_rounded, color: const Color(0xFFBC8CFF), label: 'Thunderstorm'),
      _ => (icon: Icons.cloud_queue_rounded, color: const Color(0xFF8B949E), label: 'Cloudy'),
    };

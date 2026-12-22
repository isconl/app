/// BI26112929: keeps every planned notification in step with the data and the switches.
///
/// Started once from the root gate. It loads the switches, starts the weather (at the phone's place when allowed)
/// so its alerts work without opening the calendar, and replans the time-block, morning-weather and rain
/// notifications whenever the blocks, the forecast or a switch changes.
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:geolocator/geolocator.dart';

import '../app_scope.dart';
import '../console/console_services.dart' show SnapshotKeyValue;
import '../data/db.dart';
import '../data/read_later.dart' show readLaterNudge;
import '../util/day_blocks.dart';
import '../util/fmt.dart' as fmt;
import 'alerts.dart';
import 'alerts_worker.dart';
import 'day_close_planner.dart';
import 'notify_plans.dart';
import 'notify_prefs.dart';
import 'weather.dart';

class NotifyCenter {
  NotifyCenter._();
  static final NotifyCenter instance = NotifyCenter._();

  AppServices? _s;
  final _prefs = NotifyPrefs.instance;
  final _weather = WeatherService.instance;
  DateTime? _lastRain;
  bool _lastUseLocation = true;

  /// What the location lookup last found, for the settings screen: null (not asked yet), or a short sentence.
  String? locationNote;

  Future<void> start(AppServices s) async {
    if (_s != null) return;
    _s = s;
    final kv = SnapshotKeyValue(s.db);
    await _prefs.attach(kv);
    AlertService.instance.memory = kv;
    unawaited(syncAlertsSchedule());
    _lastUseLocation = _prefs.useLocation;
    _prefs.addListener(_onPrefs);
    _weather.locate = _locate;
    _weather.watch = _watchPlace;
    _weather.onFresh = _planWeather;
    _weather.start(cache: DbWeatherCache(s.db));
    s.store.dayBlock.addListener(_planBlocks);
    await s.store.dayBlock.hydrate();
    unawaited(s.store.dayBlock.refresh());
    await _planBlocks();
    _planWeather();
    // BI26102009: the Read later nudge follows the list.
    s.mutations.readLater.addListener(_planReadLater);
    _planReadLater();
  }

  void _planReadLater() {
    final s = _s;
    if (s == null) return;
    final n = _prefs.allows(NotifyKind.readLaterEvening) ? readLaterNudge(s.mutations.readLater.value, DateTime.now(), _prefs.readLaterMin) : null;
    unawaited(AlertService.instance.scheduleReadLaterNudge(n));
    if (n != null && s.mutations.readLater.value == null) unawaited(s.mutations.readLater.hydrate());
  }

  void _onPrefs() {
    final s = _s;
    if (s == null) return;
    unawaited(_planBlocks());
    _planWeather();
    _planReadLater();
    unawaited(replanDayClose(s));
    if (_prefs.useLocation != _lastUseLocation) {
      _lastUseLocation = _prefs.useLocation;
      unawaited(_weather.refresh());
      _weather.rewatch();
    }
  }

  Future<void> _planBlocks() async {
    final s = _s;
    if (s == null) return;
    final raw = fmt.lm(fmt.m(s.store.dayBlock.value)['blocks']);
    final blocks = raw.isNotEmpty ? raw : kDefaultDayBlocks;
    await AlertService.instance.scheduleBlocks(planBlockNotices(blocks, DateTime.now(), leadMin: _prefs.blockLeadMin));
    await AlertService.instance.scheduleLightsOut(); // BI26121515
  }

  void _planWeather() {
    final now = DateTime.now();
    // The background check reads the place from here, so rain coming follows you with the app closed.
    final s = _s;
    if (s != null) unawaited(s.db.putSnapshot(weatherPlaceKey, placeJson(_weather.place)));
    unawaited(AlertService.instance
        .scheduleMorningWeather(planMorningWeather(_weather.days, now, _prefs.weatherMorningMin, _weather.place.name)));
    final rain = rainComing(_weather.hours, now, threshold: _prefs.rainThreshold);
    if (rain != null && (_lastRain == null || now.difference(_lastRain!) > const Duration(hours: 3))) {
      _lastRain = now;
      if (s != null) unawaited(s.db.putSnapshot(rainAtKey, now.toIso8601String()));
      unawaited(AlertService.instance.showRainComing(rain.text, _weather.place.name == 'Your location' ? 'where you are' : 'in ${_weather.place.name}'));
    }
  }

  /// The phone's coarse position, or Nairobi when the switch is off, location is off or the permission is refused.
  Future<WeatherPlace?> _locate() async {
    if (!_prefs.useLocation) {
      locationNote = 'Location off: weather is for Nairobi.';
      return WeatherPlace.nairobi;
    }
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        locationNote = 'Location is off on the phone: showing the last place.';
        return null;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        // BI26121002: at launch the notification, SMS and note-location requests can overlap, and Android refuses a
        // second request while one is showing (PermissionRequestInProgressException). That used to read as "could not
        // be read" and leave the forecast on Nairobi; now it waits for the other sheet and asks once more.
        for (var i = 0; i < 3 && perm == LocationPermission.denied; i++) {
          try {
            perm = await Geolocator.requestPermission();
            break;
          } catch (_) {
            await Future<void>.delayed(const Duration(seconds: 2));
            perm = await Geolocator.checkPermission();
          }
        }
      }
      if (perm == LocationPermission.deniedForever) {
        locationNote = 'Location permission refused for good: allow it in Android settings, Apps, iSconl, Location.';
        return WeatherPlace.nairobi;
      }
      if (perm == LocationPermission.denied) {
        locationNote = 'Location not allowed yet: tap the weather to ask again.';
        return null;
      }
      // BI26120902 (Sconl, 9 Dec 2026: "weather information is still showing me Nairobi"): a low-power request often
      // gets no fix at all on Android unless another app has asked recently, so the forecast fell back to Nairobi.
      // Now the last known position is used at once, and a balanced (wifi and cell) fix replaces it when it comes.
      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 15)),
        );
      } catch (_) {
        pos = null;
      }
      pos ??= await Geolocator.getLastKnownPosition();
      if (pos == null) {
        locationNote = 'No location fix yet: showing the last place.';
        return null;
      }
      locationNote = 'Weather is for where you are (to about a kilometre).';
      return WeatherPlace.here(pos.latitude, pos.longitude);
    } catch (_) {
      locationNote = 'Location could not be read: showing the last place.';
      return null;
    }
  }

  /// BI26120502: coarse positions as the phone moves (only after about 3 km), for the weather; nothing when the switch is
  /// off, off Android, or without the permission. Positions never leave the phone except as the forecast's coordinates.
  Stream<WeatherPlace> _watchPlace() async* {
    if (!_prefs.useLocation || kIsWeb || !Platform.isAndroid) return;
    final perm = await Geolocator.checkPermission();
    if (perm != LocationPermission.always && perm != LocationPermission.whileInUse) return;
    yield* Geolocator.getPositionStream(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium, distanceFilter: 3000),
    ).map((p) => WeatherPlace.here(p.latitude, p.longitude));
  }

  /// Asks for the location permission now (from the settings switch), then refreshes the forecast.
  Future<void> askLocation() async {
    await _weather.refresh();
    _weather.rewatch();
  }
}

/// The kept forecast, shared by the calendar and the notification centre.
class DbWeatherCache implements WeatherCache {
  DbWeatherCache(this.db);
  final AppDb db;
  static const _key = 'weather.forecast';
  @override
  Future<String?> read() async {
    final v = (await db.getSnapshot(_key))?.$1;
    return v is String ? v : null;
  }

  @override
  Future<void> write(String json) => db.putSnapshot(_key, json);
}

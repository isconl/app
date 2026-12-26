/// BI26112929 (Sconl, 29 Nov 2026: "ensure the notifications actually become device notifications because i will
/// connect the device with my smartwatch"): agent alerts and rain coming are raised with the app closed too.
///
/// Every 15 minutes with a network (Android's floor), WorkManager runs this in the background: it reads the
/// notification switches, raises any high-priority agent alert not raised before (the same kept list the app uses,
/// so nothing comes twice), and checks the next two hours of rain at the last place the app had. They are ordinary
/// Android notifications, so a paired watch mirrors them. Time blocks, the morning forecast and day close are
/// scheduled alarms already and need no task.
library;

import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:workmanager/workmanager.dart';

import '../console/console_mode.dart' show ConsoleKeyValue;
import '../data/db.dart';
import '../util/fmt.dart' as fmt;
import 'alerts.dart';
import 'notify_plans.dart';
import 'notify_prefs.dart';
import 'prefetch_worker.dart' show prefetchDispatcher;
import 'session.dart';
import 'weather.dart';

const alertsTaskName = 'isconl.alerts';
const alertsUniqueName = 'isconl.alerts.periodic';
const weatherPlaceKey = 'weather.place';
const rainAtKey = 'notify.rainAt';

class DbKeyValue implements ConsoleKeyValue {
  DbKeyValue(this.db);
  final AppDb db;
  @override
  Future<String?> read(String key) async {
    final v = (await db.getSnapshot(key))?.$1;
    return v is String ? v : null;
  }

  @override
  Future<void> write(String key, String value) => db.putSnapshot(key, value);
}

/// The place to keep for the background check.
String placeJson(WeatherPlace p) => jsonEncode({'name': p.name, 'lat': p.lat, 'lon': p.lon});

WeatherPlace placeFrom(String? raw) {
  try {
    final j = jsonDecode(raw ?? '');
    if (j is Map && j['lat'] is num && j['lon'] is num) {
      return WeatherPlace('${j['name'] ?? 'Your location'}', (j['lat'] as num).toDouble(), (j['lon'] as num).toDouble());
    }
  } catch (_) {}
  return WeatherPlace.nairobi;
}

/// True when the last rain notice is older than three hours (or there is none).
bool rainDue(String? lastIso, DateTime now) {
  final last = DateTime.tryParse(lastIso ?? '');
  return last == null || now.difference(last) > const Duration(hours: 3);
}

Future<bool> runAlertsBackground() async {
  try {
    final db = await AppDb.open();
    final kv = DbKeyValue(db);
    final prefs = NotifyPrefs();
    await prefs.attach(kv);
    final alerts = AlertService.instance
      ..prefs = prefs
      ..memory = kv;
    await alerts.init(askPermission: false);

    if (prefs.allows(NotifyKind.agentAlerts)) {
      try {
        final session = SessionService();
        await session.load(recover: false);
        final res = await session.api.getJson('/api/notifications?limit=200');
        final fresh = fmt
            .lm(fmt.m(res)['notifications'])
            .where((n) => fmt.s(n['STATUS']).toLowerCase() == 'new' && fmt.s(n['SEVERITY']).toLowerCase() == 'high')
            .toList();
        if (fresh.isNotEmpty) await alerts.showAgentAlerts(fresh);
      } catch (_) {}
    }

    if (prefs.allows(NotifyKind.weatherRain)) {
      final now = DateTime.now();
      if (rainDue(await kv.read(rainAtKey), now)) {
        final w = WeatherService(place: placeFrom(await kv.read(weatherPlaceKey)));
        await w.refresh();
        final rain = rainComing(w.hours, now, threshold: prefs.rainThreshold);
        if (rain != null) {
          await kv.write(rainAtKey, now.toIso8601String());
          await alerts.showRainComing(rain.text, w.place.name == 'Your location' ? 'where you are' : 'in ${w.place.name}');
        }
      }
    }
  } catch (_) {
    // The next period tries again.
  }
  return true;
}

/// Registers the 15-minute background check. Safe to call at every start.
Future<void> syncAlertsSchedule() async {
  if (kIsWeb || !Platform.isAndroid) return;
  try {
    final wm = Workmanager();
    await wm.initialize(prefetchDispatcher);
    await wm.registerPeriodicTask(
      alertsUniqueName,
      alertsTaskName,
      frequency: const Duration(minutes: 15),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  } catch (_) {}
}

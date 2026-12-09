/// BI26120611 (Sconl, 6 Dec 2026): "I asked that it be integrated with my actual location, provision for location
/// access, I am currently in Kisumu, it should pick this up automatically, and the location information can be part of
/// my notes metadata, if possible the exact coordinates ... we shall later use these location coordinates to build a
/// literal heatmap of where I am usually active."
///
/// Two things live here:
/// - [nearestTown]: names a position by the nearest known town within 40 km, so the weather reads "Kisumu" rather
///   than "Your location". The list is local (no reverse-geocoding service sees the position).
/// - [NoteLocation]: the phone's precise position, kept fresh while the note card is open, stamped on each new note as
///   `lat=` and `lon=` (six decimals). It stays inside the note's own text, which only Sconl's account can read; it is
///   never sent anywhere else. With the Alerts location switch off, nothing is read or stamped.
library;

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:geolocator/geolocator.dart';

import 'notify_prefs.dart';

/// Towns the weather can be named after: Kenya first (where Sconl works and travels), then the cities on his clocks.
const kKnownTowns = <(String, double, double)>[
  ('Nairobi', -1.286, 36.817),
  ('Kisumu', -0.092, 34.768),
  ('Mombasa', -4.043, 39.668),
  ('Nakuru', -0.303, 36.080),
  ('Eldoret', 0.514, 35.270),
  ('Thika', -1.033, 37.069),
  ('Kakamega', 0.282, 34.752),
  ('Kisii', -0.677, 34.780),
  ('Kericho', -0.368, 35.283),
  ('Bungoma', 0.564, 34.561),
  ('Homa Bay', -0.527, 34.457),
  ('Siaya', 0.061, 34.288),
  ('Busia', 0.460, 34.111),
  ('Machakos', -1.517, 37.263),
  ('Nyeri', -0.420, 36.948),
  ('Meru', 0.047, 37.649),
  ('Embu', -0.531, 37.450),
  ('Naivasha', -0.717, 36.433),
  ('Nanyuki', 0.007, 37.074),
  ('Malindi', -3.217, 40.117),
  ('Kitale', 1.015, 35.006),
  ('Garissa', -0.453, 39.646),
  ('Kampala', 0.347, 32.582),
  ('Dar es Salaam', -6.792, 39.208),
  ('Kigali', -1.944, 30.062),
  ('Dubai', 25.205, 55.271),
  ('Sofia', 42.698, 23.322),
  ('Bucharest', 44.427, 26.103),
  ('London', 51.507, -0.128),
];

double _km(double aLat, double aLon, double bLat, double bLon) {
  const r = 6371.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(bLat - aLat), dLon = rad(bLon - aLon);
  final h = math.pow(math.sin(dLat / 2), 2) + math.cos(rad(aLat)) * math.cos(rad(bLat)) * math.pow(math.sin(dLon / 2), 2);
  return 2 * r * math.asin(math.sqrt(h.toDouble()));
}

/// The nearest known town within [withinKm], or null.
String? nearestTown(double lat, double lon, {double withinKm = 40}) {
  String? best;
  var bestKm = withinKm;
  for (final t in kKnownTowns) {
    final d = _km(lat, lon, t.$2, t.$3);
    if (d <= bestKm) {
      bestKm = d;
      best = t.$1;
    }
  }
  return best;
}

/// A precise position for a note.
class NoteFix {
  const NoteFix(this.lat, this.lon, this.at);
  final double lat, lon;
  final DateTime at;
}

/// The phone's precise position for notes, refreshed when a note card opens.
class NoteLocation {
  NoteLocation._();
  static final instance = NoteLocation._();

  NoteFix? _last;

  /// The last fix if it is under 30 minutes old (a stale fix is not where the note was written).
  NoteFix? get current {
    final f = _last;
    if (f == null) return null;
    return DateTime.now().difference(f.at) < const Duration(minutes: 30) ? f : null;
  }

  /// For tests.
  set debugFix(NoteFix? f) => _last = f;

  /// Reads a precise fix in the background; never throws, never blocks the card.
  Future<void> refresh() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final prefs = NotifyPrefs.instance;
      if (!prefs.useLocation) return;
      if (!await Geolocator.isLocationServiceEnabled()) return;
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm != LocationPermission.always && perm != LocationPermission.whileInUse) return;
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) _last = NoteFix(last.latitude, last.longitude, last.timestamp);
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, timeLimit: Duration(seconds: 15)),
      );
      _last = NoteFix(pos.latitude, pos.longitude, DateTime.now());
    } catch (_) {
      // No fix: the note is saved without coordinates.
    }
  }
}

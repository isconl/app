import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/alerts_worker.dart';
import 'package:isconl/services/weather.dart';

void main() {
  group('BI26112929 notifications with the app closed', () {
    test('the place kept for the background check round-trips, and falls back to Nairobi', () {
      final p = placeFrom(placeJson(WeatherPlace.here(-0.0917, 34.768)));
      expect(p.lat, -0.09);
      expect(p.lon, 34.77);
      expect(p.name, 'Kisumu', reason: 'BI26120611: a fix is named after the nearest known town');
      expect(placeFrom(null).name, 'Nairobi');
      expect(placeFrom('garbage').name, 'Nairobi');
    });

    test('rain is raised at most once in three hours', () {
      final now = DateTime(2026, 11, 29, 15);
      expect(rainDue(null, now), isTrue);
      expect(rainDue(now.subtract(const Duration(hours: 1)).toIso8601String(), now), isFalse);
      expect(rainDue(now.subtract(const Duration(hours: 4)).toIso8601String(), now), isTrue);
    });
  });
}

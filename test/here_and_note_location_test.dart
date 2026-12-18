import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/data/note_entries.dart';
import 'package:isconl/services/here.dart';
import 'package:isconl/services/weather.dart';

void main() {
  test('BI26120611: a fix in Kisumu names the weather Kisumu, far from towns stays generic', () {
    expect(nearestTown(-0.10, 34.75), 'Kisumu');
    expect(WeatherPlace.here(-0.1023, 34.7617).name, 'Kisumu');
    expect(WeatherPlace.here(-1.29, 36.82).name, 'Nairobi');
    expect(nearestTown(-20.0, 10.0), isNull);
    expect(WeatherPlace.here(-20.0, 10.0).name, 'Your location');
  });

  test('BI26120611: a note keeps its coordinates to six decimals through a save and read', () {
    final e = NoteEntry(id: 'n1', text: 'outdoors', created: DateTime.utc(2026, 12, 6, 15), lat: -0.0917021, lon: 34.7679561);
    final text = serializeNoteEntries([e, const NoteEntry(id: 'n2', text: 'no fix')]);
    expect(text, contains('lat=-0.091702 lon=34.767956'));
    final back = parseNoteEntries(text);
    expect(back.first.lat, closeTo(-0.091702, 1e-9));
    expect(back.first.lon, closeTo(34.767956, 1e-9));
    expect(back.last.lat, isNull);
    expect(back.first.copyWith(text: 'edited').lat, back.first.lat, reason: 'an edit keeps where it was written');
  });
}

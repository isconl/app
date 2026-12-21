import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/lights_out.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final lo = LightsOut.instance;
  setUp(lo.resetForTest);

  test('night runs from lights out to wake, across midnight', () {
    expect(lo.isNight(DateTime(2026, 12, 15, 20, 59)), isFalse);
    expect(lo.isNight(DateTime(2026, 12, 15, 21, 0)), isTrue);
    expect(lo.isNight(DateTime(2026, 12, 16, 4, 59)), isTrue);
    expect(lo.isNight(DateTime(2026, 12, 16, 5, 0)), isFalse);
    expect(lo.isGrey(DateTime(2026, 12, 15, 21, 15)), isFalse);
    expect(lo.isGrey(DateTime(2026, 12, 15, 21, 30)), isTrue);
  });

  test('a reminder in the night moves to wake', () {
    expect(lo.toMorning(DateTime(2026, 12, 15, 23)), DateTime(2026, 12, 16, 5));
    expect(lo.toMorning(DateTime(2026, 12, 16, 3)), DateTime(2026, 12, 16, 5));
    expect(lo.toMorning(DateTime(2026, 12, 16, 9)), DateTime(2026, 12, 16, 9));
  });

  test('a quiet night is kept and its rest counted; a late tap misses it', () {
    lo.active(DateTime(2026, 12, 15, 20, 40));
    lo.active(DateTime(2026, 12, 16, 5, 30));
    final n = lo.nights.firstWhere((r) => r.date == '2026-12-15');
    expect(lo.kept(n), isTrue);
    expect(lo.restOf(n), const Duration(hours: 8, minutes: 30)); // 21:00 to 05:30
    lo.active(DateTime(2026, 12, 16, 22, 10));
    final late = lo.nights.firstWhere((r) => r.date == '2026-12-16');
    expect(lo.kept(late), isFalse);
  });
}

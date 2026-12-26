// BI26122576 (Sconl, 25 Dec 2026): "i need a quick accurate way for doing time conversions on the fly".
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/theme.dart';
import 'package:isconl/ui/widgets/world_clock.dart';
import 'package:isconl/util/time_convert.dart';
import 'package:isconl/util/world_clock.dart';

DateTime w(int y, int m, int d, int h, [int min = 0]) => DateTime.utc(y, m, d, h, min);

void main() {
  // Saturday 26 December 2026, 08:00 in Nairobi.
  final now = DateTime.utc(2026, 12, 26, 5);

  test('noon in Nairobi, on both sides of the March and October 2027 changes', () {
    // Clocks change on Sunday 28 March and Sunday 31 October 2027, at 01:00 UTC.
    String at(String id, int m, int d) => clock12(wallAt(placeOf(id), instantsOf(homeCity, w(2027, m, d, 12)).single).wall);
    for (final id in ['bucharest', 'sofia', 'tallinn']) {
      expect([at(id, 3, 27), at(id, 3, 28), at(id, 10, 30), at(id, 10, 31)], ['11:00 am', '12:00 pm', '12:00 pm', '11:00 am'], reason: id);
    }
    expect([at('paris', 3, 27), at('paris', 3, 28), at('paris', 10, 30), at('paris', 10, 31)], ['10:00 am', '11:00 am', '11:00 am', '10:00 am']);
    expect({for (final (m, d) in [(3, 27), (3, 28), (10, 30), (10, 31)]) at('dubai', m, d)}, {'1:00 pm'});
  });

  test('a skipped hour has no instant and says why; a repeated hour has two', () {
    final sofia = placeOf('sofia'), paris = placeOf('paris');
    expect(instantsOf(sofia, w(2027, 3, 28, 3, 30)), isEmpty);
    expect(skippedLine(sofia, w(2027, 3, 28, 3, 30)), '3:30 am does not exist in Sofia on Sun 28 Mar: the clocks go from 3:00 am straight to 4:00 am.');
    expect(instantsOf(paris, w(2027, 3, 28, 2, 0)), isEmpty);
    expect(instantsOf(paris, w(2027, 3, 28, 3, 0)), [w(2027, 3, 28, 1)]);
    final twice = instantsOf(sofia, w(2027, 10, 31, 3, 30));
    expect(twice, [w(2027, 10, 31, 0, 30), w(2027, 10, 31, 1, 30)]);
    expect([for (final t in twice) wallAt(sofia, t).zone], ['EEST', 'EET']);
    expect(instantsOf(sofia, w(2027, 10, 31, 4, 0)).length, 1);
    for (final id in ['nairobi', 'dubai']) {
      expect(instantsOf(placeOf(id), w(2027, 3, 28, 3, 30)).length, 1);
      expect(instantsOf(placeOf(id), w(2027, 10, 31, 3, 30)).length, 1);
    }
  });

  test('every place on the list has a zone on the phone, and its wall clock comes back to the same moment', () {
    for (final c in convertPlaces) {
      for (final m in [1, 7]) {
        final t = DateTime.utc(2027, m, 15, 12);
        expect(instantsOf(c, wallAt(c, t).wall), [t], reason: c.id);
      }
    }
    expect(wallAt(placeOf('dublin'), DateTime.utc(2027, 1, 15)).zone, 'GMT');
    expect(wallAt(placeOf('dublin'), DateTime.utc(2027, 7, 15)).zone, 'IST');
  });

  test('day changes, parts of the day, and the line to paste', () {
    final t = instantsOf(homeCity, w(2027, 1, 5, 14)).single;
    expect(copyLine(t, [homeCity, placeOf('dubai'), placeOf('sofia')]), 'Tue 5 Jan, 2:00 pm Nairobi / 3:00 pm Dubai / 1:00 pm Sofia');
    final late = instantsOf(homeCity, w(2027, 1, 5, 23, 30)).single;
    expect(copyLine(late, [homeCity, placeOf('dubai')]), 'Tue 5 Jan, 11:30 pm Nairobi / 12:30 am Dubai (Wed 6 Jan)');
    expect(dayWord(w(2027, 1, 6, 0), w(2027, 1, 5, 23), w(2027, 1, 5, 9)), 'tomorrow, Wed 6 Jan');
    expect(dayWord(w(2027, 1, 6, 0), w(2027, 1, 5, 23), w(2026, 12, 26, 9)), 'the next day, Wed 6 Jan');
    expect(dayWord(w(2027, 1, 5, 1), w(2027, 1, 5, 23), w(2027, 1, 5, 9)), '');
    expect(partOfDay(placeOf('dubai'), w(2027, 1, 5, 10)), PartOfDay.working);
    expect(partOfDay(placeOf('dubai'), w(2027, 1, 8, 10)), PartOfDay.working, reason: 'Friday is a working day in Dubai');
    expect(partOfDay(placeOf('riyadh'), w(2027, 1, 8, 10)), PartOfDay.weekend);
    expect(partOfDay(placeOf('sofia'), w(2027, 1, 5, 18)), PartOfDay.evening);
    expect(partOfDay(placeOf('sofia'), w(2027, 1, 5, 23)), PartOfDay.night);
  });

  group('words', () {
    List<String> read(String s) => [for (final r in readTime(s, here: homeCity, now: now).readings) r.label];
    test('clear phrases have one reading', () {
      expect(read('3pm Dubai'), ['3:00 pm Dubai, Sat 26 Dec']);
      expect(read('14:00 GMT Tuesday'), ['2:00 pm GMT, Tue 29 Dec']);
      expect(read('Tuesday at 2.30 p.m. in Sofia'), ['2:30 pm Sofia, Tue 29 Dec']);
      expect(read('9:15 am tomorrow'), ['9:15 am Nairobi, Sun 27 Dec']);
      expect(read('5 Jan 16:00 UAE'), ['4:00 pm Dubai, Tue 5 Jan']);
      expect(read('Jan 5 4pm Kuwait City'), ['4:00 pm Kuwait City, Tue 5 Jan']);
      expect(read('noon New York'), ['12:00 pm New York, Sat 26 Dec']);
      expect(read('0930 Tallinn 2027-03-29'), ['9:30 am Tallinn, Mon 29 Mar 2027']);
      expect(read('8 tonight'), ['8:00 pm Nairobi, Sat 26 Dec']);
      expect(read('3PM (EAT)'), ['3:00 pm Nairobi, Sat 26 Dec']);
    });
    test('unclear ones offer each meaning', () {
      expect(read('3pm EST'), ['3:00 pm New York, Sat 26 Dec', '3:00 pm Sydney, Sat 26 Dec']);
      expect(read('3 Dubai'), ['3:00 am Dubai, Sat 26 Dec', '3:00 pm Dubai, Sat 26 Dec']);
      expect(read('3pm next Tuesday'), ['3:00 pm Nairobi, Tue 29 Dec', '3:00 pm Nairobi, Tue 5 Jan']);
      expect(read('3pm Saturday').length, 2, reason: 'today is a Saturday');
      expect(read('3pm 5/1'), ['3:00 pm Nairobi, Tue 5 Jan', '3:00 pm Nairobi, Sat 1 May 2027']);
      expect(read('midnight Tuesday').length, 2);
    });
    test('what it cannot read is said, never guessed', () {
      String why(String s) => readTime(s, here: homeCity, now: now).problem;
      expect(why('3pm Lagos'), 'Not sure what "lagos" means here.');
      expect(why('25:00'), '"25:00" is not a time.');
      expect(why('15pm'), '"15pm" is not a time.');
      expect(why('Dubai'), startsWith('No time in that yet'));
      expect(why('3pm Dubai Sofia'), startsWith('That names two places'));
      expect(why('31 Feb 3pm'), 'That date does not exist.');
      final r = readTime('3pm CET 5 July', here: homeCity, now: now).readings.single;
      expect(r.note, 'Paris is on CEST that day, not CET. This uses CEST.');
    });
  });

  Future<void> open(WidgetTester t, {double scale = 1}) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
      home: Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(12), child: WorldClockStrip(now: () => now))),
    ));
    await t.tap(find.byKey(const Key('world-clock-convert')));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }

  String time(WidgetTester t, String id) => t.widget<Text>(find.byKey(Key('convert-time-$id'))).data!;

  testWidgets('one tap opens it on now; words, another city and copy all work', (t) async {
    final copied = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'Clipboard.setData') copied.add((c.arguments as Map)['text'] as String);
      return null;
    });
    await open(t);
    expect(time(t, 'dubai'), '9:00 am');
    await t.enterText(find.byKey(const Key('convert-words')), '3pm Dubai Tuesday');
    await t.pumpAndSettle();
    expect(find.text('Read as 3:00 pm Dubai, Tue 29 Dec.'), findsOneWidget);
    expect([time(t, 'nairobi'), time(t, 'sofia')], ['2:00 pm', '1:00 pm']);
    await t.tap(find.byKey(const Key('convert-row-sofia')));
    await t.pumpAndSettle();
    expect([time(t, 'nairobi'), time(t, 'dubai')], ['2:00 pm', '3:00 pm'], reason: 'the moment stays when the city changes');
    await t.ensureVisible(find.byKey(const Key('convert-copy')));
    await t.tap(find.byKey(const Key('convert-copy')));
    await t.pump();
    expect(copied.single, 'Tue 29 Dec, 1:00 pm Sofia / 2:00 pm Nairobi / 3:00 pm Dubai / 1:00 pm Bucharest');
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('unclear words are asked about, with no times shown until he picks', (t) async {
    await open(t);
    await t.enterText(find.byKey(const Key('convert-words')), '3pm EST');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('convert-ask')), findsOneWidget);
    expect(find.byKey(const Key('convert-time-nairobi')), findsNothing);
    await t.tap(find.byKey(const Key('convert-reading-0')));
    await t.pumpAndSettle();
    expect(time(t, 'nairobi'), '11:00 pm');
  });

  testWidgets('a skipped and a repeated time are said, and the repeated one asks which', (t) async {
    await open(t);
    await t.enterText(find.byKey(const Key('convert-words')), '3:30 am Sofia 28 March 2027');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('convert-skipped')), findsOneWidget);
    expect(find.byKey(const Key('convert-time-nairobi')), findsNothing);
    await t.enterText(find.byKey(const Key('convert-words')), '3:30 am Sofia 31 October 2027');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('convert-time-nairobi')), findsNothing);
    await t.tap(find.byKey(const Key('convert-which-1')));
    await t.pumpAndSettle();
    expect(time(t, 'nairobi'), '4:30 am');
  });

  testWidgets('the slider moves in quarter hours and large text fits', (t) async {
    await open(t, scale: 1.8);
    await t.ensureVisible(find.byKey(const Key('convert-slider')));
    t.widget<Slider>(find.byKey(const Key('convert-slider'))).onChanged!(93);
    await t.pumpAndSettle();
    expect(time(t, 'dubai'), '12:15 am');
    expect(find.textContaining('tomorrow, Sun 27 Dec'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}

/// BI26120101: iSignal's world clock, laid out like the key dates grid: the three working markets as the main view
/// (one wide card, two side by side), and "All 13" for the rest in the same grid. Ticks every second; works offline.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../data/db.dart' show AppDb;
import '../../theme.dart';
import '../../util/world_clock.dart';
import 'centered_card.dart';
import 'common.dart';
import 'country_map.dart';

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _two(int n) => n.toString().padLeft(2, '0');
String _dayLine(DateTime d) => '${_weekdays[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';

/// 5 Dec 2026 (Sconl: "about the card/tile colours, draw from the countries actual flags"): each country's flag colours,
/// in the order they read on the flag. The first bright one leads the card (text, map, border); the rest tint its
/// background, so a card carries its flag quietly.
const worldClockFlags = <String, List<Color>>{
  'nairobi': [Color(0xFF000000), Color(0xFFBB0000), Color(0xFF006600)],
  'dubai': [Color(0xFF00732F), Color(0xFFFFFFFF), Color(0xFF000000), Color(0xFFFF0000)],
  'bucharest': [Color(0xFF002B7F), Color(0xFFFCD116), Color(0xFFCE1126)],
  'sofia': [Color(0xFFFFFFFF), Color(0xFF00966E), Color(0xFFD62612)],
  'johannesburg': [Color(0xFF007A4D), Color(0xFFFFB612), Color(0xFFDE3831), Color(0xFF002395)],
  'tallinn': [Color(0xFF0072CE), Color(0xFF000000), Color(0xFFFFFFFF)],
  'istanbul': [Color(0xFFE30A17), Color(0xFFFFFFFF)],
  'athens': [Color(0xFF0D5EAF), Color(0xFFFFFFFF)],
  'cairo': [Color(0xFFCE1126), Color(0xFFFFFFFF), Color(0xFF000000), Color(0xFFC09300)],
  'budapest': [Color(0xFFCD2A3E), Color(0xFFFFFFFF), Color(0xFF436F4D)],
  'kuwait': [Color(0xFF007A3D), Color(0xFFFFFFFF), Color(0xFFCE1126), Color(0xFF000000)],
  'doha': [Color(0xFF8A1538), Color(0xFFFFFFFF)],
  'riyadh': [Color(0xFF006C35), Color(0xFFFFFFFF)],
  'paris': [Color(0xFF0055A4), Color(0xFFFFFFFF), Color(0xFFEF4135)],
};

/// 6 Dec 2026 (Sconl: "the tiles in the world map need not be colored by the flags color", BI26120611): every country
/// map is drawn in one neutral colour; the flag colours stay on the cards' text and wash only.
const Color worldMapColor = C.text2;

/// A flag colour made readable on the dark card: lifted until it is light enough for text, saturation kept.
Color _readable(Color c) {
  final hsl = HSLColor.fromColor(c);
  if (hsl.saturation < 0.15) return C.text2; // white or black stripes lead nothing
  return hsl.withLightness(hsl.lightness.clamp(0.55, 0.68)).toColor();
}

/// The card's lead colour: the flag's first coloured stripe, made readable.
Color worldClockColor(WorldCity c) {
  final flag = worldClockFlags[c.id];
  if (flag == null) return C.blue;
  for (final f in flag) {
    if (HSLColor.fromColor(f).saturation >= 0.15) return _readable(f);
  }
  return C.text2;
}

/// The faint flag wash behind a card or tile.
LinearGradient worldClockWash(WorldCity c, {double alpha = 0.12}) {
  final flag = [for (final f in worldClockFlags[c.id] ?? <Color>[C.blue]) if (HSLColor.fromColor(f).saturation >= 0.15) _readable(f)];
  final colours = flag.isEmpty ? [C.blue] : flag;
  return LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      for (var i = 0; i < colours.length; i++) colours[i].withValues(alpha: alpha * (1 - i / (colours.length + 1))),
      colours.last.withValues(alpha: 0.02),
    ],
  );
}

/// 5 Dec 2026 (Sconl: "I need to be able to select the three cards to pin, not hard coded"): the three pinned
/// cities, kept on the phone. The first three markets until he picks.
class WorldClockPins extends ValueNotifier<List<String>> {
  WorldClockPins._() : super([for (final c in worldCities.where((c) => c.group == 'main').take(3)) c.id]);
  static final instance = WorldClockPins._();
  static const _key = 'worldclock.pins';
  bool _loaded = false;

  Future<void> load(AppDb db) async {
    if (_loaded) return;
    _loaded = true;
    try {
      final saved = await db.getSnapshot(_key);
      final v = saved?.$1;
      if (v is List) {
        final ids = [for (final x in v) if (worldCities.any((c) => c.id == '$x')) '$x'];
        if (ids.isNotEmpty) value = ids.take(3).toList();
      }
    } catch (_) {}
  }

  Future<void> set(AppDb db, List<String> ids) async {
    value = ids.take(3).toList();
    try {
      await db.putSnapshot(_key, value);
    } catch (_) {}
  }

  List<WorldCity> get cities => [for (final id in value) ...worldCities.where((c) => c.id == id)];
}

/// The picker: every city, tick up to three.
Future<void> pickWorldClockPins(BuildContext context) async {
  final db = AppScope.of(context).db;
  final chosen = [...WorldClockPins.instance.value];
  await showCenteredCard<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.bgRaised,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Text('Pin three clocks', style: T.title),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('${chosen.length} of 3 chosen', style: T.small.copyWith(color: C.text3)),
            ),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final c in worldCities.where((c) => c.id != homeCity.id))
                  CheckboxListTile(
                    key: Key('pin-${c.id}'),
                    value: chosen.contains(c.id),
                    onChanged: !chosen.contains(c.id) && chosen.length >= 3
                        ? null
                        : (v) => setLocal(() => v == true ? chosen.add(c.id) : chosen.remove(c.id)),
                    secondary: SizedBox(width: 36, height: 24, child: CountryMap(cityId: c.id, color: worldMapColor)),
                    title: Text(c.city, style: T.w600(T.body2)),
                    subtitle: Text(c.country, style: T.tiny.copyWith(color: C.text3)),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton(
                key: const Key('pins-save'),
                onPressed: chosen.isEmpty
                    ? null
                    : () async {
                        await WorldClockPins.instance.set(db, chosen);
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                child: const Text('Pin these'),
              ),
            ),
          ]),
        ),
      ),
    ),
  );
}

/// BI26120503: the dashboard's world clock card, near the top: the three working markets side by side, each with its
/// map, time and distance from Nairobi. A tap opens every country in the key dates' card style.
class WorldClockStrip extends StatefulWidget {
  const WorldClockStrip({super.key, this.now});
  final DateTime Function()? now;

  @override
  State<WorldClockStrip> createState() => _WorldClockStripState();
}

class _WorldClockStripState extends State<WorldClockStrip> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    ensureWorldClockZones();
    if (widget.now == null) {
      _tick = Timer.periodic(const Duration(seconds: 15), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = (widget.now ?? DateTime.now)();
    final home = cityTimeAt(homeCity, now);
    final services = AppScope.maybeOf(context);
    if (services != null) WorldClockPins.instance.load(services.db);
    return ValueListenableBuilder<List<String>>(
      valueListenable: WorldClockPins.instance,
      builder: (context, _, _) => _strip(context, now, home, WorldClockPins.instance.cities),
    );
  }

  Widget _strip(BuildContext context, DateTime now, CityTime home, List<WorldCity> main) {
    return Material(
      color: C.panel,
      borderRadius: BorderRadius.circular(Sz.rCard),
      child: InkWell(
        key: const Key('world-clock-strip'),
        borderRadius: BorderRadius.circular(Sz.rCard),
        onTap: () => showAllWorldClocks(context, now: widget.now),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(Sz.rCard), border: Border.all(color: C.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.public_rounded, size: 14, color: C.text3),
              const SizedBox(width: 6),
              Text('WORLD CLOCK', style: T.label.copyWith(color: C.text3, letterSpacing: 0.9, fontSize: 10)),
              const Spacer(),
              Text('Nairobi ${_two(home.local.hour)}:${_two(home.local.minute)}', style: T.small.copyWith(color: C.text3)),
              InkWell(
                key: const Key('world-clock-pin'),
                customBorder: const CircleBorder(),
                onTap: () => pickWorldClockPins(context),
                child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.push_pin_outlined, size: 15, color: C.text3)),
              ),
              Icon(Icons.chevron_right_rounded, size: 16, color: C.text3),
            ]),
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (var i = 0; i < main.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: _StripItem(time: cityTimeAt(main[i], now), home: home)),
              ],
            ]),
          ]),
        ),
      ),
    );
  }
}

class _StripItem extends StatelessWidget {
  const _StripItem({required this.time, required this.home});
  final CityTime time, home;

  @override
  Widget build(BuildContext context) {
    final city = time.city;
    final c = worldClockColor(city);
    final l = time.local;
    final diff = time.offset - home.offset;
    final h = diff.inMinutes / 60;
    final diffLabel = diff == Duration.zero ? 'same' : '${h > 0 ? '+' : '−'}${h.abs() == h.abs().roundToDouble() ? h.abs().round() : h.abs()} h';
    return Container(
      key: Key('world-clock-strip-${city.id}'),
      // BI26121329 (Sconl, 13 Dec 2026): no colour wash inside the card; the country's map sits in a small rounded
      // chip at the top left whose corner follows the card's (card radius 12 less the 6 of padding).
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: C.surface,
        border: Border.all(color: c.withValues(alpha: 0.28)),
      ),
      padding: const EdgeInsets.fromLTRB(6, 6, 8, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          key: Key('world-clock-map-chip-${city.id}'),
          width: 58,
          height: 38,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: C.bgRaised, borderRadius: BorderRadius.circular(6), border: Border.all(color: C.border)),
          child: CountryMap(cityId: city.id, color: worldMapColor),
        ),
        const SizedBox(height: 6),
        Text(city.city, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: c, fontWeight: FontWeight.w700)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text('${_two(l.hour)}:${_two(l.minute)}',
              style: T.headline.copyWith(fontSize: 22, fontWeight: FontWeight.w800, height: 1.15, fontFeatures: const [FontFeature.tabularFigures()])),
        ),
        Text('$diffLabel · ${time.abbreviation}', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text3)),
      ]),
    );
  }
}

/// Every country, ticking, in the key dates' card style.
void showAllWorldClocks(BuildContext context, {DateTime Function()? now}) {
  showCenteredCard<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.bgRaised,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
        child: _AllClocks(now: now),
      ),
    ),
  );
}

class WorldClockSection extends StatefulWidget {
  const WorldClockSection({super.key, this.now});

  /// Fixed instant for tests; null means the real clock, ticking every second.
  final DateTime Function()? now;

  @override
  State<WorldClockSection> createState() => _WorldClockSectionState();
}

class _WorldClockSectionState extends State<WorldClockSection> {
  Timer? _tick;

  DateTime _now() => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    ensureWorldClockZones();
    if (widget.now == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = _now();
    final home = cityTimeAt(homeCity, now);
    final main = WorldClockPins.instance.cities;
    return Column(
      key: const Key('world-clock'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          const Expanded(child: SectionLabel('World clock')),
          Text('Nairobi ${_two(home.local.hour)}:${_two(home.local.minute)} ${home.abbreviation}',
              key: const Key('world-clock-home'), style: T.small.copyWith(color: C.text3)),
          TextButton(
            key: const Key('world-clock-all'),
            onPressed: () => _allSheet(context),
            child: Text('All ${worldCities.length}'),
          ),
        ]),
        ..._grid(context, main, now, home),
      ],
    );
  }

  List<Widget> _grid(BuildContext context, List<WorldCity> cities, DateTime now, CityTime home) {
    if (cities.isEmpty) return const [];
    final out = <Widget>[WorldClockCard(time: cityTimeAt(cities.first, now), home: home, wide: true)];
    for (var r = 1; r < cities.length; r += 2) {
      out.add(const SizedBox(height: 8));
      out.add(IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: WorldClockCard(time: cityTimeAt(cities[r], now), home: home)),
          const SizedBox(width: 8),
          Expanded(
              child: r + 1 < cities.length ? WorldClockCard(time: cityTimeAt(cities[r + 1], now), home: home) : const SizedBox()),
        ]),
      ));
    }
    return out;
  }

  void _allSheet(BuildContext context) => showAllWorldClocks(context, now: widget.now);
}

/// Every city, ticking, in the same grid: the three markets, then each group under its own label.
class _AllClocks extends StatefulWidget {
  const _AllClocks({this.now});
  final DateTime Function()? now;

  @override
  State<_AllClocks> createState() => _AllClocksState();
}

class _AllClocksState extends State<_AllClocks> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    if (widget.now == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = (widget.now ?? DateTime.now)();
    final home = cityTimeAt(homeCity, now);
    const groups = [
      ('main', 'Working markets'),
      ('next', 'South Africa and Estonia'),
      ('markets', 'The rest of the ten markets'),
      ('europe', 'France'),
    ];
    final children = <Widget>[
      Text('World clock', style: T.title),
      const SizedBox(height: 4),
      Text('Live local time, measured from Nairobi (${home.abbreviation}, ${home.utcLabel}).',
          style: T.small.copyWith(color: C.text3)),
    ];
    for (final (g, label) in groups) {
      final cities = worldCities.where((c) => c.group == g).toList();
      children.add(const SizedBox(height: 14));
      children.add(SectionLabel(label));
      final first = g == 'main';
      var i = 0;
      if (first) {
        children.add(WorldClockCard(time: cityTimeAt(cities.first, now), home: home, wide: true));
        i = 1;
      }
      for (; i < cities.length; i += 2) {
        if (i > 0) children.add(const SizedBox(height: 8));
        children.add(IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: WorldClockCard(time: cityTimeAt(cities[i], now), home: home)),
            const SizedBox(width: 8),
            Expanded(
                child: i + 1 < cities.length ? WorldClockCard(time: cityTimeAt(cities[i + 1], now), home: home) : const SizedBox()),
          ]),
        ));
      }
    }
    return ListView(
      key: const Key('world-clock-all-list'),
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: children,
    );
  }
}

/// One city: the time large, seconds small, the zone pill (GST · UTC+4), the country and city, the line on why it is
/// here, the date, and how far it is from Nairobi. Tap for the full detail.
class WorldClockCard extends StatelessWidget {
  const WorldClockCard({super.key, required this.time, required this.home, this.wide = false});

  final CityTime time;
  final CityTime home;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final city = time.city;
    final c = worldClockColor(city);
    final l = time.local;
    final pill = Container(
      key: Key('world-clock-zone-${city.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(20)),
      child: Text('${time.abbreviation} · ${time.utcLabel}',
          style: T.label.copyWith(color: c, fontSize: 8.5, fontWeight: FontWeight.w800, letterSpacing: 0.9)),
    );
    final clock = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: '${_two(l.hour)}:${_two(l.minute)}'),
          TextSpan(
              text: ':${_two(l.second)}',
              style: TextStyle(fontSize: wide ? 18 : 14, fontWeight: FontWeight.w600, color: C.text3)),
        ]),
        key: Key('world-clock-time-${city.id}'),
        style: T.headline.copyWith(
            fontSize: wide ? 40 : 30, fontWeight: FontWeight.w800, color: C.text, height: 1.0, letterSpacing: -0.5,
            fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    );
    final country = Row(children: [
      Icon(time.isDay ? Icons.wb_sunny_rounded : Icons.nightlight_round, size: 11, color: c),
      const SizedBox(width: 4),
      Expanded(
        child: Text(city.country.toUpperCase(),
            maxLines: 1, overflow: TextOverflow.ellipsis, style: T.label.copyWith(color: c, fontSize: 9, letterSpacing: 0.8)),
      ),
    ]);
    final name = Text(city.city,
        maxLines: 1, overflow: TextOverflow.ellipsis,
        style: (wide ? T.body : T.body2).copyWith(fontWeight: FontWeight.w700, color: C.text, height: 1.2));
    final about = Text(city.about,
        key: Key('world-clock-about-${city.id}'), maxLines: 2, overflow: TextOverflow.ellipsis,
        style: T.tiny.copyWith(color: C.text2, height: 1.35, fontSize: 10.5));
    final when = Text('${_dayLine(l)} · ${differenceLabel(time.offset, home.offset)}',
        key: Key('world-clock-diff-${city.id}'), maxLines: 1, overflow: TextOverflow.ellipsis,
        style: T.small.copyWith(color: C.text3));

    return InkWell(
      key: Key('world-clock-card-${city.id}'),
      borderRadius: BorderRadius.circular(Sz.rCard),
      onTap: () => _detail(context),
      child: Container(
        padding: EdgeInsets.fromLTRB(14, wide ? 15 : 10, 10, wide ? 17 : 12),
        decoration: BoxDecoration(
          // BI26121329: no gradient inside the country cards.
          color: C.surface,
          border: Border.all(color: c.withValues(alpha: 0.3)),
          borderRadius: BorderRadius.circular(Sz.rCard),
        ),
        child: wide
            ? Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 110, maxWidth: 150),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    pill,
                    const SizedBox(height: 6),
                    clock,
                  ]),
                ),
                Container(width: 1, height: 66, margin: const EdgeInsets.symmetric(horizontal: 14), color: c.withValues(alpha: 0.25)),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    country,
                    const SizedBox(height: 2),
                    name,
                    const SizedBox(height: 3),
                    about,
                    const SizedBox(height: 4),
                    when,
                  ]),
                ),
                const SizedBox(width: 8),
                SizedBox(width: 78, height: 66, child: CountryMap(cityId: city.id, color: worldMapColor)),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Align(alignment: Alignment.topLeft, child: pill)),
                  SizedBox(width: 56, height: 36, child: CountryMap(cityId: city.id, color: worldMapColor)),
                ]),
                const SizedBox(height: 4),
                clock,
                const SizedBox(height: 8),
                country,
                const SizedBox(height: 2),
                name,
                const SizedBox(height: 3),
                about,
                const SizedBox(height: 3),
                when,
              ]),
      ),
    );
  }

  void _detail(BuildContext context) {
    final city = time.city;
    final c = worldClockColor(city);
    final l = time.local;
    Widget row(String k, String v) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 110, child: Text(k, style: T.small.copyWith(color: C.text3))),
            Expanded(child: Text(v, style: T.body2.copyWith(color: C.text))),
          ]),
        );
    showCenteredCard<void>(
      context: context,
      backgroundColor: C.bgRaised,
      builder: (ctx) => Padding(
        key: Key('world-clock-detail-${city.id}'),
        padding: const EdgeInsets.fromLTRB(18, 20, 18, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              height: 150,
              color: C.surface,
              child: CountryMap(cityId: city.id, color: worldMapColor, span: 26),
            ),
          ),
          const SizedBox(height: 12),
          Text(city.country.toUpperCase(), style: T.label.copyWith(color: c, letterSpacing: 0.8)),
          const SizedBox(height: 2),
          Text(city.city, style: T.title),
          const SizedBox(height: 8),
          Text(city.about, style: T.body2.copyWith(color: C.text2)),
          const SizedBox(height: 14),
          row('Local time', '${_two(l.hour)}:${_two(l.minute)} on ${_dayLine(l)}'),
          row('Time zone', '${time.abbreviation} (${time.dst ? 'summer time' : city.std == city.summer ? 'no summer time' : 'standard time'})'),
          row('Offset', '${time.utcLabel} (GMT ${time.utcLabel.substring(3).isEmpty ? '+0' : time.utcLabel.substring(3)})'),
          row('From Nairobi', differenceLabel(time.offset, home.offset)),
          row('Zone name', city.zone),
          row('Daylight', time.isDay ? 'Day (06:00 to 18:00 local)' : 'Night'),
        ]),
      ),
    );
  }
}

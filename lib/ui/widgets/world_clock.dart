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
import 'time_converter.dart' show ConvertTimeButton;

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
        value = ids.take(3).toList();
      }
    } catch (_) {}
  }

  Future<void> set(AppDb db, List<String> ids) async {
    value = ids.take(3).toList();
    try {
      await db.putSnapshot(_key, value);
    } catch (_) {}
  }

  bool has(String id) => value.contains(id);

  /// BI26122701: pins go on the end, so the list reads in the order pinned. [drop] makes room when three are held.
  Future<void> pin(AppDb db, String id, {String? drop}) => set(db, [...value.where((x) => x != drop && x != id), id]);

  Future<void> unpin(AppDb db, String id) => set(db, value.where((x) => x != id).toList());

  List<WorldCity> get cities => [for (final id in value) ...worldCities.where((c) => c.id == id)];
}

/// BI26122701: pin or unpin from the tile itself. With three held, a fourth asks which one it replaces.
Future<void> toggleWorldClockPin(BuildContext context, WorldCity city) async {
  final db = AppScope.of(context).db;
  final pins = WorldClockPins.instance;
  if (pins.has(city.id)) return pins.unpin(db, city.id);
  if (pins.value.length < 3) return pins.pin(db, city.id);
  final drop = await showCenteredCard<String>(
    context: context,
    backgroundColor: C.bgRaised,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Text('Replace which with ${city.city}?', style: T.title),
        ),
        for (final c in pins.cities)
          ListTile(
            key: Key('replace-pin-${c.id}'),
            title: Text(c.city, style: T.w600(T.body2)),
            onTap: () => Navigator.pop(ctx, c.id),
          ),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (drop != null) await pins.pin(db, city.id, drop: drop);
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
                onPressed: () async {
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
              Expanded(child: Text('WORLD CLOCK', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.label.copyWith(color: C.text3, letterSpacing: 0.9, fontSize: 10))),
              const SizedBox(width: 8),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text('Nairobi ${home.local.hour}:${_two(home.local.minute)}', style: T.small.copyWith(color: C.text3)),
                ),
              ),
              const SizedBox(width: 8),
              ConvertTimeButton(key: const Key('world-clock-convert'), now: widget.now),
              InkWell(
                key: const Key('world-clock-pin'),
                customBorder: const CircleBorder(),
                onTap: () => pickWorldClockPins(context),
                child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.push_pin_outlined, size: 15, color: C.text3)),
              ),
            ]),
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (var i = 0; i < main.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: WorldClockCard(key: Key('world-clock-strip-${main[i].id}'), time: cityTimeAt(main[i], now), home: home, onTap: () => showAllWorldClocks(context, now: widget.now))),
              ],
            ]),
          ]),
        ),
      ),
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
    final services = AppScope.maybeOf(context);
    if (services != null) WorldClockPins.instance.load(services.db);
    return ValueListenableBuilder<List<String>>(
      valueListenable: WorldClockPins.instance,
      builder: (context, _, _) => _section(context, now, home, WorldClockPins.instance.cities),
    );
  }

  Widget _section(BuildContext context, DateTime now, CityTime home, List<WorldCity> main) {
    return Column(
      key: const Key('world-clock'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          const Expanded(child: SectionLabel('World clock')),
          Text('Nairobi ${home.local.hour}:${_two(home.local.minute)} ${home.abbreviation}',
              key: const Key('world-clock-home'), style: T.small.copyWith(color: C.text3)),
          TextButton(
            key: const Key('world-clock-all'),
            onPressed: () => _allSheet(context),
            child: Text('All ${worldCities.length}'),
          ),
        ]),
        _ClockGrid(cities: main, now: now, home: home),
      ],
    );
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
  Widget build(BuildContext context) => ValueListenableBuilder<List<String>>(
        valueListenable: WorldClockPins.instance,
        builder: (context, _, _) => _list(context),
      );

  Widget _list(BuildContext context) {
    final now = (widget.now ?? DateTime.now)();
    final home = cityTimeAt(homeCity, now);
    final pins = WorldClockPins.instance;
    const groups = [
      ('main', 'Working markets'),
      ('next', 'South Africa and Estonia'),
      ('markets', 'The rest of the ten markets'),
      ('europe', 'France'),
    ];
    final children = <Widget>[
      Row(children: [
        Expanded(child: Text('World clock', style: T.title)),
        ConvertTimeButton(key: const Key('all-clocks-convert'), now: widget.now),
      ]),
      const SizedBox(height: 4),
      Text('Live local time, measured from Nairobi (${home.abbreviation}, ${home.utcLabel}).',
          style: T.small.copyWith(color: C.text3)),
    ];
    if (pins.value.isNotEmpty) {
      children.add(const SizedBox(height: 14));
      children.add(const SectionLabel('Pinned'));
      children.add(_ClockGrid(cities: pins.cities, now: now, home: home));
    }
    for (final (g, label) in groups) {
      final cities = worldCities.where((c) => c.group == g && !pins.has(c.id)).toList();
      if (cities.isEmpty) continue;
      children.add(const SizedBox(height: 14));
      children.add(SectionLabel(label));
      children.add(_ClockGrid(cities: cities, now: now, home: home));
    }
    return ListView(
      key: const Key('world-clock-all-list'),
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: children,
    );
  }
}

/// Cards three across, or two when his text is large.
class _ClockGrid extends StatelessWidget {
  const _ClockGrid({required this.cities, required this.now, required this.home});
  final List<WorldCity> cities;
  final DateTime now;
  final CityTime home;

  @override
  Widget build(BuildContext context) {
    final across = MediaQuery.textScalerOf(context).scale(10) > 13 ? 2 : 3;
    return Column(children: [
      for (var r = 0; r < cities.length; r += across)
        Padding(
          padding: EdgeInsets.only(top: r == 0 ? 0 : 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (var i = r; i < r + across; i++) ...[
              if (i > r) const SizedBox(width: 8),
              Expanded(child: i < cities.length ? WorldClockCard(time: cityTimeAt(cities[i], now), home: home) : const SizedBox()),
            ],
          ]),
        ),
    ]);
  }
}

/// BI26121607: one city, to Sconl's own drawing (16 Dec 2026, note nhp4gsildtm). The flag fills the top left corner with
/// no gap and one rounded inner corner; the country's map fills the rest of the upper half; then the city,
/// the time, and how far it is from Nairobi beside the zone. A tap opens the full detail unless [onTap] says otherwise.
class WorldClockCard extends StatelessWidget {
  const WorldClockCard({super.key, required this.time, required this.home, this.onTap});

  final CityTime time;
  final CityTime home;
  final VoidCallback? onTap;

  /// "+1h", "−2h", "+30m", "+0h" for the same time.
  static String shortDifference(Duration d) {
    final m = d.inMinutes.abs();
    final h = m ~/ 60, r = m % 60;
    return '${d.isNegative ? '−' : '+'}${h == 0 && r > 0 ? '' : '${h}h'}${r == 0 ? '' : '${r}m'}';
  }

  @override
  Widget build(BuildContext context) {
    final city = time.city;
    final c = worldClockColor(city);
    final l = time.local;
    final clock = '${l.hour}:${_two(l.minute)}';
    const radius = Radius.circular(Sz.rCard);
    // Each line keeps its height when a long word shrinks to fit, so cards side by side stay level.
    Widget line(String s, TextStyle style, {Key? key}) => SizedBox(
          height: MediaQuery.textScalerOf(context).scale(style.fontSize!) * 1.2,
          child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(s, key: key, maxLines: 1, style: style.copyWith(height: 1.2))),
        );
    final pinnable = city.id != homeCity.id && AppScope.maybeOf(context) != null;
    final pinned = WorldClockPins.instance.has(city.id);
    final card = Semantics(
      button: true,
      label: '${city.city}, $clock, ${differenceLabel(time.offset, home.offset)}',
      onTap: onTap ?? () => _detail(context),
      excludeSemantics: true,
      child: Material(
        color: C.surface,
        clipBehavior: Clip.antiAlias,
        borderRadius: const BorderRadius.all(radius),
        child: InkWell(
          key: Key('world-clock-card-${city.id}'),
          onTap: onTap ?? () => _detail(context),
          onLongPress: pinnable ? () => toggleWorldClockPin(context, city) : null,
          child: Container(
            foregroundDecoration: BoxDecoration(borderRadius: const BorderRadius.all(radius), border: Border.all(color: C.border)),
            child: LayoutBuilder(builder: (context, box) {
              final w = box.maxWidth;
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                  height: w * 0.54,
                  child: Stack(children: [
                    Positioned.fill(
                      child: ClipRect(child: CountryMap(cityId: city.id, color: worldMapColor, span: _mapSpan[city.id] ?? 18, shift: const Offset(0.13, 0.08))),
                    ),
                    Positioned(
                      left: 0,
                      top: 0,
                      width: w * 0.42,
                      height: w * 0.25,
                      child: ClipRRect(
                        borderRadius: const BorderRadius.only(bottomRight: radius),
                        child: Image.asset('assets/flags/${city.id}.png',
                            key: Key('world-clock-flag-${city.id}'), fit: BoxFit.cover, alignment: _flagFocus[city.id] ?? Alignment.center, filterQuality: FilterQuality.medium),
                      ),
                    ),
                  ]),
                ),
                const SizedBox(height: 9),
                Padding(
                  padding: EdgeInsets.fromLTRB(w * 0.1, 1, 6, 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    line(city.city, T.small.copyWith(color: c, fontWeight: FontWeight.w700)),
                    line(clock, T.headline.copyWith(fontSize: 24, fontWeight: FontWeight.w800, color: C.text, letterSpacing: -0.3, fontFeatures: const [FontFeature.tabularFigures()]),
                        key: Key('world-clock-time-${city.id}')),
                    line('${shortDifference(time.offset - home.offset)}  ${time.abbreviation}', T.tiny.copyWith(color: C.text2), key: Key('world-clock-diff-${city.id}')),
                  ]),
                ),
              ]);
            }),
          ),
        ),
      ),
    );
    if (!pinnable) return card;
    return Stack(children: [
      card,
      Positioned(
        right: 0,
        top: 0,
        child: Tooltip(
          message: pinned ? 'Unpin ${city.city}' : 'Pin ${city.city}',
          child: InkWell(
            key: Key('world-clock-pin-${city.id}'),
            customBorder: const CircleBorder(),
            onTap: () => toggleWorldClockPin(context, city),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Icon(pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined, size: 14, color: pinned ? C.text : C.text3),
            ),
          ),
        ),
      ),
    ]);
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
          row('Local time', '${l.hour}:${_two(l.minute)} on ${_dayLine(l)}'),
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

/// Flags whose mark sits at the hoist keep that side when the wide ones are trimmed to the corner.
const _flagFocus = <String, Alignment>{
  'dubai': Alignment.centerLeft,
  'kuwait': Alignment.centerLeft,
  'doha': Alignment.centerLeft,
  'johannesburg': Alignment.centerLeft,
  'istanbul': Alignment.centerLeft,
  'athens': Alignment.topLeft,
};

/// Countries too small to see at the usual width are drawn closer.
const _mapSpan = <String, double>{'kuwait': 9, 'doha': 7};

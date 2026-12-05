/// BI26120101: iSignal's world clock, laid out like the key dates grid: the three working markets as the main view
/// (one wide card, two side by side), and "All 13" for the rest in the same grid. Ticks every second; works offline.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../../util/world_clock.dart';
import 'centered_card.dart';
import 'common.dart';

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _two(int n) => n.toString().padLeft(2, '0');
String _dayLine(DateTime d) => '${_weekdays[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';

/// One colour per group, so the main markets read first.
Color worldClockColor(WorldCity c) {
  switch (c.group) {
    case 'main':
      return C.amber;
    case 'next':
      return C.cyan;
    case 'europe':
      return C.violet;
    default:
      return C.blue;
  }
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
    final main = worldCities.where((c) => c.group == 'main').toList();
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

  void _allSheet(BuildContext context) {
    showCenteredCard<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.bgRaised,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
          child: _AllClocks(now: widget.now),
        ),
      ),
    );
  }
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
      borderRadius: BorderRadius.circular(16),
      onTap: () => _detail(context),
      child: Container(
        padding: EdgeInsets.fromLTRB(14, wide ? 15 : 10, 10, wide ? 17 : 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [c.withValues(alpha: 0.12), c.withValues(alpha: 0.03)],
          ),
          border: Border.all(color: c.withValues(alpha: 0.3)),
          borderRadius: BorderRadius.circular(16),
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
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                pill,
                const SizedBox(height: 6),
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
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 22),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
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

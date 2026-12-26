/// BI26112930: the one dashboard layout every space wears, in the iSpark style.
///
/// Sconl, 29 Nov 2026: a square card on the left for the one metric that matters most in the space, two rows beside it
/// on the right, then a strip of three stats under both (QSail's count-up numbers, a thin line between them), then
/// large cards (the last 30 days and the like), each followed by a row of two smaller ones. Every card with somewhere
/// to go opens it, or opens its detail in a sheet. Tints are kept soft (Sconl, 29 Nov 2026: "a little more muted"). Numbers count up and cards rise in, softly, once.
library;

import 'package:flutter/material.dart';
import 'package:isconl/ui/widgets/centered_card.dart';
import 'package:kit_ui/kit_ui.dart' show KitTile;
import '../privacy_veil.dart';

import '../../../data/tile_layouts.dart';
import '../../../theme.dart';
import '../app_tiles.dart';

/// A number that counts up when it first shows and when it changes.
class DashCountUp extends StatelessWidget {
  const DashCountUp(this.value, {super.key, required this.format, this.style, this.ms = 900});
  final double value;
  final String Function(double) format;
  final TextStyle? style;
  final int ms;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value),
        duration: Duration(milliseconds: ms),
        curve: Curves.easeOutCubic,
        // BI26121503: inside a private space the figure veils itself, the card around it stays readable.
        builder: (_, v, _) => VeilValue(child: Text(format(v), maxLines: 1, overflow: TextOverflow.fade, softWrap: false, style: style)),
      );
}

String dashInt(double v) => '${v.round()}';

/// Minutes as "45m" or "2h 5m".
String dashMins(double m) {
  final r = m.round();
  if (r < 60) return '${r}m';
  return r % 60 == 0 ? '${r ~/ 60}h' : '${r ~/ 60}h ${r % 60}m';
}

/// Seconds as minutes ("2h 5m"), or seconds under a minute.
String dashSecs(double s) => s < 60 ? '${s.round()}s' : dashMins(s / 60);

String dashCompact(double v) {
  final n = v.round();
  if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
  if (n >= 10000) return '${(n / 1000).round()}k';
  if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}k';
  return '$n';
}

/// Relative change of [now] against [before], or null when there is nothing to compare.
double? dashChange(num now, num before) => before <= 0 ? null : (now - before) / before;

/// One number on a dashboard.
class DashStat {
  const DashStat({
    required this.label,
    required this.value,
    this.format = dashInt,
    this.sub,
    this.icon,
    this.color = C.greenBright,
    this.delta,
    this.onTap,
    this.detail,
  });

  final String label;
  final double value;
  final String Function(double) format;
  final String? sub;
  final IconData? icon;
  final Color color;
  final double? delta;

  /// Where a tap goes. When null and [detail] is set, a tap opens [detail] in a sheet.
  final VoidCallback? onTap;
  final WidgetBuilder? detail;
}

/// The hero: one metric, with a second one beneath it (today and streak, merged).
class DashHero {
  const DashHero({required this.main, this.second, this.footer});
  final DashStat main;
  final DashStat? second;

  /// A small line or mark at the bottom of the square (a sparkline, a ring).
  final Widget? footer;
}

/// A large card and the two small stats that follow it.
class DashBlock {
  const DashBlock({required this.title, this.caption, required this.child, this.accent = C.greenBright, this.pair = const [], this.onTap, this.detail, this.section, this.lead = false});
  final String title;

  /// BI26122358 (Sconl, 23 Dec 2026: "consider hierarchy of information and importance... they have to be useful to
  /// me and actionable"): a block that asks something of him (what waits on him, what is overdue) is drawn first,
  /// above the figures, so the screen opens on what to act on.
  final bool lead;

  /// BI26121325: a quiet section head drawn above this block (iSpark's "Rhythm", "Progress"). When no block of a
  /// dashboard names one, its blocks sit under one "In depth" head.
  final String? section;
  final String? caption;
  final Widget child;
  final Color accent;
  final List<DashStat> pair;
  final VoidCallback? onTap;
  final WidgetBuilder? detail;
}

/// Opens [builder] in a bottom sheet titled [title].
Future<void> showDashDetail(BuildContext context, String title, WidgetBuilder builder) => showCenteredCard<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.bgRaised,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        minChildSize: 0.35,
        maxChildSize: 0.92,
        builder: (ctx, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          children: [
            Text(title, style: T.title),
            const SizedBox(height: 12),
            builder(ctx),
          ],
        ),
      ),
    );

VoidCallback? _tapOf(BuildContext context, String title, VoidCallback? onTap, WidgetBuilder? detail) =>
    onTap ?? (detail == null ? null : () => showDashDetail(context, title, detail));

/// BI26121325: a quiet section head on an overview, the iSpark style shared by every dashboard.
class DashSection extends StatelessWidget {
  const DashSection(this.title, {super.key, this.first = false});
  final String title;
  final bool first;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(2, first ? 4 : 12, 2, 10),
        child: Text(title, style: T.title.copyWith(fontSize: 15, color: C.text2)),
      );
}

/// BI26122358 (Sconl, 23 Dec 2026: "vary the overview layouts so that they don't all look the same"): the shape of the
/// figures at the top. [square] is the iSpark square with two rows beside it; [mirror] puts the square on the right;
/// [banner] lays the main figure across the width with the two side figures side by side under it.
enum DashLayout { square, mirror, banner }

class SpaceDashboard extends StatelessWidget {
  const SpaceDashboard({super.key, required this.hero, required this.side, required this.tri, this.blocks = const [], this.top, this.glance = 'At a glance', this.beforeTri, this.layout = DashLayout.square, this.page});

  /// BI26122411: the name its arrangement is kept under; its own key when not given.
  final String? page;

  final DashLayout layout;

  /// BI26121325 (Sconl, 13 Dec 2026: "I love how the ispark overview is organized with labels for the sections such
  /// as at a glance, progress, rhythm... Have this applied to all overview views"): the head above the grid. Null
  /// draws none (a view that heads its own sections).
  final String? glance;

  final DashHero hero;

  /// The two rows beside the square.
  final List<DashStat> side;

  /// The three stats under both.
  final List<DashStat> tri;
  final List<DashBlock> blocks;

  /// Something above the grid (a live "now" line).
  final Widget? top;

  /// BI26121329: something between the square and the three-stat strip (iSignal's key dates, above the weather).
  final Widget? beforeTri;

  Widget _square({required bool mirror}) => LayoutBuilder(builder: (context, c) {
        // BI26121104: a little more air between the hero and its side cards, app-wide.
        const gap = Sz.gap;
        final half = (c.maxWidth - gap) / 2;
        // Large text needs a taller square, or its last line falls off the card.
        final square = half.clamp(140.0, 320.0) * (MediaQuery.textScalerOf(context).scale(10) / 10).clamp(1.0, 1.5);
        final rowH = (square - gap) / 2;
        final rows = Expanded(
          child: Column(children: [
            for (var k = 0; k < 2; k++) ...[
              if (k == 1) const SizedBox(height: gap),
              SizedBox(height: rowH, child: k < side.length ? DashStatCard(stat: side[k]) : const SizedBox()),
            ],
          ]),
        );
        final sq = SizedBox(width: half, child: _HeroCard(hero: hero));
        return SizedBox(
          height: square,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: mirror ? [rows, const SizedBox(width: gap), sq] : [sq, const SizedBox(width: gap), rows]),
        );
      });

  Widget _banner() => Column(key: const Key('dash-banner'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: 172, child: _HeroCard(hero: hero)),
        if (side.isNotEmpty) ...[
          const SizedBox(height: Sz.gap),
          SizedBox(
            height: 92,
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var k = 0; k < side.length && k < 2; k++) ...[
                if (k == 1) const SizedBox(width: Sz.gap),
                Expanded(child: DashStatCard(stat: side[k])),
              ],
            ]),
          ),
        ],
      ]);

  @override
  Widget build(BuildContext context) {
    var i = 0;
    Widget rise(Widget w) => _Rise(order: i++, child: w);
    final deep = blocks.where((b) => !b.lead).toList();
    final leads = blocks.where((b) => b.lead).toList();
    final anyNamed = deep.any((b) => b.section != null);
    KitTile block(DashBlock b, {Widget? heading}) => KitTile(
          id: TileLayouts.slug(b.title),
          name: b.title,
          pinned: b.lead,
          heading: heading,
          onOpen: _tapOf(context, b.title, b.onTap, b.detail) ?? () => showDashDetail(context, b.title, (_) => b.child),
          child: rise(b.pair.isEmpty
              ? DashLargeCard(block: b, flush: true)
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  DashLargeCard(block: b, flush: true),
                  const SizedBox(height: Sz.cardGap),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (var k = 0; k < b.pair.length && k < 2; k++) ...[
                      if (k == 1) const SizedBox(width: Sz.gap),
                      Expanded(child: SizedBox(height: 92, child: DashStatCard(stat: b.pair[k]))),
                    ],
                    if (b.pair.length == 1) const Expanded(child: SizedBox()),
                  ]),
                ])),
        );
    // The figures keep their own shape: they move and can be saved, but take no other size.
    KitTile own(String id, String name, Widget w, {Widget? heading}) => KitTile(id: id, name: name, sizes: const [], heading: heading, child: rise(w));
    final k = key;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (glance != null) DashSection(glance!, first: true),
        if (top != null) rise(Padding(padding: const EdgeInsets.only(bottom: Sz.cardGap), child: top)),
        AppTiles(
          page: TileLayouts.slug(page ?? (k is ValueKey<String> ? k.value : hero.main.label)),
          tiles: [
            for (final (n, b) in leads.indexed)
              block(b, heading: b.section == null ? null : DashSection(b.section!, first: glance == null && n == 0)),
            own('figures', hero.main.label, layout == DashLayout.banner ? _banner() : _square(mirror: layout == DashLayout.mirror),
                heading: leads.isNotEmpty && glance != null ? const DashSection('The figures') : null),
            if (beforeTri != null) own('between', 'Key dates', beforeTri!),
            own('stats', tri.map((s) => s.label).join(', '), DashTriStrip(stats: tri)),
            for (final (n, b) in deep.indexed)
              block(b, heading: b.section != null ? DashSection(b.section!) : (n == 0 && glance != null && !anyNamed ? const DashSection('In depth') : null)),
          ],
        ),
      ],
    );
  }
}

/// Cards rise in once, one after another, then stay still.
class _Rise extends StatelessWidget {
  const _Rise({required this.order, required this.child});
  final int order;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 380 + (order.clamp(0, 10)) * 60),
        curve: Curves.easeOutCubic,
        builder: (_, t, child) => Opacity(
          opacity: t,
          child: Transform.translate(offset: Offset(0, (1 - t) * 12), child: child),
        ),
        child: child,
      );
}

BoxDecoration _tint(Color accent, {double a = 0.07}) => BoxDecoration(
      borderRadius: BorderRadius.circular(Sz.rCard),
      border: Border.all(color: accent.withValues(alpha: 0.22)),
      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [accent.withValues(alpha: a), C.panel]),
    );

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.hero});
  final DashHero hero;

  @override
  Widget build(BuildContext context) {
    final m = hero.main, s = hero.second;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey('dash-hero'),
        borderRadius: BorderRadius.circular(Sz.rCard),
        onTap: _tapOf(context, m.label, m.onTap, m.detail),
        child: Ink(
          decoration: _tint(m.color, a: 0.11),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (m.icon != null) ...[Icon(m.icon, size: 15, color: m.color), const SizedBox(width: 6)],
              Expanded(child: Text(m.label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: T.label.copyWith(letterSpacing: 0.9, color: C.text2))),
            ]),
            const Spacer(),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: DashCountUp(m.value, format: m.format, style: T.headline.copyWith(fontSize: 40, fontWeight: FontWeight.w800, color: C.text, height: 1.05)),
            ),
            if (m.sub != null || m.delta != null) ...[
              const SizedBox(height: 2),
              _SubLine(sub: m.sub, delta: m.delta),
            ],
            const Spacer(),
            if (s != null) ...[
              Container(height: 1, color: C.border),
              const SizedBox(height: 8),
              Row(children: [
                if (s.icon != null) ...[Icon(s.icon, size: 14, color: s.color), const SizedBox(width: 6)],
                // A long amount shrinks to fit rather than pushing its label off the card.
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 92),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: DashCountUp(s.value, format: s.format, style: T.title.copyWith(fontWeight: FontWeight.w700, color: s.color)),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(child: Text(s.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text3))),
              ]),
              if (s.sub != null) Text(s.sub!, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text3)),
            ],
            if (hero.footer != null) ...[const SizedBox(height: 6), hero.footer!],
          ]),
        ),
      ),
    );
  }
}

class _SubLine extends StatelessWidget {
  const _SubLine({this.sub, this.delta});
  final String? sub;
  final double? delta;

  @override
  Widget build(BuildContext context) => Row(children: [
        if (delta != null) ...[
          Icon(delta! >= 0 ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 11, color: delta! >= 0 ? C.green : C.red),
          Text('${(delta!.abs() * 100).round()}%', style: T.tiny.copyWith(color: delta! >= 0 ? C.green : C.red, fontWeight: FontWeight.w600)),
          const SizedBox(width: 4),
        ],
        if (sub != null) Expanded(child: Text(sub!, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text3))),
      ]);
}

/// A right-hand row, or one of the two small cards after a large one.
class DashStatCard extends StatelessWidget {
  const DashStatCard({super.key, required this.stat});
  final DashStat stat;

  @override
  Widget build(BuildContext context) {
    final s = stat;
    final tap = _tapOf(context, s.label, s.onTap, s.detail);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: tap,
        child: Ink(
          decoration: BoxDecoration(
            color: s.color.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: s.color.withValues(alpha: 0.2)),
          ),
          padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Row(children: [
              if (s.icon != null) ...[Icon(s.icon, size: 13, color: s.color), const SizedBox(width: 5)],
              Expanded(child: Text(s.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text2))),
              if (tap != null) const Icon(Icons.chevron_right_rounded, size: 14, color: C.text3),
            ]),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: DashCountUp(s.value, format: s.format, style: T.headline.copyWith(fontSize: 21, fontWeight: FontWeight.w700, color: C.text)),
            ),
            if (s.sub != null || s.delta != null) _SubLine(sub: s.sub, delta: s.delta) else const SizedBox(height: 1),
          ]),
        ),
      ),
    );
  }
}

/// Three numbers in one strip, QSail's way, with a thin line between them.
class DashTriStrip extends StatelessWidget {
  const DashTriStrip({super.key, required this.stats});
  final List<DashStat> stats;

  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('dash-tri'),
        decoration: _tint(C.green, a: 0.08).copyWith(border: Border.all(color: C.border)),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var k = 0; k < stats.length; k++) ...[
              if (k > 0) const VerticalDivider(width: 1, thickness: 0.6, indent: 12, endIndent: 12, color: C.borderMid),
              Expanded(child: _TriCell(stat: stats[k])),
            ],
          ]),
        ),
      );
}

class _TriCell extends StatelessWidget {
  const _TriCell({required this.stat});
  final DashStat stat;

  @override
  Widget build(BuildContext context) {
    final s = stat;
    return InkWell(
      onTap: _tapOf(context, s.label, s.onTap, s.detail),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: DashCountUp(s.value, format: s.format, ms: 700, style: T.headline.copyWith(fontSize: 24, fontWeight: FontWeight.w800, color: s.color)),
          ),
          Text(s.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text3)),
        ]),
      ),
    );
  }
}

/// The large card, iSpark's: an accent bar, a title in capitals, a caption, the content.
class DashLargeCard extends StatelessWidget {
  const DashLargeCard({super.key, required this.block, this.flush = false});

  /// Set in a grid that keeps its own spacing.
  final bool flush;
  final DashBlock block;

  @override
  Widget build(BuildContext context) {
    final b = block;
    final tap = _tapOf(context, b.title, b.onTap, b.detail);
    return Padding(
      padding: EdgeInsets.only(bottom: flush ? 0 : (b.pair.isEmpty ? 12 : 10)),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(Sz.rCard),
          onTap: tap,
          child: Ink(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Sz.rCard),
              border: Border.all(color: C.border),
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [b.accent.withValues(alpha: 0.045), C.panel]),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(width: 3, height: 14, decoration: BoxDecoration(color: b.accent, borderRadius: BorderRadius.circular(2))),
                const SizedBox(width: 8),
                Expanded(child: Text(b.title.toUpperCase(), style: T.label.copyWith(letterSpacing: 0.9, color: C.text2))),
                if (tap != null) const Icon(Icons.open_in_full_rounded, size: 13, color: C.text3),
              ]),
              if (b.caption != null) ...[
                const SizedBox(height: 4),
                Text(b.caption!, style: T.tiny.copyWith(color: C.text3)),
              ],
              const SizedBox(height: 12),
              b.child,
            ]),
          ),
        ),
      ),
    );
  }
}

/// Thirty (or any number of) daily bars, today in amber. Shared by the large "last 30 days" cards.
class DashBars extends StatelessWidget {
  const DashBars({super.key, required this.values, this.color = C.greenBright, this.height = 110, this.format = dashInt});
  final List<double> values;
  final Color color;
  final double height;
  final String Function(double) format;

  @override
  Widget build(BuildContext context) {
    final maxV = values.fold<double>(0, (a, b) => a > b ? a : b);
    return SizedBox(
      height: height,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < values.length; i++)
          Expanded(
            child: Tooltip(
              message: '${i == values.length - 1 ? 'today' : '${values.length - 1 - i} d ago'} · ${format(values[i])}',
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: maxV <= 0 ? 0 : values[i] / maxV),
                duration: Duration(milliseconds: 450 + i * 12),
                curve: Curves.easeOutCubic,
                builder: (_, t, _) => Container(
                  margin: const EdgeInsets.symmetric(horizontal: 1.2),
                  height: 3 + t * (height - 3),
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: i == values.length - 1
                          ? const [Color(0xFFD29922), Color(0xFFF2CC60)]
                          : [color.withValues(alpha: 0.45), color],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Labelled horizontal bars, largest first: where time goes, which destination, which kind.
class DashBreakdown extends StatelessWidget {
  const DashBreakdown({super.key, required this.items, this.format = dashInt, this.max = 6, this.colors});
  final Map<String, num> items;
  final String Function(double) format;
  final int max;
  final List<Color>? colors;

  static const _palette = [C.greenBright, Color(0xFF58A6FF), C.amber, Color(0xFFBC8CFF), C.cyan, Color(0xFFF778BA)];

  @override
  Widget build(BuildContext context) {
    final list = items.entries.where((e) => e.value > 0).toList()..sort((a, b) => b.value.compareTo(a.value));
    if (list.isEmpty) return Text('Nothing recorded yet.', style: T.small.copyWith(color: C.text3));
    final top = list.first.value.toDouble();
    final pal = colors ?? _palette;
    return Column(children: [
      for (var i = 0; i < list.length && i < max; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(list[i].key, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text2))),
              VeilText(format(list[i].value.toDouble()), style: T.monoSmall.copyWith(color: C.text2)),
            ]),
            const SizedBox(height: 4),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: top <= 0 ? 0 : list[i].value / top),
              duration: Duration(milliseconds: 500 + i * 70),
              curve: Curves.easeOutCubic,
              builder: (_, t, _) => ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(value: t, minHeight: 6, backgroundColor: C.surface, color: pal[i % pal.length]),
              ),
            ),
          ]),
        ),
    ]);
  }
}

/// A 24-hour profile, one bar per hour.
class DashHours extends StatelessWidget {
  const DashHours({super.key, required this.hours, this.color = const Color(0xFF79C0FF)});
  final List<int> hours;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(children: [
        DashBars(values: [for (final h in hours) h.toDouble()], color: color, height: 70),
        const SizedBox(height: 4),
        Row(children: [
          for (final h in const ['0', '6', '12', '18', '23'])
            Expanded(child: Text(h, style: T.tiny.copyWith(color: C.text3, fontSize: 9))),
        ]),
      ]);
}

/// The busiest hour in [hours], or null when nothing happened.
int? dashPeakHour(List<int> hours) {
  var best = -1, at = -1;
  for (var i = 0; i < hours.length; i++) {
    if (hours[i] > best) {
      best = hours[i];
      at = i;
    }
  }
  return best <= 0 ? null : at;
}

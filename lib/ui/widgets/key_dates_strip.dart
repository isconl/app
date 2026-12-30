/// BI26121211 (Sconl, 12 Dec 2026: "as we have the timezones dedicated view when we enter the space, let us have the
/// same for the key dates"). The key dates as a strip on iSignal's dashboard, drawn like the world clock strip: the
/// three most relevant counters side by side, each washed in its kind's colour, and a tap opens every date in the same
/// tile style. Picked on the phone from the cached dates, so it works offline.
library;

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../../util/key_dates.dart';
import 'centered_card.dart';

Color _tone(KeyDate k) {
  final explicit = fmt.s(k.raw['COLOR']);
  if (RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(explicit)) return Color(int.parse('FF${explicit.substring(1)}', radix: 16));
  return keyDateColor(k.kind);
}

/// The count a tile leads with: days to the next one, or days since a past one-off.
(String, String) keyDateCount(KeyDate k) {
  if (k.daysSince != null && k.daysAway > 366) return ('${k.daysSince}', 'DAYS SINCE');
  return ('${k.daysAway}', k.daysAway == 0 ? 'TODAY' : 'DAYS TO');
}

class KeyDatesStrip extends StatelessWidget {
  const KeyDatesStrip({super.key, this.dates, this.now});

  /// Test seam; the live strip reads the store's dates.
  final List<Map<String, dynamic>>? dates;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.maybeOf(context);
    if (dates != null || services == null) return _body(context, dates ?? const []);
    return ListenableBuilder(
      listenable: services.store.dates,
      builder: (context, _) => _body(context, fmt.lm(fmt.m(services.store.dates.value)['dates'])),
    );
  }

  Widget _body(BuildContext context, List<Map<String, dynamic>> all) {
    if (all.isEmpty) return const SizedBox.shrink();
    final today = now ?? DateTime.now();
    final picked = pickKeyDates(all, today, count: 3);
    return Material(
      color: C.panel,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: const Key('key-dates-strip'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => showAllKeyDatesGrid(context, all, today),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: C.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.event_note_rounded, size: 14, color: C.text3),
              const SizedBox(width: 6),
              Text('KEY DATES', style: T.label.copyWith(color: C.text3, letterSpacing: 0.9, fontSize: 10)),
              const Spacer(),
              Text('All ${all.length}', style: T.small.copyWith(color: C.text3)),
              const Icon(Icons.chevron_right_rounded, size: 16, color: C.text3),
            ]),
            const SizedBox(height: 8),
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var i = 0; i < picked.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(child: KeyDateTile(k: picked[i])),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class KeyDateTile extends StatelessWidget {
  const KeyDateTile({super.key, required this.k});
  final KeyDate k;

  @override
  Widget build(BuildContext context) {
    final c = _tone(k);
    final (count, pill) = keyDateCount(k);
    return Container(
      key: Key('key-date-tile-${k.id}'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c.withValues(alpha: 0.20), c.withValues(alpha: 0.05)],
        ),
        border: Border.all(color: c.withValues(alpha: 0.30)),
      ),
      padding: const EdgeInsets.all(8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(pill, style: T.tiny.copyWith(color: c, fontWeight: FontWeight.w800, letterSpacing: 0.6, fontSize: 9)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(count,
              style: T.headline.copyWith(fontSize: 22, fontWeight: FontWeight.w800, height: 1.15, fontFeatures: const [FontFeature.tabularFigures()])),
        ),
        const SizedBox(height: 2),
        Text(k.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: c, fontWeight: FontWeight.w700)),
        Text('${k.dayMonth()} · ${k.what}', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text3)),
      ]),
    );
  }
}

/// Every key date in the strip's tile style, three to a row, soonest first.
void showAllKeyDatesGrid(BuildContext context, List<Map<String, dynamic>> dates, DateTime today) {
  final all = pickKeyDates(dates, today, count: dates.length);
  showCenteredCard<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.bgRaised,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
        child: ListView(
          key: const Key('key-dates-grid'),
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
          children: [
            Text('Key dates', style: T.title),
            const SizedBox(height: 10),
            for (var r = 0; r < all.length; r += 3) ...[
              if (r > 0) const SizedBox(height: 8),
              IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (var i = r; i < r + 3; i++) ...[
                    if (i > r) const SizedBox(width: 8),
                    Expanded(child: i < all.length ? KeyDateTile(k: all[i]) : const SizedBox()),
                  ],
                ]),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

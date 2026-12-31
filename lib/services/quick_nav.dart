/// BI26121213 (Sconl, 12 Dec 2026): "just below the day's revenue actions, I would like a card, with a clickable
/// selection if navigations to the most common places I visit within the isconl app, just two rows, about 5 to 8
/// labels ... the selection and order of the labels is to be algorithmic ... adaptive and work offline".
///
/// The app already counts every space and rail view opened (Analytics `tab.open:<space>/<tab>`, per day, on the phone
/// and merged from other phones). This ranks those visits: each day's opens count, halved for every week of age, so a
/// view used a lot this week outranks one used a lot a month ago. Nothing leaves the phone; it works offline. When
/// abacus serves a ranking (BI26121229), its order replaces this one.
library;

import 'dart:math' as math;

/// One quick way in: a space and one of its views, and how strongly it ranks.
class QuickNavItem {
  const QuickNavItem({required this.space, required this.tab, required this.score});
  final String space, tab;
  final double score;

  String label(Map<String, String> titles) {
    final s = titles[space] ?? (space.isEmpty ? space : space[0].toUpperCase() + space.substring(1));
    return tab == 'Overview' ? s : '$s $tab';
  }
}

/// Spaces never offered: the hub is where the card sits.
const quickNavSkip = {'hub'};

/// [days] is oldest first, each a map of `tab.open:<space>/<tab>` (or any key) to that day's count; the last is today.
///
/// BI26121520 (Sconl, 15 Dec 2026: "tracks the time spent in a view, not just the number of opens ... prioritize and
/// rank based on actual time spent on a view"): [seconds] (same days, `tab.time:<space>/<tab>` seconds) now leads.
/// Each minute on screen scores 1; each open adds only [openWeight], so a view opened in passing ranks below one he
/// actually stays in. Without timers (older days) opens still rank.
List<QuickNavItem> rankQuickNav(
  List<Map<String, int>> days, {
  List<Map<String, int>> seconds = const [],
  int max = 8,
  double halfLifeDays = 7,
  double openWeight = 0.25,
  Set<String> skip = quickNavSkip,
}) {
  final score = <String, double>{};
  void add(Map<String, int> day, String prefix, double weight, double per) {
    day.forEach((k, v) {
      if (!k.startsWith(prefix) || v <= 0) return;
      final id = k.substring(prefix.length);
      final slash = id.indexOf('/');
      if (slash <= 0 || slash == id.length - 1) return;
      if (skip.contains(id.substring(0, slash))) return;
      score[id] = (score[id] ?? 0) + v * per * weight;
    });
  }

  final timed = seconds.any((d) => d.keys.any((k) => k.startsWith('tab.time:')));
  for (var i = 0; i < days.length; i++) {
    final age = days.length - 1 - i;
    final weight = math.pow(0.5, age / halfLifeDays).toDouble();
    add(days[i], 'tab.open:', weight, timed ? openWeight : 1);
  }
  for (var i = 0; i < seconds.length; i++) {
    final age = seconds.length - 1 - i;
    final weight = math.pow(0.5, age / halfLifeDays).toDouble();
    add(seconds[i], 'tab.time:', weight, 1 / 60);
  }
  final ranked = score.entries.toList()
    ..sort((a, b) {
      final c = b.value.compareTo(a.value);
      return c != 0 ? c : a.key.compareTo(b.key);
    });
  return [
    for (final e in ranked.take(max))
      QuickNavItem(space: e.key.substring(0, e.key.indexOf('/')), tab: e.key.substring(e.key.indexOf('/') + 1), score: e.value),
  ];
}

/// Before there is any history, a sensible first set.
const quickNavStarters = <(String, String)>[
  ('study', 'Tracks'),
  ('calendar', 'Overview'),
  ('rhythm', 'Overview'),
  ('ledger', 'Overview'),
  ('inbox', 'Overview'),
  ('slate', 'Overview'),
];

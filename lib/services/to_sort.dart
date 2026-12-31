/// BI26121326 (Sconl, 13 Dec 2026): "a categorization and labeling feature for messages of cash moves that are
/// unclear... categorize every expense or income, to the last cent", and "automatically sorting the expenses, and
/// assigning the envelope".
///
/// Unsorted movements are grouped by who they were with, and each group carries the envelope his own past choices
/// point to, with how sure that is. Works on what the phone already holds, so it needs no network. Pure, so it is
/// tested.
library;

/// A movement is unsorted when it has no category, or only a placeholder one (`other`, `uncategorised`, `review`).
bool isUnsorted(String category) {
  final c = category.trim().toLowerCase();
  return c.isEmpty || c == '-' || c == 'other' || c == 'misc' || c.startsWith('uncategor') || c.contains('review');
}

/// Who a movement is with, as one string: the vendor when there is one, else the description without codes and digits.
String counterpartyOf(String vendor, String description) {
  final v = vendor.trim().toLowerCase();
  if (v.isNotEmpty && v != '-') return v.replaceAll(RegExp(r'\s+'), ' ');
  return description
      .toLowerCase()
      .replaceAll(RegExp(r'[a-z]*\d[a-z0-9]*'), '')
      .replaceAll(RegExp(r'[^a-z ]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// One movement as the sorter sees it.
typedef SortTx = ({String vendor, String description, String type, String category, double amount});

/// What his past choices suggest: the envelope, the share of past choices that agree (0 to 1), and how many there were.
typedef EnvelopeGuess = ({String category, double confidence, int seen});

/// The envelope a movement most likely belongs to, learned from his own past choices with the same counterparty and
/// direction. Null when he has never sorted one like it.
EnvelopeGuess? suggestEnvelope(SortTx t, Iterable<SortTx> history) {
  final who = counterpartyOf(t.vendor, t.description);
  if (who.isEmpty) return null;
  final counts = <String, int>{};
  var n = 0;
  for (final h in history) {
    if (h.type != t.type || isUnsorted(h.category)) continue;
    if (counterpartyOf(h.vendor, h.description) != who) continue;
    counts[h.category] = (counts[h.category] ?? 0) + 1;
    n++;
  }
  if (n == 0) return null;
  final best = counts.entries
      .reduce((a, b) => b.value > a.value || (b.value == a.value && b.key.compareTo(a.key) < 0) ? b : a);
  return (category: best.key, confidence: best.value / n, seen: n);
}

/// Unsorted movements with one counterparty and direction.
class ToSortGroup {
  const ToSortGroup({
    required this.who,
    required this.vendor,
    required this.category,
    required this.type,
    required this.count,
    required this.total,
    this.categories = const [],
    this.guess,
  });

  /// Every placeholder category the group's movements carry, so sorting moves all of them.
  final List<String> categories;

  /// Plain name of the counterparty.
  final String who;

  /// What the ledger holds for the group, so the change can name it (`vendor` and `category` of the review resolve).
  final String vendor, category, type;
  final int count;
  final double total;
  final EnvelopeGuess? guess;

  /// A guess good enough to apply with one tap: three or more agreeing past choices, at least 80% of them.
  bool get sure => guess != null && guess!.seen >= 3 && guess!.confidence >= 0.8;
}

/// Every unsorted group, biggest total first. Transfers between his own accounts are never asked about.
List<ToSortGroup> toSortGroups(List<SortTx> txs) {
  final groups = <String, List<SortTx>>{};
  for (final t in txs) {
    if (!isUnsorted(t.category) || t.type == 'transfer') continue;
    groups.putIfAbsent('${t.type}|${counterpartyOf(t.vendor, t.description)}', () => []).add(t);
  }
  final out = <ToSortGroup>[];
  for (final g in groups.values) {
    final first = g.first;
    out.add(ToSortGroup(
      who: first.vendor.trim().isEmpty ? counterpartyOf('', first.description) : first.vendor.trim(),
      vendor: first.vendor,
      category: first.category,
      type: first.type,
      count: g.length,
      categories: {for (final t in g) t.category}.toList(),
      total: g.fold(0.0, (s, t) => s + t.amount.abs()),
      guess: suggestEnvelope(first, txs),
    ));
  }
  out.sort((a, b) => b.total.compareTo(a.total));
  return out;
}

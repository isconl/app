/// BI26122354 (Sconl, 23 Dec 2026: "Based on my practice and all tools I build populated and the UI elegantly built out
/// in iArc, I need this to be the dashboard for all my practice, money I make through them, through all the tools").
/// The money behind iArc: income recorded in the ledger over the last twelve months, matched to the tool it came
/// through by name, then to the practice, and whatever matches neither shown as that and never guessed. One currency is
/// never added to another. Pure, so it is tested.
library;

import '../util/fmt.dart' as fmt;

/// A tool he builds and could earn through. [project] is its slate key; [words] are the names money may carry.
class PracticeTool {
  const PracticeTool(this.name, this.project, this.line, this.words, {this.live = ''});
  final String name, project, line, live;
  final List<String> words;
}

const practiceTools = [
  PracticeTool('QSail', 'sail', 'Websites for a business', ['qsail', 'sail', 'website'], live: 'https://sail.qprow.com/app'),
  PracticeTool('QDeck', 'deck', 'Documents, decks and reviews', ['qdeck', 'deck'], live: 'https://deck.qprow.com/app'),
  PracticeTool('QTide', 'tide', 'Conversations that become clients', ['qtide', 'tide'], live: 'https://tide.qprow.com/'),
  PracticeTool('QMint', 'fiscus', 'Get paid and keep the books', ['qmint', 'qbill', 'qfloat', 'float', 'fiscus']),
  PracticeTool('Cove', 'cove', 'Shops', ['cove'], live: 'https://cove.qprow.com/'),
  PracticeTool('Beau', 'beau', 'Gifts, events and hosting', ['beau', 'wishbox', 'fanfare', 'empress'], live: 'https://beau.qprow.com/'),
  PracticeTool('Aria', 'aria', 'Courses and video', ['aria'], live: 'https://aria.qprow.com/app'),
  PracticeTool('xSlate', 'slate', 'Work queue and decisions', ['xslate', 'slate'], live: 'https://slate.acexoft.com/app'),
  PracticeTool('xHold', 'hold', 'Files, kept safe', ['xhold'], live: 'https://hold.acexoft.com/'),
];

const _practiceWords = ['practice', 'iarc', 'consult', 'advisory', 'diagnostic', 'judgment', 'judgement', 'architect'];

const practiceSource = 'The practice';
const otherSource = 'Other income';

bool _has(String text, String word) => RegExp('(^|[^a-z0-9])${RegExp.escape(word)}', caseSensitive: false).hasMatch(text);

/// The tool, the practice, or [otherSource]: whole-word starts only, so "aria" never matches inside another word.
String incomeSource(String text) {
  for (final t in practiceTools) {
    if (t.words.any((w) => RegExp('(^|[^a-z0-9])${RegExp.escape(w)}([^a-z0-9]|\$)', caseSensitive: false).hasMatch(text))) return t.name;
  }
  return _practiceWords.any((w) => _has(text, w)) ? practiceSource : otherSource;
}

class PracticeMoney {
  const PracticeMoney({this.currency = 'KES', this.months = const [], this.byMonth = const [], this.bySource = const {}, this.otherCurrencies = const {}, this.expected = 0, this.received = 0, this.late = const [], this.known = false});
  final String currency;

  /// The last twelve months, oldest first (yyyy-MM), with the income of each in [currency].
  final List<String> months;
  final List<double> byMonth;
  final Map<String, double> bySource;

  /// Income in any other currency over the same months, never converted.
  final Map<String, double> otherCurrencies;

  /// Income streams this month: what they should bring, what has come, and the ones past their day.
  final double expected, received;
  final List<String> late;

  /// True once the ledger has answered on this phone.
  final bool known;

  double get year => byMonth.fold(0, (a, b) => a + b);
  double get thisMonth => byMonth.isEmpty ? 0 : byMonth.last;
  double get lastMonth => byMonth.length < 2 ? 0 : byMonth[byMonth.length - 2];
  double get fromTools => bySource.entries.where((e) => e.key != practiceSource && e.key != otherSource).fold(0, (a, e) => a + e.value);
  double get fromPractice => bySource[practiceSource] ?? 0;

  /// [finance] is `/api/finance/summary`, [income] is `/api/finance/transactions?type=income`.
  static PracticeMoney from({required Object? finance, required Object? income, required DateTime now}) {
    final f = fmt.m(finance), inc = fmt.m(f['incomes']);
    final cur = fmt.s(f['currency']).isEmpty ? 'KES' : fmt.s(f['currency']);
    final months = [for (var i = 11; i >= 0; i--) DateTime(now.year, now.month - i).toIso8601String().substring(0, 7)];
    final sums = {for (final m in months) m: 0.0}, by = <String, double>{}, other = <String, double>{};
    for (final t in fmt.lm(fmt.m(income)['items'])) {
      final date = fmt.s(t['DATE']);
      final month = date.length < 7 ? '' : date.substring(0, 7);
      if (fmt.s(t['TYPE']) != 'income' || !sums.containsKey(month)) continue;
      final amount = fmt.d(t['AMOUNT']);
      final c = fmt.s(t['CURRENCY']).isEmpty ? cur : fmt.s(t['CURRENCY']);
      if (c != cur) {
        other[c] = (other[c] ?? 0) + amount;
        continue;
      }
      sums[month] = sums[month]! + amount;
      final src = incomeSource([t['CATEGORY'], t['DESCRIPTION'], t['VENDOR'], t['NOTE']].map(fmt.s).join(' '));
      by[src] = (by[src] ?? 0) + amount;
    }
    final streams = [for (final s in fmt.lm(inc['streams'])) if (const {'', 'active'}.contains(fmt.s(s['STATUS']).toLowerCase())) s];
    return PracticeMoney(
      currency: cur,
      months: months,
      byMonth: [for (final m in months) sums[m]!],
      bySource: by,
      otherCurrencies: other,
      expected: fmt.d(inc['expectedMonthly']),
      received: streams.fold(0, (a, s) => a + fmt.d(s['received'])),
      late: [for (final s in streams) if (s['overdue'] == true && fmt.d(s['received']) <= 0) fmt.s(s['NAME'])],
      known: finance is Map || income is Map,
    );
  }
}

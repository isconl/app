/// BI26122571 (Sconl, 25 Dec 2026): deck's documents as "the most elegant and aesthetic 'file manager' for documents,
/// organized well, even with a grid view, not just a generic list".
///
/// What the shelf needs to know, apart from the screen: what kind of paper a document is, how documents are grouped, and
/// his own choices (grid or list, order, grouping, pins), kept with the tile layouts so they reach his other phones.
library;

import 'package:kit_ui/kit_ui.dart';

import 'deck_docs.dart';
import 'tile_layouts.dart';

enum DeckKind {
  letter('Letter', 'Letters'),
  quotation('Quotation', 'Quotations and offers'),
  invoice('Invoice', 'Invoices'),
  agreement('Agreement', 'Agreements and terms'),
  review('Review', 'Reviews and reports'),
  onePager('One-pager', 'One-pagers and briefs'),
  guide('Guide', 'Guides and training'),
  catalogue('Catalogue', 'Catalogues'),
  notes('Notes', 'Notes and interviews'),
  document('Document', 'Other documents');

  const DeckKind(this.label, this.plural);
  final String label, plural;
}

/// Most specific first: an "offer catalogue" is a catalogue, an "interview guide" a guide.
final _words = <(DeckKind, RegExp)>[
  for (final (k, w) in const [
    (DeckKind.invoice, 'invoice|receipt|pro ?forma'),
    (DeckKind.catalogue, 'catalogue|catalog'),
    (DeckKind.agreement, 'agreement|contract|terms|nda|policy|policies'),
    (DeckKind.guide, 'guide|manual|playbook|handbook|how to|training|onboarding|drill'),
    (DeckKind.quotation, 'quotation|quote|offer|price list|pricing'),
    (DeckKind.letter, 'letter|memo'),
    (DeckKind.review, 'review|report|retrospective|audit|weekly work'),
    (DeckKind.onePager, 'one[- ]pager|brief|summary|overview|profile'),
    (DeckKind.notes, 'notes?|minutes|interview|candidate|research'),
  ])
    (k, RegExp('\\b(?:$w)s?\\b')),
];

/// deck names the kind of only a few documents, so its word comes first, then the title's, then the folder's.
DeckKind deckKindOf(DeckDoc d) {
  for (final said in [d.kind.replaceAll('-', ' '), d.title, d.folder]) {
    final s = said.toLowerCase();
    if (s.isEmpty) continue;
    for (final (k, r) in _words) {
      if (r.hasMatch(s)) return k;
    }
  }
  return DeckKind.document;
}

enum DeckGrouping {
  month('Month'),
  kind('Kind'),
  space('Space'),
  none('No groups');

  const DeckGrouping(this.label);
  final String label;
}

class DeckShelfPrefs {
  const DeckShelfPrefs({this.list = false, this.byTitle = false, this.group = DeckGrouping.month});
  final bool list, byTitle;
  final DeckGrouping group;

  DeckShelfPrefs copyWith({bool? list, bool? byTitle, DeckGrouping? group}) =>
      DeckShelfPrefs(list: list ?? this.list, byTitle: byTitle ?? this.byTitle, group: group ?? this.group);

  static const page = 'deck-view', pinsPage = 'deck-pins';

  static DeckShelfPrefs read(TileLayouts t) {
    final o = t.of(page, false).order;
    return DeckShelfPrefs(
      list: o.contains('view-list'),
      byTitle: o.contains('sort-title'),
      group: DeckGrouping.values.where((g) => o.contains('group-${g.name}')).firstOrNull ?? DeckGrouping.month,
    );
  }

  void save(TileLayouts t) => t.set(
      page,
      false,
      KitTileLayout(
        order: [list ? 'view-list' : 'view-grid', byTitle ? 'sort-title' : 'sort-newest', 'group-${group.name}'],
        at: DateTime.now().millisecondsSinceEpoch,
      ));

  static List<String> pins(TileLayouts t) => t.of(pinsPage, false).order;

  /// The newest pin leads. hub keeps up to 100 of them.
  static void togglePin(TileLayouts t, String id) {
    final now = pins(t);
    t.set(pinsPage, false,
        KitTileLayout(order: now.contains(id) ? [...now.where((x) => x != id)] : [id, ...now].take(100).toList(), at: DateTime.now().millisecondsSinceEpoch));
  }
}

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

/// The documents under their headings, each group in the order the documents came. One unnamed group when there are none:
/// by month says nothing about documents ordered by title.
List<(String, List<DeckDoc>)> deckGroups(List<DeckDoc> docs, DeckShelfPrefs p) {
  if (docs.isEmpty) return const [];
  if (p.group == DeckGrouping.none || (p.group == DeckGrouping.month && p.byTitle)) return [('', docs)];
  final out = <String, List<DeckDoc>>{};
  if (p.group == DeckGrouping.kind) {
    final by = <DeckKind, List<DeckDoc>>{};
    for (final d in docs) {
      (by[deckKindOf(d)] ??= []).add(d);
    }
    return [for (final k in DeckKind.values) if (by[k] != null) (k.plural, by[k]!)];
  }
  for (final d in docs) {
    final u = d.updated?.toLocal();
    final k = p.group == DeckGrouping.space ? (d.space.isEmpty ? 'No space' : d.space) : (u == null ? 'No date' : '${_months[u.month - 1]} ${u.year}');
    (out[k] ??= []).add(d);
  }
  return [for (final e in out.entries) (e.key, e.value)];
}

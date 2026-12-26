/// BI26122571 (Sconl, 25 Dec 2026): every document in the tenant as a shelf of pages. At the top, where he left off, what
/// he pinned and the spaces; inside a space its folders; inside a folder its documents, with the way back above them.
/// A grid of covers or a list, in his order and grouping, remembered. Nothing here changes who can open a document.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_scope.dart';
import '../../data/deck_docs.dart';
import '../../data/deck_shelf.dart';
import '../../data/tile_layouts.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../brand.dart';
import '../widgets/centered_card.dart';
import '../widgets/common.dart';
import '../widgets/deck_cover.dart';
import 'deck_doc.dart';
import 'deck_library.dart' show DeckFilterState, deckSaysText;

const _sharingLabels = {'private': 'Private', 'shared': 'Open by link'};

String _openWord(DeckDoc d) => switch (d.visibility) { 'private' => 'Private', 'public' => 'Public', _ => 'By link' };
IconData _openIcon(DeckDoc d) => switch (d.visibility) { 'private' => Icons.lock_rounded, 'public' => Icons.public_rounded, _ => Icons.link_rounded };
String _age(DeckDoc d) => d.updated == null ? '' : fmt.ago(d.updated!.toIso8601String());
String _said(DeckDoc d, bool pinned) =>
    [d.title, deckKindOf(d).label, if (d.place.isNotEmpty) d.place, d.status, d.whoCanOpen, if (_age(d).isNotEmpty) 'changed ${_age(d)}', if (pinned) 'pinned'].join(', ');

class DeckLibraryView extends StatefulWidget {
  const DeckLibraryView({super.key, required this.filter, this.base = const DeckFilter()});
  final DeckFilterState filter;

  /// What this page always narrows to: nothing on Documents, open by link on Shared.
  final DeckFilter base;

  @override
  State<DeckLibraryView> createState() => _DeckLibraryViewState();
}

class _DeckLibraryViewState extends State<DeckLibraryView> {
  bool _started = false;
  final _asked = <bool>{};
  List<String> _recent = const [];
  final _scroll = ScrollController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load(false);
    _again();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _load(bool archived) {
    if (!_asked.add(archived)) return;
    final store = AppScope.of(context).store;
    final snap = archived ? store.deckArchive : store.deckLibrary;
    snap.hydrate().then((_) => snap.refresh());
  }

  /// What was opened last, and which PDFs the phone now holds: read at the start and after each document closes.
  Future<void> _again() async {
    final db = AppScope.of(context).db;
    final v = (await db.getSnapshot(deckRecentKey))?.$1;
    await DeckCovers.instance.refresh();
    if (mounted) setState(() => _recent = [for (final x in v is List ? v : const []) '$x']);
  }

  Future<void> _open(DeckDoc d) async {
    await openDeckDoc(context, d.id, d.title);
    if (mounted) await _again();
  }

  void _go(DeckFilter f) {
    widget.filter.value = f;
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  DeckShelfPrefs get _prefs => DeckShelfPrefs.read(TileLayouts.instance);

  // ---- The cards: filter, order, one document ----

  Future<void> _filterCard() => showCenteredCard<void>(
        context: context,
        builder: (ctx) => ValueListenableBuilder(
          valueListenable: widget.filter,
          builder: (ctx, f, _) {
            Widget choice(String key, String heading, String value, Map<String, String> options, DeckFilter Function(String) to) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(heading, style: T.w600(T.small).copyWith(color: C.text2)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final e in options.entries)
                      ChoiceChip(
                        key: Key('deck-filter-$key-${e.key.isEmpty ? 'any' : e.key}'),
                        label: Text(e.value),
                        selected: value == e.key,
                        selectedColor: Brand.deck.tint(0.25),
                        onSelected: (_) => _go(to(e.key)),
                      ),
                  ]),
                  const SizedBox(height: 16),
                ]);
            return SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Show', style: T.title),
                const SizedBox(height: 14),
                choice('status', 'Status', f.status, {'': 'Any', ...sentLabels, 'archived': 'Archived'}, (v) => f.copyWith(status: v)),
                if (widget.base.sharing.isEmpty) choice('sharing', 'Who can open it', f.sharing, const {'': 'Any', ..._sharingLabels}, (v) => f.copyWith(sharing: v)),
                FilledButton(
                  key: const Key('deck-filter-done'),
                  style: FilledButton.styleFrom(backgroundColor: Brand.deck.accent, foregroundColor: Brand.deck.on),
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Done'),
                ),
              ]),
            );
          },
        ),
      );

  Future<void> _more(DeckDoc d) async {
    final pinned = DeckShelfPrefs.pins(TileLayouts.instance).contains(d.id);
    final what = await showCenteredCard<String>(
      context: context,
      builder: (ctx) {
        Widget row(String id, IconData icon, String label, {String? line, bool on = true}) => ListTile(
              key: Key('deck-do-$id'),
              enabled: on,
              leading: Icon(icon, size: 20, color: on ? Brand.deck.hi : C.text3),
              title: Text(label, style: T.body2.copyWith(color: on ? C.text : C.text3)),
              subtitle: line == null ? null : Text(line, style: T.small.copyWith(color: C.text3)),
              onTap: on ? () => Navigator.pop(ctx, id) : null,
            );
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(padding: const EdgeInsets.fromLTRB(16, 6, 16, 8), child: Text(d.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: T.w600(T.body))),
            row('open', Icons.open_in_full_rounded, 'Open'),
            row('pin', pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined, pinned ? 'Unpin' : 'Pin to the top'),
            row('link', Icons.link_rounded, 'Copy link', line: d.link.isEmpty ? 'It is private, so it has no link' : d.whoCanOpen, on: d.link.isNotEmpty),
            row('share', Icons.ios_share_rounded, 'Share as PDF'),
            row('details', Icons.info_outline_rounded, 'Details'),
          ]),
        );
      },
    );
    if (!mounted || what == null) return;
    switch (what) {
      case 'open':
        await _open(d);
      case 'pin':
        DeckShelfPrefs.togglePin(TileLayouts.instance, d.id);
      case 'link':
        await Clipboard.setData(ClipboardData(text: d.link));
        if (mounted) toast(context, 'Link copied. ${d.whoCanOpen}.');
      case 'share':
        toast(context, 'Getting the PDF.');
        await shareDeckPdf(context, d);
        if (mounted) await _again();
      case 'details':
        await _details(d);
    }
  }

  Future<void> _details(DeckDoc d) => showCenteredCard<void>(
        context: context,
        builder: (_) => SingleChildScrollView(
          key: const Key('deck-details'),
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(d.title, style: T.w600(T.body)),
            const SizedBox(height: 12),
            for (final (k, v) in [
              ('Kind', deckKindOf(d).label),
              ('Space', d.space),
              ('Folder', d.folder),
              ('Status', d.status),
              ('Who can open it', d.whoCanOpen),
              ('Version', d.version),
              ('Changed', d.updated == null ? '' : '${fmt.shortDate(d.updated!.toIso8601String())}, ${_age(d)}'),
            ])
              if (v.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(k, style: T.tiny.copyWith(color: C.text3)), Text(v, style: T.body2.copyWith(color: C.text))]),
                ),
          ]),
        ),
      );

  // ---- One document, as a page or a row ----

  /// Everything beneath a cover, at his text size.
  static double _captionHeight(BuildContext context) => 12 + MediaQuery.textScalerOf(context).scale(12) * 1.45 * 2;

  Widget _touch(DeckDoc d, bool pinned, {required Key key, required Widget child}) => Semantics(
        key: key,
        button: true,
        label: _said(d, pinned),
        excludeSemantics: true,
        onTap: () => _open(d),
        onLongPress: () => _more(d),
        onLongPressHint: 'pin, copy link, share or see details',
        child: Stack(children: [
          Positioned.fill(child: child),
          Positioned.fill(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                splashColor: Brand.deck.tint(0.2),
                highlightColor: Brand.deck.tint(0.1),
                onTap: () => _open(d),
                onLongPress: () => _more(d),
              ),
            ),
          ),
        ]),
      );

  Widget _open1(DeckDoc d, TextStyle style) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(_openIcon(d), size: 13, color: d.private ? C.text3 : C.amber),
        const SizedBox(width: 4),
        Flexible(child: Text(_openWord(d), maxLines: 1, overflow: TextOverflow.ellipsis, style: style.copyWith(color: d.private ? C.text2 : C.amber))),
      ]);

  Widget _tile(DeckDoc d, bool pinned, {String where = 'doc'}) {
    final small = T.small.copyWith(fontSize: 12, height: 1.45);
    return _touch(
      d,
      pinned,
      key: ValueKey('deck-$where-${d.id}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Stack(fit: StackFit.expand, children: [
            DeckCover(d),
            if (pinned && where != 'pin')
              Positioned(
                top: 0,
                right: 8,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(3, 5, 3, 4),
                  decoration: BoxDecoration(color: Brand.deck.lo, borderRadius: const BorderRadius.vertical(bottom: Radius.circular(4))),
                  child: const Icon(Icons.push_pin_rounded, size: 12, color: Color(0xFFF3ECDD)),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: _captionHeight(context) - 8,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(d.status, maxLines: 1, overflow: TextOverflow.ellipsis, style: small.copyWith(color: d.sent == 'pending_send' && !d.archived ? C.amber : C.text, fontWeight: FontWeight.w600)),
            // One line, so when the room runs out the age gives way and who can open it stays. A narrow cover leaves the age out.
            Text.rich(
              TextSpan(children: [
                WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: const EdgeInsets.only(right: 4), child: Icon(_openIcon(d), size: 13, color: d.private ? C.text3 : C.amber))),
                TextSpan(text: _openWord(d), style: TextStyle(color: d.private ? C.text2 : C.amber)),
                if (where == 'doc' && _age(d).isNotEmpty) TextSpan(text: ' · ${_age(d)}'),
              ]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: small.copyWith(color: C.text3),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _row(DeckDoc d, bool pinned) {
    final line = T.small.copyWith(fontSize: 12, color: C.text3);
    return Semantics(
      key: ValueKey('deck-doc-${d.id}'),
      button: true,
      label: _said(d, pinned),
      excludeSemantics: true,
      onTap: () => _open(d),
      onLongPress: () => _more(d),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _open(d),
        onLongPress: () => _more(d),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 42, height: 56, child: DeckCover(d, mini: true)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(d.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.w600(T.body2).copyWith(color: C.text, height: 1.3)),
                const SizedBox(height: 3),
                Text([deckKindOf(d).label, d.folder.isEmpty ? d.space : d.folder].where((e) => e.isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: line),
                Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  _open1(d, line),
                  Text([d.status, if (_age(d).isNotEmpty) _age(d)].join(' · '), style: line),
                ]),
              ]),
            ),
            if (pinned) Padding(padding: const EdgeInsets.only(left: 8, top: 2), child: Icon(Icons.push_pin_rounded, size: 14, color: Brand.deck.hi)),
          ]),
        ),
      ),
    );
  }

  // ---- The shelf ----

  Widget _head(String s, {int? count}) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 18, 14, 10),
        child: Row(children: [
          Flexible(child: Semantics(header: true, child: Text(s, style: T.w600(T.body2).copyWith(color: C.text)))),
          if (count != null) Padding(padding: const EdgeInsets.only(left: 8), child: Text('$count', style: T.small.copyWith(color: C.text3))),
        ]),
      );

  Widget _strip(Key key, List<DeckDoc> docs, Set<String> pins, String where) => SizedBox(
        height: 116 * 1.27 + _captionHeight(context),
        child: ListView.separated(
          key: key,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          itemCount: docs.length,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (_, i) => SizedBox(width: 116, child: _tile(docs[i], pins.contains(docs[i].id), where: where)),
        ),
      );

  /// Spaces and folders: two across, taller at a larger text size.
  Widget _folders(Map<String, int> of, String kind, IconData icon, DeckFilter Function(String) to) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: LayoutBuilder(builder: (context, box) {
          final cols = math.max(2, box.maxWidth ~/ 210);
          final w = (box.maxWidth - (cols - 1) * 10) / cols;
          return Wrap(spacing: 10, runSpacing: 10, children: [
            for (final e in of.entries)
              SizedBox(
                width: w,
                child: Semantics(
                  button: true,
                  label: '$kind ${e.key}, ${fmt.plural(e.value, 'document')}',
                  excludeSemantics: true,
                  onTap: () => _go(to(e.key)),
                  child: Material(
                    color: Brand.deck.solid(0.08),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Brand.deck.tint(0.22))),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: ValueKey('deck-$kind-${e.key}'),
                      onTap: () => _go(to(e.key)),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(children: [
                          Icon(icon, size: 26, color: Brand.deck.accent),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(e.key, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.w600(T.small).copyWith(color: C.text)),
                              Text('${e.value}', style: T.small.copyWith(color: C.text3)),
                            ]),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
          ]);
        }),
      );

  Widget _path(DeckFilter f) {
    Widget step(String key, String label, VoidCallback? onTap) => InkWell(
          key: Key('deck-path-$key'),
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            child: Text(label, style: T.w600(T.small).copyWith(color: onTap == null ? C.text : Brand.deck.hi)),
          ),
        );
    const next = Icon(Icons.chevron_right_rounded, size: 16, color: C.text3);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(10, 2, 14, 0),
      child: Row(children: [
        step('top', 'All', () => _go(f.copyWith(space: '', folder: ''))),
        if (f.space.isNotEmpty) ...[next, step('space', f.space, f.folder.isEmpty ? null : () => _go(f.copyWith(folder: '')))],
        if (f.folder.isNotEmpty) ...[next, step('folder', f.folder, null)],
      ]),
    );
  }

  Widget _bar(DeckFilter f, DeckShelfPrefs p, String count) {
    final narrowed = [f.status, if (widget.base.sharing.isEmpty) f.sharing].where((e) => e.isNotEmpty).length;
    void save(DeckShelfPrefs v) => v.save(TileLayouts.instance);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 4, 0),
      child: Row(children: [
        Expanded(child: Text(count, key: const Key('deck-count'), style: T.small.copyWith(color: C.text2))),
        PopupMenuButton<DeckShelfPrefs>(
          key: const Key('deck-sort'),
          tooltip: 'Order and groups',
          icon: const Icon(Icons.swap_vert_rounded, size: 21, color: C.text2),
          onSelected: save,
          itemBuilder: (_) => [
            for (final t in const [false, true]) CheckedPopupMenuItem(key: Key('deck-sort-${t ? 'title' : 'newest'}'), value: p.copyWith(byTitle: t), checked: p.byTitle == t, child: Text(t ? 'By title' : 'Newest first')),
            const PopupMenuDivider(),
            for (final g in DeckGrouping.values)
              CheckedPopupMenuItem(key: Key('deck-group-${g.name}'), value: p.copyWith(group: g), checked: p.group == g, child: Text(g == DeckGrouping.none ? g.label : 'Group by ${g.label.toLowerCase()}')),
          ],
        ),
        IconButton(
          key: const Key('deck-filter'),
          tooltip: narrowed == 0 ? 'Filter' : 'Filter, $narrowed on',
          icon: Icon(narrowed == 0 ? Icons.filter_list_rounded : Icons.filter_list_alt, size: 21, color: narrowed == 0 ? C.text2 : Brand.deck.hi),
          onPressed: _filterCard,
        ),
        IconButton(
          key: const Key('deck-view-switch'),
          tooltip: p.list ? 'Show as a grid' : 'Show as a list',
          icon: Icon(p.list ? Icons.grid_view_rounded : Icons.view_list_rounded, size: 21, color: C.text2),
          onPressed: () => save(p.copyWith(list: !p.list)),
        ),
      ]),
    );
  }

  Widget _pills(DeckFilter f) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
        child: Wrap(spacing: 8, runSpacing: 4, children: [
          for (final (key, label, to) in [
            if (f.status.isNotEmpty) ('status', f.archived ? 'Archived' : sentLabels[f.status] ?? f.status, f.copyWith(status: '')),
            if (f.sharing.isNotEmpty && widget.base.sharing.isEmpty) ('sharing', _sharingLabels[f.sharing] ?? f.sharing, f.copyWith(sharing: '')),
          ])
            InputChip(
              key: Key('deck-pill-$key'),
              label: Text(label, style: T.small.copyWith(color: Brand.deck.hi)),
              backgroundColor: Brand.deck.tint(),
              side: BorderSide(color: Brand.deck.tint(0.45)),
              deleteIconColor: Brand.deck.hi,
              deleteButtonTooltipMessage: 'Remove $label',
              onDeleted: () => _go(to),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    return ListenableBuilder(
      listenable: Listenable.merge([widget.filter, store.deckLibrary, store.deckArchive, TileLayouts.instance]),
      builder: (context, _) {
        final p = _prefs, base = widget.base;
        final f = widget.filter.value.copyWith(byTitle: p.byTitle, sharing: base.sharing.isEmpty ? null : base.sharing);
        final snap = f.archived ? store.deckArchive : store.deckLibrary;
        if (f.archived) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _load(true) : null);
        final lib = DeckLibrary.parse(snap.value);
        final shown = f.apply(lib.docs);
        final narrowed = f.status.isNotEmpty || f.sharing != base.sharing;
        final top = f.space.isEmpty && f.folder.isEmpty;
        final pinOrder = DeckShelfPrefs.pins(TileLayouts.instance);
        final pins = pinOrder.toSet();

        final slivers = <Widget>[];
        void one(Widget w) => slivers.add(SliverToBoxAdapter(child: w));
        if (!snap.hasData) {
          slivers.add(SliverFillRemaining(
            hasScrollBody: false,
            child: snap.error == null
                ? const Center(child: MiniSpinner())
                : DeckProblem(snap.error == 'offline' ? 'Your documents are not on this phone yet, and there is no connection.' : deckSaysText(snap.error!), onRetry: () => snap.refresh()),
          ));
        } else if (shown.isEmpty) {
          one(top && !narrowed && base.none
              ? const EmptyState('No documents yet', 'What you write on deck appears here.', icon: Icons.description_rounded)
              : Column(children: [
                  narrowed || !top
                      ? const EmptyState('Nothing matches', 'No document has all of these at once.', icon: Icons.filter_alt_off_rounded)
                      : const EmptyState('Nothing is open by link', 'Every document is private.', icon: Icons.lock_rounded),
                  if (narrowed || !top) OutlinedButton(key: const Key('deck-filter-clear'), onPressed: () => _go(base), child: const Text('Show every document')),
                ]));
        } else {
          final within = DeckLibrary(shown, shown.length);
          if (top && !narrowed) {
            final byId = {for (final d in shown) d.id: d};
            final again = [for (final id in _recent) ?byId[id]].take(8).toList();
            final pinned = [for (final id in pinOrder) ?byId[id]];
            if (again.isNotEmpty) {
              one(_head('Continue'));
              one(_strip(const Key('deck-shelf-continue'), again, pins, 'again'));
            }
            if (pinned.isNotEmpty) {
              one(_head('Pinned'));
              one(_strip(const Key('deck-shelf-pinned'), pinned, pins, 'pin'));
            }
            if (within.spaces.length > 1) {
              one(_head('Spaces'));
              one(_folders(within.spaces, 'space', Icons.workspaces_rounded, (s) => f.copyWith(space: s)));
            }
          }
          if (f.folder.isEmpty && (!top || within.spaces.length == 1) && within.folders.isNotEmpty) {
            one(_head('Folders'));
            one(_folders(within.folders, 'folder', Icons.folder_rounded, (s) => f.copyWith(folder: s)));
          }
          for (final (name, docs) in deckGroups(shown, p)) {
            one(name.isEmpty ? const SizedBox(height: 14) : _head(name, count: docs.length));
            slivers.add(SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              sliver: p.list
                  ? SliverList.builder(itemCount: docs.length, itemBuilder: (_, i) => _row(docs[i], pins.contains(docs[i].id)))
                  : SliverLayoutBuilder(builder: (context, box) {
                      final cols = math.max(2, box.crossAxisExtent ~/ 190);
                      final w = (box.crossAxisExtent - (cols - 1) * 14) / cols;
                      return SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, crossAxisSpacing: 14, mainAxisSpacing: 18, mainAxisExtent: w * 1.27 + _captionHeight(context)),
                        itemCount: docs.length,
                        itemBuilder: (_, i) => _tile(docs[i], pins.contains(docs[i].id)),
                      );
                    }),
            ));
          }
          one(const SizedBox(height: 96));
        }
        final n = shown.length;
        final whole = top && !narrowed && base.none;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!top) _path(f),
          if (snap.hasData)
            _bar(
              f,
              p,
              [
                whole ? fmt.plural(n, 'document') : '$n of ${fmt.plural(lib.total, 'document')}',
                if (lib.docs.length < lib.total) '${lib.total - lib.docs.length} still to load',
                if (snap.error == 'offline') 'as of ${fmt.ago(snap.fetchedAt?.toIso8601String())}',
              ].join(' · '),
            ),
          if (narrowed) _pills(f),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => snap.refresh(),
              child: CustomScrollView(key: const Key('deck-documents'), controller: _scroll, physics: const AlwaysScrollableScrollPhysics(), slivers: slivers),
            ),
          ),
        ]);
      },
    );
  }
}

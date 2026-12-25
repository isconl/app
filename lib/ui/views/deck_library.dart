/// BI26122541: every document in the tenant, on one page: filtered by space, folder, status and who can open it, newest
/// first or by title. The search looks in titles at once and in the text of every document through hub.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../data/deck_docs.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../brand.dart';
import '../widgets/common.dart';
import 'channel_subs.dart' show DeckBoardScreen, DeckStudio;
import 'deck_doc.dart';
import 'deck_live.dart';

/// Set by a tile on Home before Documents opens.
class DeckFilterState extends ValueNotifier<DeckFilter> {
  DeckFilterState() : super(const DeckFilter());
}

DeckRow deckDocRow(BuildContext context, DeckDoc d, {Key? key, String? line}) => DeckRow(
      key: key ?? ValueKey('deck-doc-${d.id}'),
      title: d.title,
      line: line ?? [if (d.place.isNotEmpty) d.place, d.status, if (!d.private) 'open by link'].join(' · '),
      icon: d.private ? Icons.description_rounded : Icons.link_rounded,
      trailing: d.updated == null ? '' : fmt.ago(d.updated!.toIso8601String()),
      onTap: () => openDeckDoc(context, d.id, d.title),
    );

class DeckLibraryView extends StatefulWidget {
  const DeckLibraryView({super.key, required this.filter});
  final DeckFilterState filter;
  @override
  State<DeckLibraryView> createState() => _DeckLibraryViewState();
}

class _DeckLibraryViewState extends State<DeckLibraryView> {
  bool _started = false;
  final _asked = <bool>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load(false);
  }

  void _load(bool archived) {
    if (!_asked.add(archived)) return;
    final store = AppScope.of(context).store;
    final snap = archived ? store.deckArchive : store.deckLibrary;
    snap.hydrate().then((_) => snap.refresh());
  }

  Widget _choice(String key, String label, String value, Map<String, String> options, void Function(String) pick) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: PopupMenuButton<String>(
          key: Key('deck-filter-$key'),
          tooltip: label,
          onSelected: pick,
          itemBuilder: (_) => [for (final e in options.entries) PopupMenuItem(value: e.key, child: Text(e.value))],
          child: Pill(value.isEmpty ? label : (options[value] ?? value), selected: value.isNotEmpty, stateColor: Brand.deck.hi),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    return ListenableBuilder(
      listenable: Listenable.merge([widget.filter, store.deckLibrary, store.deckArchive]),
      builder: (context, _) {
        final f = widget.filter.value;
        void set(DeckFilter v) => widget.filter.value = v;
        final live = DeckLibrary.parse(store.deckLibrary.value);
        final snap = f.archived ? store.deckArchive : store.deckLibrary;
        if (f.archived) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _load(true) : null);
        final all = f.archived ? DeckLibrary.parse(store.deckArchive.value) : live;
        final shown = f.apply(all.docs);
        Widget list;
        if (!snap.hasData) {
          list = snap.error == null
              ? const Center(child: MiniSpinner())
              : DeckProblem(snap.error == 'offline' ? 'Your documents are not on this phone yet, and there is no connection.' : deckSaysText(snap.error!), onRetry: () => snap.refresh());
        } else if (shown.isEmpty) {
          list = f.none
              ? const EmptyState('No documents yet', 'What you write on deck appears here.', icon: Icons.description_rounded)
              : Column(children: [
                  const EmptyState('Nothing matches', 'No document has all of these at once.', icon: Icons.filter_alt_off_rounded),
                  OutlinedButton(key: const Key('deck-filter-clear'), onPressed: () => set(DeckFilter(byTitle: f.byTitle)), child: const Text('Show every document')),
                ]);
        } else {
          list = RefreshIndicator(
            onRefresh: () => snap.refresh(),
            child: ListView.builder(
              key: const Key('deck-documents'),
              padding: const EdgeInsets.fromLTRB(14, 2, 14, 96),
              itemCount: shown.length,
              itemBuilder: (context, i) => deckDocRow(context, shown[i]),
            ),
          );
        }
        final n = shown.length;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 4),
            child: Row(children: [
              _choice('space', 'Every space', f.space, {'': 'Every space', for (final e in live.spaces.entries) e.key: '${e.key} ${e.value}'}, (v) => set(f.copyWith(space: v))),
              if (live.folders.isNotEmpty)
                _choice('folder', 'Every folder', f.folder, {'': 'Every folder', for (final e in live.folders.entries) e.key: '${e.key} ${e.value}'}, (v) => set(f.copyWith(folder: v))),
              _choice('status', 'Any status', f.status, {'': 'Any status', ...sentLabels, 'archived': 'Archived'}, (v) => set(f.copyWith(status: v))),
              _choice('sharing', 'Private and shared', f.sharing, const {'': 'Private and shared', 'private': 'Private', 'shared': 'Open by link'}, (v) => set(f.copyWith(sharing: v))),
            ]),
          ),
          if (snap.hasData)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 6, 0),
              child: Row(children: [
                Expanded(
                  child: Text(
                    [
                      f.none ? fmt.plural(n, 'document') : '$n of ${fmt.plural(all.total, 'document')}',
                      if (all.docs.length < all.total) '${all.total - all.docs.length} still to load',
                      if (snap.error == 'offline') 'as of ${fmt.ago(snap.fetchedAt?.toIso8601String())}',
                    ].join(' · '),
                    key: const Key('deck-count'),
                    style: T.small.copyWith(color: C.text2),
                  ),
                ),
                TextButton(key: const Key('deck-sort'), onPressed: () => set(f.copyWith(byTitle: !f.byTitle)), child: Text(f.byTitle ? 'By title' : 'Newest first')),
              ]),
            ),
          Expanded(child: list),
        ]);
      },
    );
  }
}

String deckSaysText(String e) => e.startsWith('HTTP') || e.startsWith('Unexpected') ? 'Deck could not be read just now.' : e;

/// Titles and boards answer as he types; a moment later the text of every document does too.
class DeckSearchScreen extends StatefulWidget {
  const DeckSearchScreen({super.key});
  @override
  State<DeckSearchScreen> createState() => _DeckSearchScreenState();
}

class _DeckSearchScreenState extends State<DeckSearchScreen> {
  final _field = TextEditingController();
  Timer? _wait;
  String _q = '', _answered = '';
  Map<String, String> _inText = const {};
  bool _looking = false;
  String _note = '';

  @override
  void dispose() {
    _wait?.cancel();
    _field.dispose();
    super.dispose();
  }

  void _typed(String v) {
    setState(() => _q = v.trim());
    _wait?.cancel();
    if (_q.length < 2) return;
    _wait = Timer(const Duration(milliseconds: 350), _ask);
  }

  Future<void> _ask() async {
    final q = _q;
    setState(() => _looking = true);
    try {
      final r = fmt.m(await AppScope.of(context).api.getJson('/api/deck/app/search?q=${Uri.encodeQueryComponent(q)}', stored: false));
      if (!mounted || q != _q) return;
      final missed = fmt.i(r['missed']);
      setState(() {
        _answered = q;
        _inText = {for (final x in fmt.lm(r['results'])) fmt.s(x['id']): fmt.s(x['snippet'])};
        _note = missed == 0 ? '' : '${fmt.plural(missed, 'document')} still being read for search. Search again in a minute.';
      });
    } catch (_) {
      if (mounted && q == _q) setState(() => _note = 'Titles only: deck could not search the text just now.');
    } finally {
      if (mounted) setState(() => _looking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final words = _q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    bool hit(String s) => words.every(s.toLowerCase().contains);
    final docs = DeckLibrary.parse(store.deckLibrary.value).docs;
    final titles = [for (final d in docs) if (hit('${d.title} ${d.place}')) d];
    final inTitle = {for (final d in titles) d.id};
    final texts = _answered == _q ? [for (final d in docs) if (_inText.containsKey(d.id) && !inTitle.contains(d.id)) d] : const <DeckDoc>[];
    final boards = [for (final b in DeckStudio.parse(store.deckStudio.value).boards) if (hit(b.title)) b];
    Widget head(String s) => Padding(padding: const EdgeInsets.only(top: 12, bottom: 4), child: Text(s, style: T.tiny.copyWith(color: Brand.deck.hi, fontWeight: FontWeight.w700)));
    return Scaffold(
      backgroundColor: C.bg,
      appBar: AppBar(
        title: TextField(
          key: const Key('space-search-field'),
          controller: _field,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Search titles and text', border: InputBorder.none),
          style: T.body,
          onChanged: _typed,
        ),
        bottom: _looking ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null,
      ),
      body: words.isEmpty
          ? const EmptyState('Search deck', 'Every document and board, by title or by what it says.', icon: Icons.search_rounded)
          : ListView(key: const Key('deck-search-results'), padding: const EdgeInsets.fromLTRB(14, 0, 14, 40), children: [
              if (titles.isEmpty && texts.isEmpty && boards.isEmpty && !_looking) EmptyState('No matches', 'Nothing on deck matches "$_q".', icon: Icons.search_off_rounded),
              if (titles.isNotEmpty) head('In the title'),
              for (final d in titles.take(60)) deckDocRow(context, d),
              if (boards.isNotEmpty) head('Boards'),
              for (final b in boards)
                DeckRow(
                  title: b.title,
                  line: 'board',
                  icon: Icons.view_kanban_rounded,
                  trailing: '${b.staged} staged',
                  onTap: () => Navigator.push<void>(context, MaterialPageRoute(builder: (_) => DeckBoardScreen(id: b.id, title: b.title))),
                ),
              if (texts.isNotEmpty) head('In the text'),
              for (final d in texts) deckDocRow(context, d, line: _inText[d.id]),
              if (_note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 16), child: Text(_note, style: T.small.copyWith(color: C.text3))),
            ]),
    );
  }
}

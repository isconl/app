/// BI26122541: deck's search and the plain document row; the documents page itself is deck_shelf_view.dart. The search looks in titles at once and in the text of every document through hub.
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

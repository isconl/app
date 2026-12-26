/// BI26122541: a new deck document, from one of his templates, one of deck's, or blank. What he types is kept on the
/// phone until deck has the document, so a lost connection or a closed app loses nothing. A new document is private.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../data/deck_docs.dart';
import '../../data/deck_forms.dart';
import '../../data/store.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../brand.dart';
import '../widgets/common.dart';
import 'deck_doc.dart';
import 'deck_library.dart' show deckSaysText;
import 'deck_live.dart';

Future<void> openDeckNew(BuildContext context) => Navigator.push<void>(context, MaterialPageRoute(builder: (_) => const DeckNewScreen()));

const _icons = {
  'deck:quotation': Icons.request_quote_rounded,
  'deck:sales-invoice': Icons.receipt_long_rounded,
  'deck:receipt': Icons.receipt_rounded,
  'deck:meeting-notes': Icons.groups_rounded,
  'deck:proposal': Icons.handshake_rounded,
  'deck:decision-brief': Icons.fork_right_rounded,
  'deck:email': Icons.mail_rounded,
  'deck:letter': Icons.drafts_rounded,
  'deck:formal-letter': Icons.drafts_rounded,
  'deck:invitation': Icons.celebration_rounded,
  'deck:video-script': Icons.movie_rounded,
};

/// BI26100327: a blank deck document that starts from something already written ([title], [text]), an idea for one. Nothing
/// is sent until he presses create. [onCreated] runs once deck has the document.
Future<void> openDeckDraft(BuildContext context, {required String title, String text = '', Future<void> Function()? onCreated}) =>
    Navigator.push<void>(context, MaterialPageRoute(builder: (_) => DeckFormScreen(startTitle: title, startText: text, onCreated: onCreated)));

class DeckNewScreen extends StatefulWidget {
  const DeckNewScreen({super.key});
  @override
  State<DeckNewScreen> createState() => _DeckNewScreenState();
}

class _DeckNewScreenState extends State<DeckNewScreen> {
  bool _started = false;
  Snapshot get _snap => AppScope.of(context).store.deckTemplates;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final s = _snap;
    s.hydrate().then((_) => s.refresh());
  }

  void _open(DeckTemplate? t) => Navigator.push<void>(context, MaterialPageRoute(builder: (_) => DeckFormScreen(template: t)));

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.bg,
        appBar: AppBar(title: const Text('New document')),
        body: ListenableBuilder(
          listenable: _snap,
          builder: (context, _) {
            final all = DeckTemplate.parse(_snap.value);
            final own = all.where((t) => t.own).toList(), built = all.where((t) => !t.own).toList();
            Widget head(String s) => Padding(padding: const EdgeInsets.only(top: 14, bottom: 4), child: Text(s, style: T.tiny.copyWith(color: Brand.deck.hi, fontWeight: FontWeight.w700)));
            Widget row(DeckTemplate t) => DeckRow(key: ValueKey('deck-template-${t.id}'), title: t.title, line: '', icon: _icons[t.id] ?? Icons.article_rounded, onTap: () => _open(t));
            return ListView(padding: const EdgeInsets.fromLTRB(14, 6, 14, 40), children: [
              DeckRow(key: const Key('deck-template-blank'), title: 'Blank', line: 'A title and your own text', icon: Icons.note_add_rounded, onTap: () => _open(null)),
              if (own.isNotEmpty) head('Your templates'),
              for (final t in own) row(t),
              if (built.isNotEmpty) head('Deck templates'),
              for (final t in built) row(t),
              if (all.isEmpty)
                _snap.error == null
                    ? const Padding(padding: EdgeInsets.all(24), child: Center(child: MiniSpinner()))
                    : DeckProblem(_snap.error == 'offline' ? 'The templates are not on this phone yet, and there is no connection.' : deckSaysText(_snap.error!), onRetry: () => _snap.refresh()),
            ]);
          },
        ),
      );
}

/// One template's fields as a form, or a blank document when [template] is null.
class DeckFormScreen extends StatefulWidget {
  const DeckFormScreen({super.key, this.template, this.startTitle, this.startText = '', this.onCreated});
  final DeckTemplate? template;

  /// Set when the form was opened from a piece of writing: it starts with that, and keeps clear of the blank draft.
  final String? startTitle;
  final String startText;
  final Future<void> Function()? onCreated;
  @override
  State<DeckFormScreen> createState() => _DeckFormScreenState();
}

class _DeckFormScreenState extends State<DeckFormScreen> {
  static const _blank = DeckForm(id: '', title: 'Blank', fields: [DeckField(name: 'text', label: 'Text', type: 'textarea')]);

  final _text = <String, TextEditingController>{};
  final _rows = <String, List<Map<String, TextEditingController>>>{};
  final _picked = <String, String>{};
  final _title = TextEditingController();
  String _space = '';
  String _ref = deckFormRef();
  bool _started = false, _ready = false, _busy = false, _tried = false, _done = false;
  Timer? _keep;
  late AppServices _services;

  String get _key => deckFormKey(widget.startTitle != null ? 'from:${widget.startTitle}' : widget.template?.id ?? 'blank');
  Snapshot? get _snap => widget.template == null ? null : _services.store.deckTemplate(widget.template!.id);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _services = AppScope.of(context);
    if (_started) return;
    _started = true;
    unawaited(_load());
  }

  Future<void> _load() async {
    final snap = _snap, spaces = _services.store.deckTemplates;
    unawaited(spaces.hydrate().then((_) => spaces.hasData ? null : spaces.refresh()));
    final kept = fmt.m((await _services.db.getSnapshot(_key))?.$1);
    if (kept.isEmpty && widget.startTitle != null) {
      _title.text = widget.startTitle!;
      if (widget.startText.isNotEmpty) _text['text'] = _controller(widget.startText);
    }
    if (kept.isNotEmpty) {
      _title.text = fmt.s(kept['title']);
      _space = fmt.s(kept['space']);
      if (fmt.s(kept['ref']).isNotEmpty) _ref = fmt.s(kept['ref']);
      for (final e in fmt.m(kept['values']).entries) {
        final v = e.value;
        if (v is List) {
          _rows[e.key] = [for (final r in v) {for (final c in fmt.m(r).entries) c.key: _controller('${c.value}')}];
        } else {
          _picked[e.key] = '$v';
          _text[e.key] = _controller('$v');
        }
      }
    }
    _title.addListener(_typed);
    if (mounted) setState(() => _ready = true);
    if (snap != null) {
      await snap.hydrate();
      await snap.refresh();
    }
  }

  TextEditingController _controller([String s = '']) => TextEditingController(text: s)..addListener(_typed);

  /// Kept a moment after he stops typing, and at once when he leaves.
  void _typed() {
    _keep?.cancel();
    _keep = Timer(const Duration(milliseconds: 600), _store);
  }

  Map<String, dynamic> _values(DeckForm f) => {
        for (final x in f.fields)
          x.name: x.rows
              ? [for (final r in _rows[x.name] ?? const <Map<String, TextEditingController>>[]) {for (final c in r.entries) c.key: c.value.text}]
              : x.select
                  ? _picked[x.name] ?? ''
                  : _text[x.name]?.text ?? '',
      };

  DeckForm get _form => widget.template == null ? _blank : DeckForm.parse(_snap?.value);

  void _store() {
    _keep?.cancel();
    if (_done || !_ready || _form.fields.isEmpty) return;
    final values = _values(_form);
    if (_title.text.trim().isEmpty && _form.content(values).isEmpty) {
      unawaited(_services.db.deleteSnapshot(_key));
    } else {
      unawaited(_services.db.putSnapshot(_key, {'title': _title.text, 'space': _space, 'ref': _ref, 'values': values}));
    }
  }

  @override
  void dispose() {
    _store();
    _title.dispose();
    for (final c in _text.values) {
      c.dispose();
    }
    for (final r in _rows.values.expand((x) => x)) {
      for (final c in r.values) {
        c.dispose();
      }
    }
    super.dispose();
  }

  Future<void> _create(DeckForm form, String space) async {
    final values = _values(form);
    if (form.missing(values).isNotEmpty || (!form.numbered && _title.text.trim().isEmpty) || space.isEmpty) {
      setState(() => _tried = true);
      toast(context, 'Fill in what is marked first.', error: true);
      return;
    }
    _store();
    setState(() => _busy = true);
    try {
      final content = form.content(values);
      final r = fmt.m(await _services.api.postJson('/api/deck/app/new', {
        'title': _title.text.trim(),
        'space': space,
        'ref': _ref,
        if (widget.template == null) 'text': content['text'] ?? '' else ...{'template': form.id, 'content': content, 'options': form.chosen(values)},
      }, queueIfOffline: false));
      final doc = DeckDoc.from(r['document']);
      if (doc.id.isEmpty) throw StateError('no document');
      _done = true;
      _keep?.cancel();
      await _services.db.deleteSnapshot(_key);
      unawaited(_services.store.deckLibrary.refresh());
      if (widget.onCreated != null) unawaited(widget.onCreated!());
      if (!mounted) return;
      if (widget.startTitle != null) {
        // Opened from an idea: the document takes the form's place, and back returns to the idea.
        unawaited(Navigator.of(context).pushReplacement<void, void>(MaterialPageRoute(builder: (_) => DeckDocScreen(id: doc.id, title: doc.title))));
        return;
      }
      // Back from the document goes to deck: the finished form closes, and the document takes the picker's place.
      final nav = Navigator.of(context)..pop();
      unawaited(nav.pushReplacement<void, void>(MaterialPageRoute(builder: (_) => DeckDocScreen(id: doc.id, title: doc.title))));
    } catch (e) {
      if (mounted) toast(context, '${deckSays(e)} What you typed is kept on this phone.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _label(String s, {bool missing = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(missing ? '$s · needed' : s, style: T.small.copyWith(color: missing ? C.amber : C.text2, fontWeight: FontWeight.w600)),
      );

  Widget _box(Key key, TextEditingController c, {int lines = 1, String? hint}) => TextField(
        key: key,
        controller: c,
        minLines: lines,
        maxLines: lines == 1 ? 1 : lines + 8,
        textCapitalization: TextCapitalization.sentences,
        style: T.body2.copyWith(color: C.text),
        decoration: InputDecoration(hintText: hint),
      );

  Widget _field(DeckField f, bool missing) {
    final key = Key('deck-field-${f.name}');
    final Widget input;
    if (f.select) {
      input = Wrap(key: key, spacing: 6, runSpacing: 6, children: [
        for (final o in f.options)
          Pill(deckKeyLabel(o), selected: _picked[f.name] == o, stateColor: _picked[f.name] == o ? Brand.deck.hi : null, onTap: () {
            setState(() => _picked[f.name] = o);
            _typed();
          }),
      ]);
    } else if (f.rows) {
      final rows = _rows.putIfAbsent(f.name, () => [{for (final k in f.keys) k: _controller()}]);
      input = Column(key: key, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, r) in rows.indexed)
          Container(
            key: ObjectKey(r),
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.border)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(children: [
                  for (final (n, k) in f.keys.indexed) ...[
                    if (n > 0) const SizedBox(height: 6),
                    _box(Key('deck-field-${f.name}-$i-$k'), r.putIfAbsent(k, _controller), hint: deckKeyLabel(k)),
                  ],
                ]),
              ),
              IconButton(
                key: Key('deck-row-remove-${f.name}-$i'),
                tooltip: 'Remove this row',
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () {
                  setState(() => rows.removeAt(i));
                  // The boxes let go of their controllers in this frame; they are closed after it.
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    for (final c in r.values) {
                      c.dispose();
                    }
                  });
                  _typed();
                },
              ),
            ]),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: Key('deck-row-add-${f.name}'),
            onPressed: () => setState(() => rows.add({for (final k in f.keys) k: _controller()})),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add a row'),
          ),
        ),
      ]);
    } else {
      final long = f.type == 'textarea' || f.list;
      input = _box(key, _text.putIfAbsent(f.name, _controller), lines: long ? 3 : 1, hint: f.list ? 'One on each line' : null);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_label(f.plainLabel, missing: missing), input]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final snap = _snap, spacesSnap = _services.store.deckTemplates;
    return ListenableBuilder(
      listenable: Listenable.merge([?snap, spacesSnap]),
      builder: (context, _) {
        final form = _form;
        final Widget body;
        final spaces = DeckTemplate.spaces(spacesSnap.value);
        final space = _space.isNotEmpty ? _space : (spaces.firstOrNull ?? '');
        if (!_ready || form.fields.isEmpty) {
          body = snap?.error == null
              ? const Center(child: MiniSpinner())
              : DeckProblem(snap!.error == 'offline' ? 'This template is not on this phone yet, and there is no connection.' : deckSaysText(snap.error!), onRetry: () => snap.refresh());
        } else {
          final missing = _tried ? {for (final f in form.missing(_values(form))) f.name} : const <String>{};
          String section = '';
          final fields = <Widget>[];
          for (final f in form.fields) {
            if (f.section.isNotEmpty && f.section != section) {
              fields.add(Padding(padding: const EdgeInsets.only(top: 6, bottom: 10), child: Text(f.section, style: T.title)));
            }
            section = f.section;
            fields.add(_field(f, missing.contains(f.name)));
          }
          body = SingleChildScrollView(
            key: const Key('deck-form'),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 40),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (form.numbered)
                Padding(padding: const EdgeInsets.only(bottom: 14), child: Text('Deck gives it the next number and works out the totals.', style: T.small.copyWith(color: C.text2)))
              else ...[
                _label('Title of the document', missing: _tried && _title.text.trim().isEmpty),
                _box(const Key('deck-new-title'), _title),
                const SizedBox(height: 16),
              ],
              _label('Space', missing: _tried && space.isEmpty),
              Wrap(key: const Key('deck-new-space'), spacing: 6, runSpacing: 6, children: [
                for (final s in spaces)
                  Pill(s, selected: s == space, stateColor: s == space ? Brand.deck.hi : null, onTap: () {
                    setState(() => _space = s);
                    _typed();
                  }),
                if (spaces.isEmpty) Text(spacesSnap.error == null ? 'Reading your spaces' : 'Your spaces could not be read. Connect and open this again.', style: T.small.copyWith(color: C.text3)),
              ]),
              const SizedBox(height: 18),
              ...fields,
              const SizedBox(height: 6),
              FilledButton(
                key: const Key('deck-create'),
                onPressed: _busy ? null : () => _create(form, space),
                child: Text(_busy ? 'Making the document' : 'Create document'),
              ),
              const SizedBox(height: 8),
              Text('Only you can open it until you share it.', textAlign: TextAlign.center, style: T.tiny.copyWith(color: C.text3)),
            ]),
          );
        }
        return Scaffold(backgroundColor: C.bg, appBar: AppBar(title: Text(widget.template?.title ?? 'Blank document')), body: body);
      },
    );
  }
}

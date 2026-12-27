import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:isconl/ui/widgets/centered_card.dart';

import '../../app_scope.dart';
import '../../console/console_mode.dart' show ConsoleKeyValue;
import '../../console/console_services.dart' show SnapshotKeyValue;
import '../../data/db.dart' show AppDb;
import '../../theme.dart';
import '../../features/spark/data/study_search.dart';
import '../../features/spark/screens/learning.dart' show LearningGroup, LessonScreen;

/// BI26121331 (Sconl, 13 Dec 2026: "a dedicated view for vocabulary improvement, breaking down each such vocabulary,
/// what it means, how it is used..."), architecture 13 Dec section 11.
///
/// Every jargon word met in a module saved on this phone, with its meaning, the sentence it was used in, and the
/// module it came from; filters for new, practising and mastered; a word of the day; a quick self-test (Knew it, Not
/// yet). The Swahili, French, German, Spanish and Italian forms are generated on the server once and cached
/// (a server row of its own); until that answers, the word shows without them.
class VocabWord {
  VocabWord(this.term, this.meaning, {this.usage = '', this.course = '', this.module = '', this.file = '', this.translations = const {}});
  final String term;
  final String meaning;

  /// The sentence from the module that uses it.
  final String usage;
  final String course, module;

  /// BI26121517: the module's file, so the word links straight back to it.
  final String file;
  final Map<String, String> translations;
}

/// The words across [docs], one per term (first meaning met wins), sorted A to Z.
List<VocabWord> vocabularyFrom(List<ModuleDoc> docs) {
  final by = <String, VocabWord>{};
  for (final d in docs) {
    for (final t in d.terms) {
      final k = t.term.trim().toLowerCase();
      if (k.isEmpty || by.containsKey(k)) continue;
      by[k] = VocabWord(t.term.trim(), t.definition, usage: t.usage ?? usageOf(d, t.term), course: d.course, module: d.title, file: d.file);
    }
  }
  final out = by.values.toList()..sort((a, b) => a.term.toLowerCase().compareTo(b.term.toLowerCase()));
  return out;
}

/// The first sentence in [d] that uses [term], or ''.
String usageOf(ModuleDoc d, String term) => sentenceUsing(d.paras, term);

/// The word of the day: the same word all day, a different one each day.
VocabWord? wordOfTheDay(List<VocabWord> words, DateTime now) {
  if (words.isEmpty) return null;
  final day = DateTime(now.year, now.month, now.day).difference(DateTime(2026)).inDays;
  return words[day.abs() % words.length];
}

enum VocabState { fresh, practising, mastered }

/// Where each word stands, kept on the phone.
class VocabProgress extends ChangeNotifier {
  VocabProgress._();
  static final instance = VocabProgress._();
  static const _key = 'vocab.progress.v1';
  ConsoleKeyValue? _kv;
  final Map<String, VocabState> state = {};
  bool _loaded = false;

  Future<void> attach(ConsoleKeyValue kv) async {
    if (_loaded) return;
    _kv = kv;
    _loaded = true;
    try {
      final raw = await kv.read(_key);
      if (raw != null && raw.isNotEmpty) {
        (jsonDecode(raw) as Map).forEach((k, v) => state['$k'] = VocabState.values.byName('$v'));
      }
    } catch (_) {}
    notifyListeners();
  }

  VocabState of(String term) => state[term.toLowerCase()] ?? VocabState.fresh;

  Future<void> answer(String term, {required bool knew}) async {
    final k = term.toLowerCase();
    final now = of(term);
    state[k] = knew ? (now == VocabState.fresh ? VocabState.practising : VocabState.mastered) : VocabState.practising;
    notifyListeners();
    await _kv?.write(_key, jsonEncode({for (final e in state.entries) e.key: e.value.name}));
  }
}

/// BI26122363 (Sconl, 23 Dec 2026: the jargon feature "seems to only work when the device is online"). Every word
/// the view has ever built is kept on the phone, so the list, meanings and usage stay whole offline even when a
/// module's saved copy is gone or the study index has not finished scanning. New words merge in as modules arrive.
class VocabCache extends ChangeNotifier {
  VocabCache._();
  static final instance = VocabCache._();

  @visibleForTesting
  VocabCache.forTesting();

  static const _key = 'vocab.words.v1';
  ConsoleKeyValue? _kv;
  final Map<String, VocabWord> words = {};

  /// BI26122415: true once the words kept on this phone have been read, so an empty list can say why it is empty.
  bool ready = false;

  Future<void>? _attaching;

  /// Reads the kept words, once. [index] is where new words come from as modules are saved: they are kept as soon as it
  /// has looked, whether or not Words is ever opened (BI26122665).
  Future<void> attach(ConsoleKeyValue kv, {StudyIndex? index}) {
    if (index != null && _index == null) {
      _index = index;
      index.addListener(_fromIndex);
    }
    return _attaching ??= _attach(kv);
  }

  StudyIndex? _index;
  void _fromIndex() {
    if (ready) listFor(_index!.docs);
  }

  /// The kept meanings by [glossaryKey], so a plural finds its word. Rebuilt when the words change.
  Map<String, GlossTerm>? _byKey;

  Future<void> _attach(ConsoleKeyValue kv) async {
    _kv = kv;
    glossaryFallback = (term) {
      final map = _byKey ??= {for (final w in words.values) if (w.meaning.isNotEmpty) glossaryKey(w.term): GlossTerm(w.term, w.meaning)};
      return map[glossaryKey(term)];
    };
    try {
      final raw = await kv.read(_key);
      if (raw != null && raw.isNotEmpty) {
        for (final e in (jsonDecode(raw) as List)) {
          if (e is! Map) continue;
          final w = VocabWord('${e['t'] ?? ''}', '${e['m'] ?? ''}',
              usage: '${e['u'] ?? ''}', course: '${e['c'] ?? ''}', module: '${e['mo'] ?? ''}', file: '${e['f'] ?? ''}');
          if (w.term.trim().isNotEmpty) words.putIfAbsent(w.term.toLowerCase(), () => w);
        }
      }
    } catch (_) {}
    ready = true;
    _sorted = null;
    _byKey = null;
    if (_index != null && _index!.ready) _fromIndex();
    notifyListeners();
  }

  List<VocabWord>? _sorted;
  List<ModuleDoc>? _from;

  /// BI26122415: every word, A to Z. The work is done once per change of [docs], not on every redraw.
  List<VocabWord> listFor(List<ModuleDoc> docs) {
    // Before the kept words are read, a merge would save a shorter list over them.
    if (!ready) return const [];
    if (_sorted != null && identical(_from, docs)) return _sorted!;
    _from = docs;
    return _sorted = merge(vocabularyFrom(docs));
  }

  /// The live words merged over the kept ones, A to Z; saves when the live list brings anything new or changed.
  List<VocabWord> merge(List<VocabWord> live) {
    var grew = false;
    for (final w in live) {
      final k = w.term.toLowerCase();
      final had = words[k];
      if (had == null || had.meaning != w.meaning || had.usage != w.usage || had.file != w.file) grew = true;
      words[k] = w;
    }
    if (grew) {
      _byKey = null;
      _save();
    }
    return words.values.toList()..sort((a, b) => a.term.toLowerCase().compareTo(b.term.toLowerCase()));
  }

  Future<void> _save() async {
    final kv = _kv;
    if (kv == null) return;
    try {
      await kv.write(_key, jsonEncode([
        for (final w in words.values) {'t': w.term, 'm': w.meaning, 'u': w.usage, 'c': w.course, 'mo': w.module, 'f': w.file},
      ]));
    } catch (_) {}
  }
}

/// BI26122665: the jargon kept on this phone, read at once and added to quietly. [course] is the one open now.
Future<void> keepJargon(AppDb db, {String? course, bool look = false}) {
  final kept = VocabCache.instance.attach(SnapshotKeyValue(db), index: StudyIndex.instance);
  glossaryReady = () async {
    await kept;
    await StudyIndex.instance.ensureBuilt(db, first: course);
  };
  if (look) unawaited(StudyIndex.instance.ensureBuilt(db, first: course));
  return kept;
}

const vocabLanguages = ['Swahili', 'French', 'German', 'Spanish', 'Italian'];

/// BI26121517 (Sconl, 15 Dec 2026: "an indicator of which track or course this word came from... the words are to be
/// colored by the track"): course id -> (track label, course title, track colour), from the learning payload.
Map<String, (String, String, Color)> vocabTracks(dynamic learning) {
  final data = learning is Map ? Map<String, dynamic>.from(learning) : const <String, dynamic>{};
  final groups = <String, (String, Color)>{};
  for (final g in (data['groups'] is List ? data['groups'] as List : const [])) {
    if (g is! Map) continue;
    final lg = LearningGroup.fromApi(Map<String, dynamic>.from(g));
    groups[lg.id] = (lg.label, lg.color);
  }
  final out = <String, (String, String, Color)>{};
  for (final c in (data['courses'] is List ? data['courses'] as List : const [])) {
    if (c is! Map) continue;
    final id = '${c['ID'] ?? c['id'] ?? ''}';
    final g = groups['${c['GROUP_ID'] ?? ''}'];
    out[id] = (g?.$1 ?? '', '${c['TITLE'] ?? c['title'] ?? id}', g?.$2 ?? C.text3);
  }
  return out;
}

class VocabularyView extends StatefulWidget {
  const VocabularyView({super.key, this.docs, this.now});

  /// Test seam; the live view reads the study index.
  final List<ModuleDoc>? docs;
  final DateTime? now;

  @override
  State<VocabularyView> createState() => _VocabularyViewState();
}

Map<String, (String, String, Color)> _tracks = const {};

class _VocabularyViewState extends State<VocabularyView> {
  VocabState? _filter;

  @override
  void initState() {
    super.initState();
    if (widget.docs == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final app = AppScope.of(context);
        // The kept words first: they show at once, with or without a connection; the modules are looked at behind them.
        keepJargon(app.db);
        VocabProgress.instance.attach(SnapshotKeyValue(app.db));
        StudyIndex.instance.ensureBuilt(app.db);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([StudyIndex.instance, VocabProgress.instance, VocabCache.instance]),
      builder: (context, _) {
        // BI26122363: the test seam keeps its own list; the live view adds every word kept on the phone.
        final words = widget.docs != null ? vocabularyFrom(widget.docs!) : VocabCache.instance.listFor(StudyIndex.instance.docs);
        Map<String, (String, String, Color)> tracks = const {};
        try {
          tracks = vocabTracks(AppScope.of(context).store.learning.value);
        } catch (_) {}
        _tracks = tracks;
        final p = VocabProgress.instance;
        final counts = {for (final s in VocabState.values) s: 0};
        for (final w in words) {
          final s = p.of(w.term);
          counts[s] = counts[s]! + 1;
        }
        final shown = _filter == null ? words : [for (final w in words) if (p.of(w.term) == _filter) w];
        final today = wordOfTheDay(words, widget.now ?? DateTime.now());
        if (words.isEmpty) {
          final looking = widget.docs == null && !(VocabCache.instance.ready && StudyIndex.instance.ready);
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Text(looking ? 'Opening your words…' : 'Words appear here as modules saved on this phone use them.', style: T.small.copyWith(color: C.text3)),
          );
        }
        final head = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (today != null) _WordOfTheDay(word: today),
            const SizedBox(height: 12),
            Wrap(spacing: 6, children: [
              ChoiceChip(label: Text('All ${words.length}', style: T.tiny), selected: _filter == null, onSelected: (_) => setState(() => _filter = null)),
              for (final s in VocabState.values)
                ChoiceChip(
                  key: Key('vocab-filter-${s.name}'),
                  label: Text('${_stateWord(s)} ${counts[s]}', style: T.tiny),
                  selected: _filter == s,
                  onSelected: (_) => setState(() => _filter = s),
                ),
            ]),
            const SizedBox(height: 8),
          ],
        );
        // Only the words in view are drawn.
        return ListView.builder(
          key: const Key('vocabulary-view'),
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 96),
          itemCount: shown.length + 1,
          itemBuilder: (_, i) => i == 0 ? head : _WordTile(word: shown[i - 1], state: p.of(shown[i - 1].term)),
        );
      },
    );
  }
}

String _stateWord(VocabState s) => switch (s) {
      VocabState.fresh => 'New',
      VocabState.practising => 'Practising',
      VocabState.mastered => 'Mastered',
    };

Color _stateColor(VocabState s) => switch (s) {
      VocabState.fresh => C.text3,
      VocabState.practising => C.amber,
      VocabState.mastered => C.greenBright,
    };

class _WordOfTheDay extends StatelessWidget {
  const _WordOfTheDay({required this.word});
  final VocabWord word;

  @override
  Widget build(BuildContext context) => Container(
        key: const Key('vocab-word-of-the-day'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        decoration: BoxDecoration(
          color: C.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: C.violet.withValues(alpha: 0.35)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('WORD OF THE DAY', style: T.label.copyWith(color: C.violet, letterSpacing: 1, fontSize: 10)),
          const SizedBox(height: 6),
          Text(word.term, style: T.headline.copyWith(fontSize: 26, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(word.meaning, style: T.body2.copyWith(color: C.text)),
          if (word.usage.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('“${word.usage}”', style: T.small.copyWith(color: C.text2, fontStyle: FontStyle.italic, height: 1.5)),
          ],
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: Text('Do you know it?', style: T.small.copyWith(color: C.text3))),
            TextButton(onPressed: () => VocabProgress.instance.answer(word.term, knew: false), child: const Text('Not yet')),
            FilledButton.tonal(
              key: const Key('vocab-knew'),
              onPressed: () => VocabProgress.instance.answer(word.term, knew: true),
              child: const Text('Knew it'),
            ),
          ]),
        ]),
      );
}

class _WordTile extends StatelessWidget {
  const _WordTile({required this.word, required this.state});
  final VocabWord word;
  final VocabState state;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Material(
          color: C.panel,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _showWord(context, word),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Row(children: [
                // BI26121517: the track's colour as a bar; the learning state stays as the dot.
                Container(width: 3, height: 34, decoration: BoxDecoration(color: (_tracks[word.course]?.$3 ?? C.border), borderRadius: BorderRadius.circular(2))),
                const SizedBox(width: 10),
                Container(width: 8, height: 8, decoration: BoxDecoration(color: _stateColor(state), shape: BoxShape.circle)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(word.term, style: T.w600(T.body2)),
                    Text(word.meaning, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text3)),
                    if (_tracks[word.course] != null)
                      Text(
                        [_tracks[word.course]!.$1, _tracks[word.course]!.$2].where((x) => x.isNotEmpty).join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: T.tiny.copyWith(color: _tracks[word.course]!.$3, fontSize: 10.5),
                      ),
                  ]),
                ),
                const Icon(Icons.chevron_right_rounded, size: 16, color: C.text3),
              ]),
            ),
          ),
        ),
      );
}

Future<void> _showWord(BuildContext context, VocabWord w) => showCenteredCard<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: C.bgRaised,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(18, 16, 18, 16), children: [
          Text(w.term, style: T.headline.copyWith(fontSize: 24, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          Text('MEANING', style: T.label.copyWith(color: C.text3, fontSize: 10, letterSpacing: 0.8)),
          const SizedBox(height: 4),
          Text(w.meaning, style: T.body2),
          if (w.usage.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text('HOW IT WAS USED', style: T.label.copyWith(color: C.text3, fontSize: 10, letterSpacing: 0.8)),
            const SizedBox(height: 4),
            Text('“${w.usage}”', style: T.body2.copyWith(fontStyle: FontStyle.italic, color: C.text2, height: 1.5)),
          ],
          if (w.module.isNotEmpty) ...[
            const SizedBox(height: 10),
            // BI26121517: the module it came from, in its track's colour, one tap away.
            InkWell(
              key: const Key('vocab-open-module'),
              borderRadius: BorderRadius.circular(10),
              onTap: w.file.isEmpty
                  ? null
                  : () {
                      Navigator.pop(ctx);
                      Navigator.of(context).push(MaterialPageRoute(builder: (_) => LessonScreen(course: w.course, file: w.file, title: w.module, status: '')));
                    },
              child: Container(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                decoration: BoxDecoration(
                  color: (_tracks[w.course]?.$3 ?? C.text3).withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: (_tracks[w.course]?.$3 ?? C.border).withValues(alpha: 0.35)),
                ),
                child: Row(children: [
                  Icon(Icons.menu_book_rounded, size: 15, color: _tracks[w.course]?.$3 ?? C.text3),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(TextSpan(children: [
                      if (_tracks[w.course] != null)
                        TextSpan(text: '${[_tracks[w.course]!.$1, _tracks[w.course]!.$2].where((x) => x.isNotEmpty).join(' · ')}\n',
                            style: T.tiny.copyWith(color: _tracks[w.course]!.$3)),
                      TextSpan(text: w.module, style: T.small.copyWith(color: C.text, fontWeight: FontWeight.w600)),
                    ])),
                  ),
                  if (w.file.isNotEmpty) const Icon(Icons.chevron_right_rounded, size: 16, color: C.text3),
                ]),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Text('IN OTHER LANGUAGES', style: T.label.copyWith(color: C.text3, fontSize: 10, letterSpacing: 0.8)),
          const SizedBox(height: 4),
          if (w.translations.isEmpty)
            Text('Translations arrive once the server has made them; they are then kept on this phone.', style: T.tiny.copyWith(color: C.text3))
          else
          for (final l in vocabLanguages)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                SizedBox(width: 80, child: Text(l, style: T.small.copyWith(color: C.text3))),
                Expanded(child: Text(w.translations[l] ?? '…', style: T.body2)),
              ]),
            ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () {
                  VocabProgress.instance.answer(w.term, knew: false);
                  Navigator.pop(ctx);
                },
                child: const Text('Not yet'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                onPressed: () {
                  VocabProgress.instance.answer(w.term, knew: true);
                  Navigator.pop(ctx);
                },
                child: const Text('Knew it'),
              ),
            ),
          ]),
        ]),
      ),
    );

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../services/course_standard.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../../util/markdown.dart';
import '../shell.dart' show SecondaryScreen;
import '../widgets/common.dart';
import 'learning.dart' show LessonScreen;
import 'package:isconl/ui/widgets/centered_card.dart';

/// Opens the course standards page as its own screen.
void openCourseStandards(BuildContext context) {
  Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => const SecondaryScreen(title: 'Course standards', child: CourseStandardsView()),
  ));
}

/// BI26112307: every archetype of the live course standard, each with when it is used, what it changes and one
/// live module written to it. Read from hub (`GET /api/learning/standard`, the standard's own §11), never copied
/// into the app, and kept on the phone so the page opens offline.
class CourseStandardsView extends StatefulWidget {
  const CourseStandardsView({super.key, this.refreshOnOpen = true});

  /// Tests turn this off so the page starts no network work of its own.
  final bool refreshOnOpen;

  @override
  State<CourseStandardsView> createState() => _CourseStandardsViewState();
}

class _CourseStandardsViewState extends State<CourseStandardsView> {
  final _standard = CourseStandard.instance;
  bool _loading = false;
  String? _problem;
  String _query = '';

  @override
  void initState() {
    super.initState();
    if (widget.refreshOnOpen) WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    final services = AppScope.maybeOf(context);
    if (services == null) return;
    setState(() => _loading = true);
    await _standard.ensureLoaded(services.api, services.db);
    // BI26121521: the kept section history, read alongside (never holding the page up).
    _standard.loadHistory(services.db).then((_) {
      if (mounted) setState(() {});
    });
    final problem = await _standard.refresh(services.api, services.db);
    // BI26120501: the whole standard, section by section (304 keeps the phone's copy).
    final fullProblem = await _standard.refreshFull(services.api, services.db);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _problem = problem ?? fullProblem;
    });
  }

  // BI26112924 (Sconl, 29 Nov 2026: "ensure the course standards are loaded and viewable and their interface elegant"):
  // a header card with the standard's version and how fresh the copy is, then the archetypes as a two-column grid of
  // tinted cards, each with its own icon and colour; a tap opens the centred detail card.
  static const _looks = <String, (IconData, Color)>{
    'conceptual': (Icons.lightbulb_rounded, Color(0xFFF2CC60)),
    'clinical': (Icons.medical_services_rounded, Color(0xFFFF7B72)),
    'skill-drill': (Icons.fitness_center_rounded, Color(0xFF3FB950)),
    'quantitative': (Icons.functions_rounded, Color(0xFF58A6FF)),
    'narrative': (Icons.auto_stories_rounded, Color(0xFFBC8CFF)),
    'books': (Icons.menu_book_rounded, Color(0xFFD29922)),
    'chronicle': (Icons.history_edu_rounded, Color(0xFFF778BA)),
    'document': (Icons.description_rounded, Color(0xFF39C5CF)),
    'platform-guide': (Icons.devices_rounded, Color(0xFF79C0FF)),
    'walkthrough': (Icons.route_rounded, Color(0xFFA8C95A)),
  };

  static (IconData, Color) lookOf(String name) =>
      _looks[name.toLowerCase().trim()] ?? (Icons.category_rounded, const Color(0xFF8B949E));

  Widget _header(int count) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: C.border),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [C.green.withValues(alpha: 0.16), C.panel],
          ),
        ),
        child: Row(children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(color: C.greenBg, borderRadius: BorderRadius.circular(14)),
            child: const Icon(Icons.verified_rounded, color: C.greenBright),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('COURSE STANDARD', style: T.label.copyWith(fontSize: 9, color: C.text3, letterSpacing: 1)),
              const SizedBox(height: 2),
              Text(_standard.current == null ? 'Not read yet' : 'Version ${_standard.current}',
                  key: const Key('standards-version'), style: T.title.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(
                [
                  if (_standard.updated.isNotEmpty) 'Updated ${_niceDate(_standard.updated)}',
                  if (_standard.sections.isNotEmpty) '${_standard.sections.length} sections',
                  '$count archetypes',
                ].join(' · '),
                style: T.tiny.copyWith(color: C.text3),
              ),
              if (_standard.servedAt != null)
                Text('Served live at ${_two(_standard.servedAt!.hour)}:${_two(_standard.servedAt!.minute)}, ${_standard.servedAt!.day}/${_standard.servedAt!.month}',
                    key: const Key('standards-served'), style: T.tiny.copyWith(color: C.greenDim)),
            ]),
          ),
          if (_loading) const MiniSpinner(),
        ]),
      );

  Widget _tile(StandardArchetype a, int i) {
    final (icon, color) = lookOf(a.name);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 300 + i * 60),
      curve: Curves.easeOutCubic,
      builder: (_, t, child) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, (1 - t) * 12), child: child)),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: Key('archetype-${a.name}'),
          borderRadius: BorderRadius.circular(16),
          onTap: () => _openArchetype(context, a),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: color.withValues(alpha: 0.3)),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [color.withValues(alpha: 0.14), color.withValues(alpha: 0.03)],
              ),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, size: 19, color: color),
              ),
              const SizedBox(height: 10),
              Text(a.name, style: T.body2.copyWith(fontWeight: FontWeight.w700, color: C.text)),
              const SizedBox(height: 4),
              Expanded(
                child: Text(a.usedFor.isEmpty ? 'Tap for what it changes.' : a.usedFor,
                    maxLines: 4, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text2, height: 1.4)),
              ),
              if (a.hasExample)
                Row(children: [
                  Icon(Icons.play_circle_outline_rounded, size: 12, color: color),
                  const SizedBox(width: 4),
                  Text('Example', style: T.tiny.copyWith(color: color, fontWeight: FontWeight.w600)),
                ]),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _standard,
      builder: (context, _) {
        final list = _standard.archetypes;
        if (list.isEmpty && _standard.sections.isEmpty) {
          if (_loading && _standard.current == null) return const Center(child: CircularProgressIndicator());
          // BI26112934: never a blank page. The version when one is known, the real reason, and a way to try again.
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              key: const Key('standards-empty'),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                if (_standard.current != null) ...[_header(0), const SizedBox(height: 14)],
                EmptyState(
                  _standard.current == null ? 'The standard has not loaded' : 'No archetypes yet',
                  _problem ?? 'The course standard has not been read from the server yet. Pull down to load it.',
                  icon: Icons.menu_book_rounded,
                ),
                const SizedBox(height: 8),
                Center(
                  child: FilledButton.tonalIcon(
                    key: const Key('standards-retry'),
                    onPressed: _loading ? null : _refresh,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(_loading ? 'Loading...' : 'Try again'),
                  ),
                ),
              ],
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              _header(list.length),
              if (_problem != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_problem!, style: T.tiny.copyWith(color: C.text3)),
                ),
              const SizedBox(height: 14),
              Text(
                'An archetype changes which parts of a module carry the weight, never the shape. Tap one for when it '
                'is used, what it changes and a live example.',
                style: T.small.copyWith(color: C.text2, height: 1.45),
              ),
              const SizedBox(height: 12),
              LayoutBuilder(builder: (context, c) {
                final cols = c.maxWidth > 620 ? 3 : 2;
                return GridView.count(
                  crossAxisCount: cols,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 0.92,
                  children: [for (var i = 0; i < list.length; i++) _tile(list[i], i)],
                );
              }),
              ..._contents(context),
            ],
          ),
        );
      },
    );
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _niceDate(String iso) {
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day} ${m[d.month - 1]} ${d.year}';
  }

  /// BI26120501: the whole standard: a search box and the contents, each section opening in the module reader.
  List<Widget> _contents(BuildContext context) {
    final all = _standard.sections;
    if (all.isEmpty) return const [];
    final q = _query.trim().toLowerCase();
    final hits = q.isEmpty
        ? all
        : all.where((x) => x.title.toLowerCase().contains(q) || x.markdown.toLowerCase().contains(q)).toList();
    return [
      const SizedBox(height: 22),
      Row(children: [
        Text('The standard', style: T.title.copyWith(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(width: 8),
        Text('${all.length} sections', style: T.tiny.copyWith(color: C.text3)),
      ]),
      const SizedBox(height: 10),
      TextField(
        key: const Key('standards-search'),
        onChanged: (v) => setState(() => _query = v),
        decoration: InputDecoration(
          isDense: true,
          prefixIcon: const Icon(Icons.search_rounded, size: 20),
          hintText: 'Search every rule',
          filled: true,
          fillColor: C.surface,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: C.border)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: C.border)),
        ),
      ),
      const SizedBox(height: 8),
      if (hits.isEmpty)
        Padding(padding: const EdgeInsets.all(16), child: Text('No section mentions "$_query".', style: T.small.copyWith(color: C.text3))),
      for (final x in hits)
        _SectionRow(
          section: x,
          snippet: q.isEmpty ? null : _snippet(x.markdown, q),
          onTap: () => _openSection(context, all.indexOf(x), q),
          changes: _standard.history[x.id] ?? const [],
          onChanges: () => _openChanges(context, x, _standard.history[x.id] ?? const []),
        ),
    ];
  }

  static String? _snippet(String md, String q) {
    final i = md.toLowerCase().indexOf(q);
    if (i < 0) return null;
    final a = (i - 50).clamp(0, md.length), b = (i + q.length + 70).clamp(0, md.length);
    return '${a > 0 ? '…' : ''}${md.substring(a, b).replaceAll(RegExp(r'[\n*`#>|]+'), ' ').trim()}${b < md.length ? '…' : ''}';
  }

  /// BI26121521: what changed in a section, newest change first, as a pop-up: removed lines struck in red, added lines
  /// in green, the rest quiet.
  void _openChanges(BuildContext context, StandardSection x, List<SectionChange> changes) {
    if (changes.isEmpty) return;
    var idx = 0;
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        final c = changes[idx];
        final after = idx == 0 ? x.markdown : changes[idx - 1].markdown;
        final diff = lineDiff(c.markdown, after).where((d) => d.$2.trim().isNotEmpty).toList();
        final shown = diff.where((d) => d.$1 != 0).length > 60 ? diff.where((d) => d.$1 != 0).toList() : diff;
        return Dialog(
          backgroundColor: C.panel,
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 40),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: C.border)),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 640, maxHeight: MediaQuery.of(ctx).size.height * 0.85),
            child: Column(key: const Key('standards-changes'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 8, 4),
                child: Row(children: [
                  Expanded(child: Text('What changed in ${x.shortTitle}', style: T.title.copyWith(fontWeight: FontWeight.w700))),
                  IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => Navigator.pop(ctx)),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  for (var i = 0; i < changes.length; i++)
                    ChoiceChip(
                      label: Text('${changes[i].version.isEmpty ? '' : '${changes[i].version} → '}${changes[i].newVersion} · ${changes[i].at.day}/${changes[i].at.month}',
                          style: T.tiny),
                      selected: idx == i,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => set(() => idx = i),
                    ),
                ]),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 20), shrinkWrap: true, children: [
                  for (final (kind, line) in shown)
                    Container(
                      margin: const EdgeInsets.only(bottom: 3),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: kind == 1 ? C.greenBg : (kind == -1 ? C.redBg : Colors.transparent),
                        borderRadius: BorderRadius.circular(6),
                        border: kind == 0 ? null : Border(left: BorderSide(color: kind == 1 ? C.green : C.red, width: 2)),
                      ),
                      child: Text(
                        line,
                        style: T.small.copyWith(
                          color: kind == 0 ? C.text3 : C.text,
                          decoration: kind == -1 ? TextDecoration.lineThrough : null,
                          decorationColor: C.red,
                          height: 1.4,
                        ),
                      ),
                    ),
                ]),
              ),
            ]),
          ),
        );
      }),
    );
  }

  void _openSection(BuildContext context, int index, String query) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => _SectionReader(sections: _standard.sections, start: index, version: _standard.current ?? '')));
  }

  void _openArchetype(BuildContext context, StandardArchetype a) {
    showCenteredCard<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.panel,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: lookOf(a.name).$2.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(12)),
                    child: Icon(lookOf(a.name).$1, color: lookOf(a.name).$2),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(a.name, style: T.title.copyWith(fontWeight: FontWeight.w800))),
                  IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(sheet)),
                ]),
                const SectionLabel('When it is used'),
                Text(a.usedFor.isEmpty ? 'The standard does not say yet.' : a.usedFor, style: T.body),
                const SectionLabel('What it changes'),
                Text(a.explanation.isEmpty ? 'The standard does not explain this one yet.' : a.explanation, style: T.body),
                // BI26121521 (Sconl, 15 Dec 2026: "show the modules using the archetypes, or the courses because we
                // have a lot of modules"): the courses with a module written to it, and how many.
                ...() {
                  final used = coursesUsingArchetype(AppScope.maybeOf(context)?.store.learning.value, a.name);
                  return [
                    SectionLabel(used.isEmpty ? 'Courses using it' : 'Courses using it · ${used.length}'),
                    if (used.isEmpty)
                      Text('No course on this phone uses it yet.', style: T.small.copyWith(color: C.text3))
                    else
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        for (final (title, n) in used.take(24))
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(color: lookOf(a.name).$2.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(20)),
                            child: Text('$title · $n', style: T.tiny.copyWith(color: C.text)),
                          ),
                      ]),
                  ];
                }(),
                const SectionLabel('Example'),
                if (a.hasExample)
                  Panel(
                    key: Key('archetype-example-${a.name}'),
                    onTap: () {
                      Navigator.pop(sheet);
                      openStandardExample(context, a);
                    },
                    child: Row(
                      children: [
                        Expanded(child: Text(a.exampleTitle.isEmpty ? a.exampleModule : a.exampleTitle, style: T.body)),
                        const Icon(Icons.chevron_right_rounded, color: C.text3),
                      ],
                    ),
                  )
                else
                  Text('No live module uses this archetype yet.', style: T.small.copyWith(color: C.text3)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// BI26121521: (course title, modules) for every course with a module of [archetype], most modules first. Pure.
List<(String, int)> coursesUsingArchetype(dynamic learning, String archetype) {
  final want = archetype.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  final out = <(String, int)>[];
  for (final c in fmt.lm(fmt.m(learning)['courses'])) {
    var n = 0;
    for (final l in fmt.lm(c['lessons'])) {
      if (fmt.s(l['archetype']).toLowerCase().replaceAll(RegExp(r'[^a-z]'), '') == want) n++;
    }
    if (n > 0) out.add((fmt.s(c['TITLE'] ?? c['title']).isEmpty ? fmt.s(c['ID'] ?? c['id']) : fmt.s(c['TITLE'] ?? c['title']), n));
  }
  out.sort((a, b) => b.$2.compareTo(a.$2));
  return out;
}

/// Opens the example module of an archetype from the phone's library, or says plainly why it cannot.
void openStandardExample(BuildContext context, StandardArchetype a) {
  final lessons = AppScope.maybeOf(context)?.modules.lessonsOf(a.exampleCourse) ?? const <Map<String, dynamic>>[];
  final target = lessons.where((l) => fmt.s(l['moduleId']) == a.exampleModule).toList();
  if (target.isEmpty) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: Text(lessons.isEmpty
            ? 'That module is not on this phone yet. Connect to the server once to load the ${a.exampleCourse} course.'
            : 'That module is not in the library yet.')));
    return;
  }
  Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => LessonScreen(
        course: a.exampleCourse,
        file: fmt.s(target.first['file']),
        title: fmt.s(target.first['title']),
        status: fmt.s(target.first['status']),
        allLessons: lessons,
      ),
    ),
  );
}


class _SectionRow extends StatelessWidget {
  const _SectionRow({required this.section, required this.onTap, this.snippet, this.changes = const [], this.onChanges});
  final StandardSection section;
  final VoidCallback onTap;
  final String? snippet;
  final List<SectionChange> changes;
  final VoidCallback? onChanges;

  @override
  Widget build(BuildContext context) {
    final words = RegExp(r'\S+').allMatches(section.markdown).length;
    return InkWell(
      key: Key('standards-section-${section.id}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 34,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: section.number.isEmpty ? C.surface : C.greenBg, borderRadius: BorderRadius.circular(8)),
            child: section.number.isEmpty
                ? Icon(Icons.notes_rounded, size: 15, color: C.text3)
                : Text('§${section.number}', style: T.monoSmall.copyWith(color: C.greenBright, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(section.shortTitle, style: T.body2.copyWith(fontWeight: FontWeight.w600, color: C.text)),
              const SizedBox(height: 2),
              Text(snippet ?? '${(words / 230).ceil()} min read', maxLines: 2, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text3, height: 1.4)),
            ]),
          ),
          // BI26121521: a section that changed shows a small amber dot with the date; tap it for what changed.
          if (changes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Material(
                color: C.amberBg,
                shape: const StadiumBorder(),
                child: InkWell(
                  key: Key('standards-changed-${section.id}'),
                  customBorder: const StadiumBorder(),
                  onTap: onChanges,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Container(width: 6, height: 6, decoration: const BoxDecoration(color: C.amber, shape: BoxShape.circle)),
                      const SizedBox(width: 5),
                      Text('changed ${changes.first.at.day}/${changes.first.at.month}', style: T.tiny.copyWith(color: C.amber, fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ),
              ),
            ),
          Icon(Icons.chevron_right_rounded, color: C.text3, size: 18),
        ]),
      ),
    );
  }
}

/// One section at a time in the module reader's typography; swipe or use the arrows for the next and previous.
class _SectionReader extends StatefulWidget {
  const _SectionReader({required this.sections, required this.start, required this.version});
  final List<StandardSection> sections;
  final int start;
  final String version;

  @override
  State<_SectionReader> createState() => _SectionReaderState();
}

class _SectionReaderState extends State<_SectionReader> {
  late final PageController _pages = PageController(initialPage: widget.start);
  late int _i = widget.start;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int d) => _pages.animateToPage(_i + d, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);

  @override
  Widget build(BuildContext context) {
    final s = widget.sections[_i];
    return Scaffold(
      backgroundColor: C.bg,
      appBar: AppBar(
        backgroundColor: C.bg,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.number.isEmpty ? 'Course standard' : 'Section ${s.number}', style: T.tiny.copyWith(color: C.text3)),
          Text(s.shortTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.body.copyWith(fontWeight: FontWeight.w700)),
        ]),
        actions: [
          IconButton(tooltip: 'Previous section', onPressed: _i > 0 ? () => _go(-1) : null, icon: const Icon(Icons.chevron_left_rounded)),
          IconButton(tooltip: 'Next section', onPressed: _i < widget.sections.length - 1 ? () => _go(1) : null, icon: const Icon(Icons.chevron_right_rounded)),
        ],
      ),
      body: PageView.builder(
        key: const Key('standards-reader'),
        controller: _pages,
        itemCount: widget.sections.length,
        onPageChanged: (i) => setState(() => _i = i),
        itemBuilder: (context, i) {
          final x = widget.sections[i];
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 48),
            children: [
              Text(x.heading, style: T.headline.copyWith(fontSize: 22, fontWeight: FontWeight.w800, height: 1.25)),
              const SizedBox(height: 4),
              Text('Course standard ${widget.version}', style: T.tiny.copyWith(color: C.text3)),
              const SizedBox(height: 16),
              Markdown(x.markdown, variant: MarkdownVariant.reading),
              const SizedBox(height: 24),
              Text('${i + 1} of ${widget.sections.length}', textAlign: TextAlign.center, style: T.tiny.copyWith(color: C.text3)),
            ],
          );
        },
      ),
    );
  }
}

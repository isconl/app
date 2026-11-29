import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../services/course_standard.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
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
    final problem = await _standard.refresh(services.api, services.db);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _problem = problem;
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
              Text('$count archetypes · every module is written to one', style: T.tiny.copyWith(color: C.text3)),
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
        if (list.isEmpty) {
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
            ],
          ),
        );
      },
    );
  }

  void _openArchetype(BuildContext context, StandardArchetype a) {
    showCenteredCard<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.panel,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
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

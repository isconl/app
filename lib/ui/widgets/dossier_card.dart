/// BI26121332: a person's dossier, drawn from its parts (lib/services/dossier.dart): the photo from hold, wants and
/// needs as carrot and stick side by side, the inferences, the prose sections, the files linked from hold (one copy,
/// opened in place), the stylus card and the change log as a timeline. The text is cached on the phone after the first
/// load and prefetched on every pull, so it reads offline. Private to Sconl.
library;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../data/hold_media.dart';
import '../../services/dossier.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../../util/markdown.dart';
import '../views/hold_gallery.dart' show openHoldFileExternally, openHoldMediaFile;
import 'common.dart';

/// The cache key and path of a person's dossier, shared with the prefetch after every pull.
String dossierPath(String personId) => '/api/circle/dia?id=$personId';

class DossierCard extends StatelessWidget {
  const DossierCard({super.key, required this.personId, required this.name, this.person = const {}});
  final String personId, name;

  /// The register's row, for the header (role, circle, last touch).
  final Map<String, dynamic> person;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final snap = services.store.detail('dia', personId, dossierPath(personId));
    return ListenableBuilder(
      listenable: snap,
      builder: (context, _) {
        final content = fmt.s(fmt.m(snap.value)['content']);
        if (content.isEmpty) {
          // Coordinator, 15 Dec 2026: no contact opens empty. With no dossier file, the people row itself is drawn in
          // the dossier layout; while it loads, a small spinner sits under the header.
          final card = dossierFromPerson(person);
          return Column(
            key: const Key('dossier-empty'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (snap.loading) ...[
                DossierHeader(name: name, person: person),
                const SizedBox(height: 10),
                const Center(child: MiniSpinner()),
              ] else ...[
                DossierBody(dossier: card, name: name, person: person),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: Text('From the contact card. A full dossier has not been written yet.', style: T.tiny.copyWith(color: C.text3))),
                  TextButton(onPressed: () => snap.refresh(cold: true), child: const Text('Check again')),
                ]),
              ],
            ],
          );
        }
        return DossierBody(dossier: parseDossier(content), name: name, person: person, fetchedAt: snap.fetchedAt);
      },
    );
  }
}

/// The dossier a people row gives on its own: its fields as the At a glance card, nothing invented.
Dossier dossierFromPerson(Map<String, dynamic> p) {
  String v(String k) {
    final x = fmt.s(p[k]).isNotEmpty ? fmt.s(p[k]) : fmt.s(p[k.toLowerCase()]);
    return x == '-' ? '' : x;
  }

  final glance = <String>[
    for (final (k, label) in const [
      ('CIRCLE', 'Circle'),
      ('GROUP', 'Group'),
      ('ROLE', 'Role'),
      ('MET', 'Met'),
      ('CHANNEL', 'Channel'),
      ('CADENCE', 'Keep in touch'),
      ('NOTE', 'Note'),
      ('REMEMBER', 'Remember'),
    ])
      if (v(k).isNotEmpty) '**$label:** ${v(k)}',
  ];
  final last = fmt.s(p['lastTouch']);
  return parseDossier([
    '## At a glance',
    for (final g in glance) '- $g',
    if (last.isNotEmpty) '- **Last touch:** $last',
  ].join('\n'));
}

class DossierBody extends StatelessWidget {
  const DossierBody({super.key, required this.dossier, required this.name, this.person = const {}, this.fetchedAt});
  final Dossier dossier;
  final String name;
  final Map<String, dynamic> person;
  final DateTime? fetchedAt;

  static Widget _label(String s, {Color? color}) =>
      Text(s.toUpperCase(), style: T.monoSmall.copyWith(fontSize: 10, color: color ?? C.text3, letterSpacing: 0.9));

  @override
  Widget build(BuildContext context) {
    final d = dossier;
    return Column(
      key: const Key('dossier'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DossierHeader(name: name, person: person, dossier: d, fetchedAt: fetchedAt),
        if (d.career.isNotEmpty) ...[
          const SizedBox(height: 14),
          CareerTimeline(steps: d.career),
        ],
        if (d.glance.isNotEmpty) ...[
          const SizedBox(height: 10),
          Panel(
            key: const Key('dossier-glance'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _label('At a glance'),
                const SizedBox(height: 8),
                for (final g in d.glance)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Builder(builder: (context) {
                      final (line, tags) = splitEvidence(g);
                      final at = line.indexOf(': ');
                      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text.rich(TextSpan(children: [
                          if (at > 0)
                            TextSpan(
                              text: '${line.substring(0, at)}  ',
                              style: T.small.copyWith(color: C.text3, fontWeight: FontWeight.w600),
                            ),
                          TextSpan(text: at > 0 ? line.substring(at + 2) : line, style: T.small),
                        ])),
                        if (tags.isNotEmpty) EvidenceChips(tags),
                      ]);
                    }),
                  ),
              ],
            ),
          ),
        ],
        if (d.carrot.isNotEmpty || d.stick.isNotEmpty) ...[
          const SizedBox(height: 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _List(key: const Key('dossier-carrot'), title: 'Carrot · wants', color: C.green, items: d.carrot),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _List(
                    key: const Key('dossier-stick'),
                    title: 'Stick · pressures',
                    color: C.amber,
                    items: d.stick,
                  ),
                ),
              ],
            ),
          ),
        ],
        if (d.inferences.isNotEmpty) ...[
          const SizedBox(height: 10),
          _List(
            key: const Key('dossier-inferences'),
            title: 'Read between the lines',
            color: C.violet,
            items: d.inferences,
          ),
        ],
        for (final s in d.sections) ...[
          const SizedBox(height: 10),
          Panel(
            padding: EdgeInsets.zero,
            child: Material(
              type: MaterialType.transparency,
              child: Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  key: Key('dossier-section-${s.title}'),
                  initiallyExpanded: d.sections.indexOf(s) < 1 || s.title.toLowerCase().contains('relationship'),
                  title: _label(s.title, color: C.text2),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  children: [Markdown(quietEvidence(s.body))],
                ),
              ),
            ),
          ),
        ],
        if (d.files.isNotEmpty || d.stylus.isNotEmpty) ...[
          const SizedBox(height: 10),
          Panel(
            key: const Key('dossier-files'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _label('Linked'),
                const SizedBox(height: 6),
                if (d.stylus.isNotEmpty)
                  _LinkRow(icon: Icons.draw_outlined, title: 'Stylus card', subtitle: d.stylus, onTap: null),
                for (final f in d.files)
                  _LinkRow(
                    icon: _iconFor(f.path),
                    title: f.title,
                    subtitle: 'hold · ${f.path.split('/').last}',
                    onTap: () {
                      final item = HoldMediaItem(
                        path: f.path,
                        name: f.path.split('/').last,
                        kind: _kindOf(f.path),
                        thumb: 'ready',
                      );
                      _isImage(f.path) ? openHoldMediaFile(context, item) : openHoldFileExternally(context, item);
                    },
                  ),
              ],
            ),
          ),
        ],
        if (d.changes.isNotEmpty) ...[
          const SizedBox(height: 10),
          Panel(
            key: const Key('dossier-changes'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _label('Change log'),
                const SizedBox(height: 8),
                for (var i = 0; i < d.changes.length && i < 12; i++)
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: 14,
                          child: Column(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                margin: const EdgeInsets.only(top: 5),
                                decoration: const BoxDecoration(color: C.green, shape: BoxShape.circle),
                              ),
                              if (i < d.changes.length - 1 && i < 11)
                                Expanded(child: Container(width: 1.5, color: C.border)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (d.changes[i].date.isNotEmpty)
                                  Text(d.changes[i].date, style: T.monoSmall.copyWith(color: C.greenBright)),
                                Text(d.changes[i].text, style: T.small.copyWith(color: C.text2)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  static bool _isImage(String p) => RegExp(r'\.(jpe?g|png|webp|gif|heic)$', caseSensitive: false).hasMatch(p);
  static String _kindOf(String p) => _isImage(p)
      ? 'image'
      : RegExp(r'\.(mp4|mov|m4v|webm)$', caseSensitive: false).hasMatch(p)
      ? 'video'
      : RegExp(r'\.(mp3|m4a|ogg|opus|wav)$', caseSensitive: false).hasMatch(p)
      ? 'audio'
      : 'file';
  static IconData _iconFor(String p) => switch (_kindOf(p)) {
    'image' => Icons.image_outlined,
    'video' => Icons.movie_outlined,
    'audio' => Icons.graphic_eq_rounded,
    _ => Icons.description_outlined,
  };
}

class _List extends StatelessWidget {
  const _List({super.key, required this.title, required this.color, required this.items});
  final String title;
  final Color color;
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title.toUpperCase(), style: T.monoSmall.copyWith(fontSize: 10, color: color, letterSpacing: 0.9)),
          const SizedBox(height: 6),
          if (items.isEmpty) Text('Nothing yet', style: T.tiny.copyWith(color: C.text3)),
          for (final s in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Builder(builder: (context) {
                      final (line, tags) = splitEvidence(s);
                      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(line, style: T.small),
                        if (tags.isNotEmpty) EvidenceChips(tags),
                      ]);
                    }),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title, subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(10),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Icon(icon, size: 18, color: C.text2),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: T.body2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.tiny.copyWith(color: C.text3),
                ),
              ],
            ),
          ),
          if (onTap != null) const Icon(Icons.open_in_new_rounded, size: 15, color: C.text3),
        ],
      ),
    ),
  );
}

class _Photo extends StatelessWidget {
  const _Photo({required this.path, required this.name, this.size = 64});
  final String path, name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initials = name.trim().isEmpty
        ? '?'
        : name.trim().split(RegExp(r'\s+')).take(2).map((w) => w[0].toUpperCase()).join();
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(color: C.greenBg2, shape: BoxShape.circle),
      child: Text(initials, style: T.title.copyWith(color: C.greenBright, fontSize: size * 0.34)),
    );
    if (path.isEmpty) return fallback;
    final media = HoldMediaApi(AppScope.of(context).api);
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: CachedNetworkImage(
          key: const Key('dossier-photo'),
          imageUrl: media.thumbUrl(path),
          httpHeaders: media.headers,
          cacheKey: 'dossier-photo:$path',
          fit: BoxFit.cover,
          placeholder: (_, _) => fallback,
          errorWidget: (_, _, _) => fallback,
        ),
      ),
    );
  }
}

/// The dossier's header: photo, name, role, circle and last touch, then how fresh the read is.
class DossierHeader extends StatelessWidget {
  const DossierHeader({super.key, required this.name, this.person = const {}, this.dossier, this.fetchedAt});
  final String name;
  final Map<String, dynamic> person;
  final Dossier? dossier;
  final DateTime? fetchedAt;

  @override
  Widget build(BuildContext context) {
    final d = dossier;
    final role = fmt.s(person['ROLE']);
    final circle = fmt.s(person['CIRCLE']);
    final last = fmt.s(person['lastTouch']);
    final summary = d?.summary ?? '';
    // BI26121506 (Sconl, 15 Dec 2026: "more elegant and more beautiful"): a centred hero, the photo in a soft ring,
    // the name large, then role, a one-line summary and the chips.
    return Container(
      key: const Key('dossier-header'),
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Sz.rCard),
        border: Border.all(color: C.border),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [C.green.withValues(alpha: 0.12), C.surface, C.surface],
          stops: const [0, 0.55, 1],
        ),
      ),
      child: Stack(
        children: [
          const Positioned(top: 0, right: 0, child: Icon(Icons.lock_outline_rounded, size: 15, color: C.text3)),
          Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: SweepGradient(colors: [C.greenBright, C.cyan, C.violet, C.greenBright]),
                ),
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: C.surface),
                  child: _Photo(path: d?.photo ?? '', name: name, size: 84),
                ),
              ),
              const SizedBox(height: 12),
              Text(name, textAlign: TextAlign.center, style: T.title.copyWith(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.2)),
              if (role.isNotEmpty && role != '-') ...[
                const SizedBox(height: 4),
                Text(role, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.body2.copyWith(color: C.text2)),
              ],
              if (summary.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(summary, key: const Key('dossier-summary'), textAlign: TextAlign.center, style: T.small.copyWith(color: C.text3, height: 1.45, fontStyle: FontStyle.italic)),
              ],
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (circle.isNotEmpty && circle != '-') _chip(circle, C.greenBright),
                  _chip(last.isEmpty ? 'no touch yet' : 'touched ${fmt.ago(last)}', C.text3),
                  if (d != null && d.revision.isNotEmpty) _chip('rev ${d.revision.split(' (').first}', C.text3),
                  if (d != null && d.revision.isEmpty && d.updated.isNotEmpty) _chip('updated ${d.updated}', C.text3),
                ],
              ),
              if (fetchedAt != null) ...[
                const SizedBox(height: 6),
                Text('On this phone since ${fmt.ago(fetchedAt!.toIso8601String())}', style: T.tiny.copyWith(color: C.text3)),
              ],
            ],
          ),
        ],
      ),
    );
  }

  static Widget _chip(String s, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.30)),
        ),
        child: Text(s, style: T.tiny.copyWith(color: color)),
      );
}

/// Quiet chips for a claim's evidence: OBSERVED (seen in a message, a call, a record) or INFERRED (a read). A tap
/// shows where it came from.
class EvidenceChips extends StatelessWidget {
  const EvidenceChips(this.tags, {super.key});
  final List<Evidence> tags;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Wrap(
          spacing: 4,
          runSpacing: 3,
          children: [
            for (final t in tags)
              Tooltip(
                message: t.detail.isEmpty ? t.kind : '${t.kind}: ${t.detail}',
                triggerMode: TooltipTriggerMode.tap,
                child: Container(
                  key: Key('evidence-${t.kind}'),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: (t.kind == 'observed' ? C.blue : C.violet).withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    t.kind.toUpperCase(),
                    style: T.monoSmall.copyWith(
                      fontSize: 8.5,
                      letterSpacing: 0.8,
                      color: t.kind == 'observed' ? C.blue : C.violet,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
}

/// BI26121506 (Sconl, 15 Dec 2026: "a timeline of their careers, presented aesthetically"): years on a rail at the
/// left, a marker per role on a thin line, the current role lit and marked NOW, the organisation and place beneath.
class CareerTimeline extends StatelessWidget {
  const CareerTimeline({super.key, required this.steps});
  final List<CareerStep> steps;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('dossier-career'),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      decoration: BoxDecoration(
        color: C.panel,
        borderRadius: BorderRadius.circular(Sz.rCard),
        border: Border.all(color: C.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            const Icon(Icons.timeline_rounded, size: 15, color: C.greenBright),
            const SizedBox(width: 6),
            Text('CAREER', style: T.monoSmall.copyWith(fontSize: 10, color: C.text2, letterSpacing: 1.2)),
            const Spacer(),
            Text('${steps.length} ${steps.length == 1 ? 'role' : 'roles'}', style: T.tiny.copyWith(color: C.text3)),
          ]),
          const SizedBox(height: 14),
          for (var i = 0; i < steps.length; i++) _step(steps[i], first: i == 0, last: i == steps.length - 1),
        ],
      ),
    );
  }

  Widget _step(CareerStep s, {required bool first, required bool last}) {
    final lit = s.current;
    final to = s.toYear.isEmpty ? '?' : s.toYear;
    final years = s.undated ? '' : (s.fromYear == to ? s.fromYear : '${s.fromYear}\n$to');
    return IntrinsicHeight(
      key: Key('career-${s.fromYear}-${s.role}'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 40,
            child: Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Text(
                years,
                textAlign: TextAlign.right,
                style: T.monoSmall.copyWith(fontSize: 10.5, height: 1.35, color: lit ? C.greenBright : C.text3),
              ),
            ),
          ),
          SizedBox(
            width: 28,
            child: Column(children: [
              Container(width: 1.5, height: 4, color: first ? Colors.transparent : C.border),
              Container(
                width: lit ? 12 : 9,
                height: lit ? 12 : 9,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: lit ? C.green : C.surface,
                  border: Border.all(color: lit ? C.greenBright : C.borderMid, width: 1.5),
                  boxShadow: lit ? [BoxShadow(color: C.greenGlow, blurRadius: 8)] : null,
                ),
              ),
              Expanded(child: Container(width: 1.5, color: last ? Colors.transparent : C.border)),
            ]),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: Text(s.role, style: T.body2.copyWith(color: C.text, fontWeight: lit ? FontWeight.w700 : FontWeight.w600))),
                    if (lit)
                      Container(
                        margin: const EdgeInsets.only(left: 6, top: 1),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(color: C.greenBg, borderRadius: BorderRadius.circular(6)),
                        child: Text('NOW', style: T.monoSmall.copyWith(fontSize: 8.5, letterSpacing: 0.9, color: C.greenBright)),
                      ),
                  ]),
                  if (s.org.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(s.org, style: T.small.copyWith(color: C.text2)),
                  ],
                  if (s.place.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Row(children: [
                      const Icon(Icons.place_outlined, size: 11, color: C.text3),
                      const SizedBox(width: 3),
                      Flexible(child: Text(s.place, style: T.tiny.copyWith(color: C.text3))),
                    ]),
                  ],
                  if (s.undated) ...[
                    const SizedBox(height: 2),
                    Text('date not on record', key: const Key('career-undated'), style: T.tiny.copyWith(color: C.text3, fontStyle: FontStyle.italic)),
                  ],
                  if (s.note.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(s.note, style: T.tiny.copyWith(color: C.text3, height: 1.4)),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

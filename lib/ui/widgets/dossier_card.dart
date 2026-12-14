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
  const DossierCard({super.key, required this.personId, required this.name});
  final String personId, name;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final snap = services.store.detail('dia', personId, dossierPath(personId));
    return ListenableBuilder(
      listenable: snap,
      builder: (context, _) {
        final content = fmt.s(fmt.m(snap.value)['content']);
        if (content.isEmpty) {
          return Panel(
            key: const Key('dossier-empty'),
            child: Row(
              children: [
                if (snap.loading) ...[const MiniSpinner(), const SizedBox(width: 10)],
                Expanded(
                  child: Text(
                    snap.loading
                        ? 'Opening the dossier…'
                        : 'No dossier on file yet. Once loaded it stays on this phone for offline reading.',
                    style: T.small,
                  ),
                ),
                if (!snap.loading) TextButton(onPressed: () => snap.refresh(cold: true), child: const Text('Load')),
              ],
            ),
          );
        }
        return DossierBody(dossier: parseDossier(content), name: name, fetchedAt: snap.fetchedAt);
      },
    );
  }
}

class DossierBody extends StatelessWidget {
  const DossierBody({super.key, required this.dossier, required this.name, this.fetchedAt});
  final Dossier dossier;
  final String name;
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
        Panel(
          child: Row(
            children: [
              _Photo(path: d.photo, name: name),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: T.title),
                    const SizedBox(height: 2),
                    Text(
                      [
                        'Dossier',
                        if (d.updated.isNotEmpty) 'updated ${d.updated}',
                        if (d.changes.isNotEmpty) '${d.changes.length} change${d.changes.length == 1 ? '' : 's'}',
                      ].join(' · '),
                      style: T.tiny.copyWith(color: C.text3),
                    ),
                    if (fetchedAt != null)
                      Text(
                        'On this phone since ${fmt.ago(fetchedAt!.toIso8601String())}',
                        style: T.tiny.copyWith(color: C.text3),
                      ),
                  ],
                ),
              ),
              const Icon(Icons.lock_outline_rounded, size: 16, color: C.text3),
            ],
          ),
        ),
        if (d.carrot.isNotEmpty || d.stick.isNotEmpty) ...[
          const SizedBox(height: 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _List(
                    key: const Key('dossier-carrot'),
                    title: 'Carrot · wants',
                    color: C.green,
                    items: d.carrot,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _List(key: const Key('dossier-stick'), title: 'Stick · needs', color: C.amber, items: d.stick),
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
                  initiallyExpanded: d.sections.indexOf(s) < 2,
                  title: _label(s.title, color: C.text2),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  children: [Markdown(s.body)],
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
                  Expanded(child: Text(s, style: T.small)),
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
  const _Photo({required this.path, required this.name});
  final String path, name;

  @override
  Widget build(BuildContext context) {
    final initials = name.trim().isEmpty
        ? '?'
        : name.trim().split(RegExp(r'\s+')).take(2).map((w) => w[0].toUpperCase()).join();
    final fallback = Container(
      width: 64,
      height: 64,
      alignment: Alignment.center,
      decoration: const BoxDecoration(color: C.greenBg2, shape: BoxShape.circle),
      child: Text(initials, style: T.title.copyWith(color: C.greenBright)),
    );
    if (path.isEmpty) return fallback;
    final media = HoldMediaApi(AppScope.of(context).api);
    return ClipOval(
      child: SizedBox(
        width: 64,
        height: 64,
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

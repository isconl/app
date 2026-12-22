import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:isconl/ui/widgets/centered_card.dart';

import '../../api/client.dart';
import '../../app_scope.dart';
import '../../data/hold_media.dart';
import '../../theme.dart';
import '../widgets/common.dart';
import '../widgets/hold_video.dart';
import 'hold_gallery.dart';

/// The Hub player's videos (5 Dec 2026, Sconl: "the media player in hub should be able to access and play videos from
/// hold"): every video in hold, newest first, with its frame and length. A tap plays it full screen with the video
/// player's controls; swiping moves to the next video.
Future<void> showHoldVideos(BuildContext context) {
  final media = HoldMediaApi(AppScope.of(context).api);
  return showCenteredCard<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.panel,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => _VideosList(media: media, scroll: scroll),
    ),
  );
}

class _VideosList extends StatefulWidget {
  const _VideosList({required this.media, required this.scroll});
  final HoldMediaApi media;
  final ScrollController scroll;

  @override
  State<_VideosList> createState() => _VideosListState();
}

class _VideosListState extends State<_VideosList> {
  final List<HoldMediaItem> _items = [];
  String? _next, _error;
  bool _loading = false;
  int _total = 0;

  @override
  void initState() {
    super.initState();
    widget.scroll.addListener(() {
      if (widget.scroll.position.extentAfter < 800) _load();
    });
    _load(first: true);
  }

  Future<void> _load({bool first = false}) async {
    if (_loading || (!first && _next == null)) return;
    setState(() => _loading = true);
    try {
      final p = await widget.media.page(kind: 'video', cursor: first ? null : _next, limit: 60);
      if (!mounted) return;
      setState(() {
        _items.addAll(p.items);
        _next = p.next;
        _total = p.total;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'The videos could not be loaded.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _play(int i) {
    Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.black,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) => HoldMediaViewer(media: widget.media, items: _items, start: i, loadMore: () async {
        await _load();
        return _items;
      }),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      const SizedBox(height: 8),
      Container(width: 36, height: 4, decoration: BoxDecoration(color: C.borderMid, borderRadius: BorderRadius.circular(2))),
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
        child: Row(children: [
          Text('Videos', style: T.title.copyWith(fontSize: 16)),
          const SizedBox(width: 8),
          if (_total > 0) Text('$_total in hold', style: T.tiny.copyWith(color: C.text3)),
        ]),
      ),
      Expanded(
        child: _items.isEmpty
            ? (_loading
                ? const Center(child: MiniSpinner())
                : _error != null
                    ? ErrorRetry(_error!, onRetry: () => _load(first: true))
                    : const EmptyState('No videos yet', 'Videos in hold show here.', icon: Icons.movie_outlined))
            : ListView.builder(
                key: const ValueKey('hold-videos'),
                controller: widget.scroll,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                itemCount: _items.length + 1,
                itemBuilder: (context, i) {
                  if (i == _items.length) {
                    return Padding(padding: const EdgeInsets.all(16), child: Center(child: _loading ? const MiniSpinner() : const SizedBox.shrink()));
                  }
                  final v = _items[i];
                  return InkWell(
                    onTap: () => _play(i),
                    borderRadius: BorderRadius.circular(Sz.rMd),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(
                            width: 112,
                            height: 63,
                            child: Stack(fit: StackFit.expand, children: [
                              Container(color: C.surface, child: Icon(Icons.movie_outlined, color: C.text3, size: 22)),
                              if (v.hasThumb)
                                CachedNetworkImage(
                                  imageUrl: widget.media.thumbUrl(v.path),
                                  httpHeaders: widget.media.headers,
                                  cacheKey: 'hold-thumb:${v.path}',
                                  fit: BoxFit.cover,
                                  fadeInDuration: const Duration(milliseconds: 160),
                                  errorWidget: (_, _, _) => const SizedBox.shrink(),
                                ),
                              if (v.duration > Duration.zero)
                                Positioned(
                                  right: 4,
                                  bottom: 4,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                    decoration: BoxDecoration(color: const Color(0xAA000000), borderRadius: BorderRadius.circular(6)),
                                    child: Text(clockOf(v.duration), style: T.monoSmall.copyWith(color: Colors.white, fontSize: 10)),
                                  ),
                                ),
                            ]),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(v.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.body.copyWith(fontSize: 13.5, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 3),
                            Text(
                              [
                                if (v.modified != null) '${v.modified!.day}/${v.modified!.month}/${v.modified!.year}',
                                if (v.size > 0) '${(v.size / (1 << 20)).toStringAsFixed(1)} MB',
                              ].join('  ·  '),
                              style: T.tiny.copyWith(color: C.text3),
                            ),
                          ]),
                        ),
                        Icon(Icons.play_circle_outline_rounded, color: C.greenDim),
                      ]),
                    ),
                  );
                },
              ),
      ),
    ]);
  }
}

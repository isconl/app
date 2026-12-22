import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:isconl/ui/widgets/centered_card.dart';
import 'package:flutter/services.dart';

import '../../api/client.dart';
import '../../console/console_services.dart';
import '../../app_scope.dart';
import '../../data/hold_media.dart';
import '../../services/platform.dart';
import '../../theme.dart';
import '../widgets/common.dart';
import '../widgets/hold_video.dart';

/// xHold > Gallery (5 Dec 2026): every photo and video in hold as one mosaic, newest first, grouped by day (5 Dec 2026; by month before), each row
/// filled edge to edge like Google Photos. Pinch to make the tiles bigger or smaller; tap to open full screen, where
/// photos zoom and videos play; long press to save to the phone.
class HoldGalleryTab extends StatefulWidget {
  const HoldGalleryTab({super.key, this.media});

  /// For tests; the app passes none and gets the live client.
  final HoldMediaApi? media;

  @override
  State<HoldGalleryTab> createState() => _HoldGalleryTabState();
}

class _HoldGalleryTabState extends State<HoldGalleryTab> {
  HoldMediaApi? _media;
  String _kind = 'all';
  final List<HoldMediaItem> _items = [];

  /// BI26121222: frames in their own view, and the filter, both applied on the phone to what has loaded.
  GalleryFilter _filter = const GalleryFilter();
  List<HoldMediaItem> get _shown => _filter.apply(_items);
  String? _next;
  bool _loading = false, _started = false;
  String? _error;
  int _total = 0, _images = 0, _videos = 0;
  double _rowHeight = 132;
  double _pinchStart = 132;
  final _scroll = ScrollController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _media ??= widget.media ?? HoldMediaApi(AppScope.of(context).api);
    if (!_started) {
      _started = true;
      _reload();
    }
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 1600) _more();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() {
      _items.clear();
      _next = null;
      _error = null;
    });
    await _load(null);
  }

  Future<void> _more() async {
    if (_next != null && !_loading) await _load(_next);
  }

  Future<void> _load(String? cursor) async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final p = await _media!.page(kind: _kind == 'frames' ? 'image' : _kind, cursor: cursor);
      if (!mounted) return;
      setState(() {
        _items.addAll(p.items);
        _next = p.next;
        _total = p.total;
        _images = p.images;
        _videos = p.videos;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'The gallery could not be loaded.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _setKind(String k) {
    if (k == _kind) return;
    HapticFeedback.selectionClick();
    final wasImages = _kind == 'frames' || _kind == 'image';
    _kind = k;
    _filter = _filter.copy(frames: k == 'frames');
    // Frames and Photos read the same server list; switching between them only re-filters.
    if (wasImages && (k == 'frames' || k == 'image')) {
      setState(() {});
    } else {
      _reload();
    }
  }

  void _open(int index) {
    Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.black,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) => HoldMediaViewer(media: _media!, items: _shown, start: index, loadMore: _next == null ? null : () async {
        await _more();
        return _shown;
      }),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  /// BI26121222: the filter: year, folder, shape, what is in it (from the analysis) and a text search over names.
  Future<void> _filterSheet() async {
    final base = [for (final i in _items) if (isGalleryFrame(i) == _filter.frames) i];
    final years = {for (final i in base) if (i.modified != null) i.modified!.year}.toList()..sort((a, b) => b.compareTo(a));
    final folders = <String, int>{};
    for (final i in base) {
      final f = GalleryFilter.topFolder(i);
      if (f.isNotEmpty) folders[f] = (folders[f] ?? 0) + 1;
    }
    final tags = <String, int>{};
    for (final i in base) {
      for (final t in i.tags) {
        if (t != 'frame') tags[t] = (tags[t] ?? 0) + 1;
      }
    }
    final topFolders = (folders.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(12).toList();
    final topTags = (tags.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(24).toList();
    final q = TextEditingController(text: _filter.query);
    var f = _filter;
    await showCenteredCard<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.bgRaised,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        Widget group(String title, List<Widget> chips) => chips.isEmpty
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title.toUpperCase(), style: T.label.copyWith(color: C.text3, fontSize: 10, letterSpacing: 0.8)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 6, children: chips),
                ]),
              );
        Widget chip(String key, String label, bool on, VoidCallback tap) =>
            ChoiceChip(key: Key('gallery-filter-$key'), label: Text(label, style: T.tiny), selected: on, onSelected: (_) => set(tap));
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Text('Filter', style: T.title),
                  const Spacer(),
                  TextButton(key: const Key('gallery-filter-clear'), onPressed: () => set(() { f = f.copy(clear: true); q.clear(); }), child: const Text('Clear')),
                ]),
                TextField(
                  key: const Key('gallery-filter-query'),
                  controller: q,
                  decoration: const InputDecoration(hintText: 'Name, folder or what is in it', prefixIcon: Icon(Icons.search_rounded, size: 18), isDense: true),
                  onChanged: (v) => f = f.copy(query: v.trim()),
                ),
                group('Year', [for (final y in years) chip('year-$y', '$y', f.year == y, () => f = f.year == y ? GalleryFilter(frames: f.frames, folder: f.folder, orientation: f.orientation, tag: f.tag, query: f.query) : f.copy(year: y))]),
                group('Folder', [for (final e in topFolders) chip('folder-${e.key}', '${e.key} · ${e.value}', f.folder == e.key, () => f = f.folder == e.key ? GalleryFilter(frames: f.frames, year: f.year, orientation: f.orientation, tag: f.tag, query: f.query) : f.copy(folder: e.key))]),
                group('Shape', [
                  for (final o in const ['portrait', 'landscape', 'square'])
                    chip('shape-$o', '${o[0].toUpperCase()}${o.substring(1)}', f.orientation == o, () => f = f.orientation == o ? GalleryFilter(frames: f.frames, year: f.year, folder: f.folder, tag: f.tag, query: f.query) : f.copy(orientation: o)),
                ]),
                group('In the photo', [for (final e in topTags) chip('tag-${e.key}', '${e.key} · ${e.value}', f.tag == e.key, () => f = f.tag == e.key ? GalleryFilter(frames: f.frames, year: f.year, folder: f.folder, orientation: f.orientation, query: f.query) : f.copy(tag: e.key))]),
                if (topTags.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text('What is in each photo shows here once hold has analysed them.', style: T.tiny.copyWith(color: C.text3)),
                  ),
                const SizedBox(height: 14),
                FilledButton(
                  key: const Key('gallery-filter-apply'),
                  onPressed: () => Navigator.pop(ctx),
                  child: Text('Show ${f.copy(query: q.text.trim()).apply(_items).length}'),
                ),
              ]),
            ),
          ),
        );
      }),
    );
    if (mounted) setState(() => _filter = f.copy(query: q.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      _GalleryBar(
        kind: _kind,
        total: _total,
        images: _images,
        videos: _videos,
        frames: _items.where(isGalleryFrame).length,
        filtered: _filter.narrowed,
        onKind: _setKind,
        onFilter: _filterSheet,
      ),
      Expanded(child: _body()),
    ]);
  }

  Widget _body() {
    if (_items.isEmpty && _loading) return const Center(child: MiniSpinner());
    if (_items.isEmpty && _error != null) return ErrorRetry(_error!, onRetry: _reload);
    if (_items.isNotEmpty && _shown.isEmpty) {
      return EmptyState(
        _kind == 'frames' ? 'No frames among what has loaded' : 'Nothing matches the filter',
        _filter.narrowed ? 'Clear the filter to see everything.' : 'Scroll or refresh to load more from hold.',
        icon: Icons.filter_alt_off_rounded,
      );
    }
    if (_items.isEmpty) {
      return EmptyState(
        _kind == 'video' ? 'No videos yet' : 'No photos yet',
        'Photos and videos in hold show here as soon as the archive tree lists them.',
        icon: Icons.photo_library_outlined,
      );
    }
    final shown = _shown;
    final groups = groupByDay(shown);
    return GestureDetector(
      onScaleStart: (_) => _pinchStart = _rowHeight,
      onScaleUpdate: (d) {
        if (d.pointerCount < 2) return;
        final h = (_pinchStart * d.scale).clamp(72.0, 280.0);
        if ((h - _rowHeight).abs() > 2) setState(() => _rowHeight = h);
      },
      child: RefreshIndicator(
        onRefresh: _reload,
        child: LayoutBuilder(builder: (context, box) {
          final width = box.maxWidth - 4;
          // Index of each item in the flat list, so a tile opens the viewer at the right place.
          final at = <String, int>{for (var i = 0; i < shown.length; i++) shown[i].path: i};
          return CustomScrollView(
            key: const ValueKey('hold-gallery'),
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              for (final g in groups) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(6, 16, 6, 8),
                    child: Row(children: [
                      Text(g.label, style: T.title.copyWith(fontSize: 15, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 8),
                      Text('${g.items.length}', style: T.tiny.copyWith(color: C.text3)),
                    ]),
                  ),
                ),
                SliverList(
                  delegate: SliverChildBuilderDelegate((context, r) {
                    final rows = justifiedRows([for (final i in g.items) i.aspect], width, target: _rowHeight);
                    if (r >= rows.length) return null;
                    final row = rows[r];
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(2, 0, 2, 3),
                      child: Row(children: [
                        for (var k = 0; k < row.length; k++) ...[
                          if (k > 0) const SizedBox(width: 3),
                          SizedBox(
                            width: row[k].w,
                            height: row[k].h,
                            child: _Tile(
                              item: g.items[row[k].index],
                              media: _media!,
                              onTap: () => _open(at[g.items[row[k].index].path] ?? 0),
                              onLongPress: () => _quickActions(g.items[row[k].index]),
                            ),
                          ),
                        ],
                      ]),
                    );
                  }, childCount: justifiedRows([for (final i in g.items) i.aspect], width, target: _rowHeight).length),
                ),
              ],
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 18, 0, 110),
                  child: Center(
                    child: _loading
                        ? const MiniSpinner()
                        : Text(_next == null ? '${shown.length} of $_total shown' : '', style: T.tiny.copyWith(color: C.text3)),
                  ),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }

  Future<void> _quickActions(HoldMediaItem item) async {
    HapticFeedback.mediumImpact();
    await showCenteredCard<void>(
      context: context,
      backgroundColor: C.panel,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text(item.name, style: T.body.copyWith(fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(_infoLine(item), style: T.tiny.copyWith(color: C.text3)),
          ),
          ListTile(
            leading: Icon(item.isVideo ? Icons.play_circle_outline_rounded : Icons.open_in_full_rounded),
            title: Text(item.isVideo ? 'Play' : 'Open'),
            onTap: () {
              Navigator.pop(ctx);
              _open(_items.indexOf(item));
            },
          ),
          ListTile(
            leading: const Icon(Icons.download_rounded),
            title: const Text('Save to phone'),
            onTap: () {
              Navigator.pop(ctx);
              saveMediaToPhone(context, _media!, item);
            },
          ),
        ]),
      ),
    );
  }
}

String _infoLine(HoldMediaItem i) {
  final parts = <String>[
    if (i.modified != null) '${i.modified!.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][i.modified!.month - 1]} ${i.modified!.year}',
    if (i.width > 0) '${i.width} × ${i.height}',
    if (i.isVideo && i.duration > Duration.zero) clockOf(i.duration),
    _bytes(i.size),
  ];
  return parts.join('  ·  ');
}

String _bytes(int b) {
  if (b >= 1 << 30) return '${(b / (1 << 30)).toStringAsFixed(1)} GB';
  if (b >= 1 << 20) return '${(b / (1 << 20)).toStringAsFixed(1)} MB';
  if (b >= 1 << 10) return '${(b / (1 << 10)).toStringAsFixed(0)} KB';
  return '$b B';
}

/// Opens one hold file full screen (a photo, video or sound file), on its own.
Future<void> openHoldMediaFile(BuildContext context, HoldMediaItem item) {
  final media = HoldMediaApi(AppScope.of(context).api);
  return Navigator.of(context).push(PageRouteBuilder<void>(
    opaque: false,
    barrierColor: Colors.black,
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, _, _) => HoldMediaViewer(media: media, items: [item]),
    transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  ));
}

/// Downloads any hold file and hands it to the phone's app for its type (a PDF to the PDF viewer, say).
Future<void> openHoldFileExternally(BuildContext context, HoldMediaItem item) async {
  final media = HoldMediaApi(AppScope.of(context).api);
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.showSnackBar(SnackBar(duration: const Duration(minutes: 5), content: Text('Opening ${item.name}…')));
  try {
    final f = await media.download(item);
    final ok = await PlatformBridge.instance.openFile(f.path, mime: item.mime);
    messenger?.hideCurrentSnackBar();
    if (!ok) messenger?.showSnackBar(SnackBar(content: Text('Nothing on this device opens ${item.name}; use Save to phone.')));
  } on ApiException catch (e) {
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(SnackBar(content: Text(e.message)));
  } catch (_) {
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(const SnackBar(content: Text('That file could not be opened.')));
  }
}

/// Downloads [item] into the phone's Pictures or Movies folder with a progress toast.
Future<void> saveMediaToPhone(BuildContext context, HoldMediaApi media, HoldMediaItem item) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final progress = ValueNotifier<double?>(null);
  messenger?.showSnackBar(SnackBar(
    duration: const Duration(minutes: 10),
    content: ValueListenableBuilder<double?>(
      valueListenable: progress,
      builder: (_, p, _) => Row(children: [
        SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, value: p)),
        const SizedBox(width: 12),
        Expanded(child: Text(p == null ? 'Opening ${item.name} from the archive…' : 'Saving ${item.name}… ${(p * 100).round()}%')),
      ]),
    ),
  ));
  try {
    final where = await media.saveToPhone(item, onProgress: (p) => progress.value = p);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(SnackBar(content: Text(where == null ? 'Opened ${item.name} in its app.' : 'Saved to $where.')));
  } on ApiException catch (e) {
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(SnackBar(content: Text(e.message)));
  } catch (_) {
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(const SnackBar(content: Text('That file could not be saved.')));
  }
}

class _GalleryBar extends StatelessWidget {
  const _GalleryBar({
    required this.kind,
    required this.total,
    required this.images,
    required this.videos,
    required this.onKind,
    this.frames = 0,
    this.filtered = false,
    this.onFilter,
  });
  final String kind;
  final int total, images, videos, frames;
  final bool filtered;
  final ValueChanged<String> onKind;
  final VoidCallback? onFilter;

  @override
  Widget build(BuildContext context) {
    Widget chip(String k, String label, int n) {
      final on = kind == k;
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: InkWell(
          key: ValueKey('gallery-kind-$k'),
          onTap: () => onKind(k),
          borderRadius: BorderRadius.circular(16),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: on ? C.greenBg : Colors.transparent,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: on ? C.greenDim : C.border),
            ),
            child: Text(n > 0 ? '$label  $n' : label, style: T.small.copyWith(color: on ? C.greenBright : C.text2, fontWeight: on ? FontWeight.w600 : FontWeight.w400)),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Row(children: [
        chip('all', 'All', kind == 'all' ? total : 0),
        chip('image', 'Photos', images),
        chip('video', 'Videos', videos),
        chip('frames', 'Frames', frames),
        const Spacer(),
        if (onFilter != null)
          IconButton(
            key: const Key('gallery-filter'),
            tooltip: 'Filter',
            visualDensity: VisualDensity.compact,
            onPressed: onFilter,
            icon: Icon(filtered ? Icons.filter_alt_rounded : Icons.filter_alt_outlined, size: 20, color: filtered ? C.greenBright : C.text3),
          ),
      ]),
    );
  }
}

/// One tile: the thumbnail fading in over a quiet placeholder, with a length badge on videos.
class _Tile extends StatelessWidget {
  const _Tile({required this.item, required this.media, required this.onTap, required this.onLongPress});
  final HoldMediaItem item;
  final HoldMediaApi media;
  final VoidCallback onTap, onLongPress;

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      color: C.surface,
      alignment: Alignment.center,
      child: Icon(item.isVideo ? Icons.movie_outlined : Icons.image_outlined, size: 22, color: C.text3),
    );
    return Semantics(
      button: true,
      label: '${item.isVideo ? 'Video' : 'Photo'} ${item.name}',
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: Stack(fit: StackFit.expand, children: [
            Hero(
              tag: 'hold-media:${item.path}',
              child: item.hasThumb
                  ? CachedNetworkImage(
                      imageUrl: media.thumbUrl(item.path),
                      httpHeaders: media.headers,
                      cacheKey: 'hold-thumb:${item.path}',
                      fit: BoxFit.cover,
                      fadeInDuration: const Duration(milliseconds: 180),
                      placeholder: (_, _) => placeholder,
                      errorWidget: (_, _, _) => placeholder,
                    )
                  : placeholder,
            ),
            if (item.isVideo)
              Positioned(
                right: 5,
                bottom: 5,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(8)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.play_arrow_rounded, size: 13, color: Colors.white),
                    if (item.duration > Duration.zero) ...[
                      const SizedBox(width: 2),
                      Text(clockOf(item.duration), style: T.monoSmall.copyWith(color: Colors.white, fontSize: 10.5)),
                    ],
                  ]),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Full screen: swipe between photos and videos, pinch or double tap to zoom a photo, play a video with full controls,
/// see its details, save it to the phone. A tap hides or shows the bars; swiping down closes.
class HoldMediaViewer extends StatefulWidget {
  const HoldMediaViewer({super.key, required this.media, required this.items, this.start = 0, this.loadMore});
  final HoldMediaApi media;
  final List<HoldMediaItem> items;
  final int start;
  final Future<List<HoldMediaItem>> Function()? loadMore;

  @override
  State<HoldMediaViewer> createState() => _HoldMediaViewerState();
}

class _HoldMediaViewerState extends State<HoldMediaViewer> {
  late final PageController _pages = PageController(initialPage: widget.start);
  late int _index = widget.start;
  bool _chrome = true, _zoomed = false, _fullscreen = false;
  double _dragY = 0;

  HoldMediaItem get _item => widget.items[_index];

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations(const []);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _pages.dispose();
    super.dispose();
  }

  void _toggleFullscreen() {
    setState(() => _fullscreen = !_fullscreen);
    if (_fullscreen) {
      SystemChrome.setPreferredOrientations(const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      SystemChrome.setPreferredOrientations(const []);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  Future<void> _onPage(int i) async {
    setState(() {
      _index = i;
      _zoomed = false;
    });
    if (widget.loadMore != null && i >= widget.items.length - 4) {
      await widget.loadMore!();
      if (mounted) setState(() {});
    }
  }

  void _info() {
    final i = _item;
    showCenteredCard<void>(
      context: context,
      backgroundColor: C.panel,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(i.name, style: T.title.copyWith(fontSize: 16)),
            const SizedBox(height: 6),
            Text(_infoLine(i), style: T.small.copyWith(color: C.text2)),
            const SizedBox(height: 10),
            Text(i.path, style: T.monoSmall.copyWith(color: C.text3)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final opacity = (1 - (_dragY.abs() / 400)).clamp(0.3, 1.0);
    final showChrome = _chrome && !_fullscreen;
    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: opacity),
      body: Stack(children: [
        GestureDetector(
          onVerticalDragUpdate: _zoomed || _item.playable ? null : (d) => setState(() => _dragY += d.delta.dy),
          onVerticalDragEnd: _zoomed || _item.playable
              ? null
              : (d) {
                  if (_dragY.abs() > 120 || (d.primaryVelocity ?? 0).abs() > 900) {
                    Navigator.of(context).pop();
                  } else {
                    setState(() => _dragY = 0);
                  }
                },
          child: Transform.translate(
            offset: Offset(0, _dragY),
            child: PageView.builder(
              key: const ValueKey('hold-viewer'),
              controller: _pages,
              physics: _zoomed ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
              itemCount: widget.items.length,
              onPageChanged: _onPage,
              itemBuilder: (context, i) {
                final it = widget.items[i];
                return it.playable
                    ? _VideoPage(
                        key: ValueKey('v:${it.path}'),
                        item: it,
                        media: widget.media,
                        active: i == _index,
                        fullscreen: _fullscreen,
                        onFullscreen: _toggleFullscreen,
                        onControls: (v) => setState(() => _chrome = v),
                      )
                    : _PhotoPage(
                        key: ValueKey('p:${it.path}'),
                        item: it,
                        media: widget.media,
                        onTap: () => setState(() => _chrome = !_chrome),
                        onZoom: (z) {
                          if (z != _zoomed) setState(() => _zoomed = z);
                        },
                      );
              },
            ),
          ),
        ),
        // Top bar: back, name and date, details, save.
        AnimatedPositioned(
          duration: const Duration(milliseconds: 200),
          top: showChrome ? 0 : -110,
          left: 0,
          right: 0,
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xAA000000), Color(0x00000000)]),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 2, 4, 14),
                child: Row(children: [
                  IconButton(
                    key: const ValueKey('viewer-close'),
                    tooltip: 'Back',
                    icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(_item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.body.copyWith(color: Colors.white, fontWeight: FontWeight.w600)),
                      Text('${_index + 1} of ${widget.items.length}', style: T.tiny.copyWith(color: Colors.white70)),
                    ]),
                  ),
                  IconButton(
                    key: const ValueKey('viewer-info'),
                    tooltip: 'Details',
                    icon: const Icon(Icons.info_outline_rounded, color: Colors.white),
                    onPressed: _info,
                  ),
                  IconButton(
                    key: const ValueKey('viewer-save'),
                    tooltip: 'Save to phone',
                    icon: const Icon(Icons.download_rounded, color: Colors.white),
                    onPressed: () => saveMediaToPhone(context, widget.media, _item),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// A photo: the thumbnail at once, then the full photo from the archive, zoomable.
class _PhotoPage extends StatefulWidget {
  const _PhotoPage({super.key, required this.item, required this.media, required this.onTap, required this.onZoom});
  final HoldMediaItem item;
  final HoldMediaApi media;
  final VoidCallback onTap;
  final ValueChanged<bool> onZoom;

  @override
  State<_PhotoPage> createState() => _PhotoPageState();
}

class _PhotoPageState extends State<_PhotoPage> with SingleTickerProviderStateMixin {
  final _zoom = TransformationController();
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  Animation<Matrix4>? _tween;
  bool _open = false;
  String? _status, _error;
  TapDownDetails? _doubleTapAt;

  @override
  void initState() {
    super.initState();
    _anim.addListener(() {
      if (_tween != null) _zoom.value = _tween!.value;
    });
    _zoom.addListener(() => widget.onZoom(_zoom.value.getMaxScaleOnAxis() > 1.01));
    _openFull();
  }

  @override
  void dispose() {
    _anim.dispose();
    _zoom.dispose();
    super.dispose();
  }

  Future<void> _openFull() async {
    try {
      await widget.media.ensureOpen(widget.item.path, onWait: (_) {
        if (mounted) setState(() => _status = 'Opening the full photo from the archive…');
      });
      if (mounted) setState(() => _open = true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'The full photo could not be opened.');
    }
  }

  void _doubleTap() {
    final at = _doubleTapAt?.localPosition ?? Offset.zero;
    final zoomedIn = _zoom.value.getMaxScaleOnAxis() > 1.01;
    final end = zoomedIn
        ? Matrix4.identity()
        : (Matrix4.identity()
          ..translateByDouble(-at.dx * 1.5, -at.dy * 1.5, 0, 1)
          ..scaleByDouble(2.5, 2.5, 1, 1));
    _tween = Matrix4Tween(begin: _zoom.value, end: end).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic));
    _anim.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final i = widget.item;
    final thumb = i.hasThumb
        ? CachedNetworkImage(
            imageUrl: widget.media.thumbUrl(i.path),
            httpHeaders: widget.media.headers,
            cacheKey: 'hold-thumb:${i.path}',
            fit: BoxFit.contain,
            fadeInDuration: Duration.zero,
          )
        : const SizedBox.shrink();
    final full = _open
        ? CachedNetworkImage(
            imageUrl: widget.media.fileUrl(i.path),
            httpHeaders: widget.media.headers,
            cacheKey: 'hold-full:${i.path}',
            fit: BoxFit.contain,
            fadeInDuration: const Duration(milliseconds: 160),
            placeholder: (_, _) => thumb,
            errorWidget: (_, _, _) => thumb,
          )
        : thumb;
    return GestureDetector(
      onTap: widget.onTap,
      onDoubleTapDown: (d) => _doubleTapAt = d,
      onDoubleTap: _doubleTap,
      child: Stack(fit: StackFit.expand, children: [
        InteractiveViewer(
          transformationController: _zoom,
          minScale: 1,
          maxScale: 6,
          child: Hero(tag: 'hold-media:${i.path}', child: SizedBox.expand(child: full)),
        ),
        if (!_open && (_status != null || _error != null))
          Positioned(
            left: 0,
            right: 0,
            bottom: 40,
            child: Center(child: _Pill(_error ?? _status!, busy: _error == null)),
          ),
      ]),
    );
  }
}

/// A video: the poster with a play button until opened, then the full player.
class _VideoPage extends StatefulWidget {
  const _VideoPage({
    super.key,
    required this.item,
    required this.media,
    required this.active,
    required this.fullscreen,
    required this.onFullscreen,
    required this.onControls,
  });
  final HoldMediaItem item;
  final HoldMediaApi media;
  final bool active, fullscreen;
  final VoidCallback onFullscreen;
  final ValueChanged<bool> onControls;

  @override
  State<_VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<_VideoPage> {
  bool _opening = false, _ready = false;
  String? _status, _error;
  final _player = GlobalKey<HoldVideoViewState>();

  @override
  void didUpdateWidget(_VideoPage old) {
    super.didUpdateWidget(old);
    if (old.active && !widget.active) _player.currentState?.pause();
  }

  Future<void> _start() async {
    if (_opening) return;
    // Sound from the Hub player stops while a video plays.
    try {
      final svc = AppScope.maybeOf(context);
      if (svc != null) unawaited(ConsoleServices.of(svc).player.pause());
    } catch (_) {}
    setState(() {
      _opening = true;
      _error = null;
      _status = 'Opening from the archive…';
    });
    try {
      await widget.media.ensureOpen(widget.item.path, onWait: (_) {
        if (mounted) setState(() => _status = 'The archive machine is opening this video…');
      });
      if (!inAppVideo) {
        if (mounted) setState(() => _status = 'Downloading to play it in the system player…');
        final f = await widget.media.download(widget.item);
        await PlatformBridge.instance.openFile(f.path, mime: widget.item.mime);
        if (mounted) setState(() => _opening = false);
        return;
      }
      if (mounted) setState(() => _ready = true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'This video could not be opened.');
    } finally {
      if (mounted && !_ready) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final i = widget.item;
    final poster = i.hasThumb
        ? CachedNetworkImage(
            imageUrl: widget.media.thumbUrl(i.path),
            httpHeaders: widget.media.headers,
            cacheKey: 'hold-thumb:${i.path}',
            fit: BoxFit.contain,
          )
        : i.isAudio
            ? Center(child: Icon(Icons.graphic_eq_rounded, size: 96, color: C.greenDim))
            : const SizedBox.shrink();
    if (_ready) {
      return HoldVideoView(
        key: _player,
        url: widget.media.fileUrl(i.path),
        headers: widget.media.headers,
        poster: poster,
        fullscreen: widget.fullscreen,
        onFullscreen: widget.onFullscreen,
        onControlsVisible: widget.onControls,
      );
    }
    return Stack(fit: StackFit.expand, children: [
      Hero(tag: 'hold-media:${i.path}', child: poster),
      Center(
        child: Material(
          color: const Color(0x55000000),
          shape: const CircleBorder(),
          child: InkWell(
            key: const ValueKey('viewer-play'),
            customBorder: const CircleBorder(),
            onTap: _start,
            child: SizedBox(
              width: 76,
              height: 76,
              child: _opening
                  ? const Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                  : const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 46),
            ),
          ),
        ),
      ),
      if (_status != null || _error != null)
        Positioned(left: 0, right: 0, bottom: 40, child: Center(child: _Pill(_error ?? _status!, busy: _error == null && _opening))),
    ]);
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, {this.busy = false});
  final String text;
  final bool busy;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 24),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(color: const Color(0xB0000000), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (busy) ...[
            const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.6, color: Colors.white70)),
            const SizedBox(width: 8),
          ],
          Flexible(child: Text(text, textAlign: TextAlign.center, style: T.small.copyWith(color: Colors.white))),
        ]),
      );
}

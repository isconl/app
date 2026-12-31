import 'package:flutter/material.dart';

import '../../api/client.dart';
import '../../app_scope.dart';
import '../../console/console_player.dart';
import '../../console/console_services.dart';
import '../../data/audio_library.dart' show mediaUriPrefix;
import '../../data/hold_media.dart';
import '../../theme.dart';
import '../widgets/common.dart';
import '../widgets/hold_video.dart' show clockOf;

/// xHold > Audio (5 Dec 2026, Sconl: "the 'this device' option in the rail is to be replaced by a 'music' or 'audio'
/// icon for audio files"): every audio file in hold, newest first. A tap plays it in the Hub player; the buttons queue
/// it next or at the end. The first play keeps a copy on the phone, as every Hub player track does.
class HoldAudioTab extends StatefulWidget {
  const HoldAudioTab({super.key});

  @override
  State<HoldAudioTab> createState() => _HoldAudioTabState();
}

class _HoldAudioTabState extends State<HoldAudioTab> {
  final List<HoldMediaItem> _items = [];
  String? _next, _error;
  bool _loading = false;
  int _total = 0;
  HoldMediaApi? _media;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load(first: true));
  }

  Future<void> _load({bool first = false}) async {
    if (_loading || (!first && _next == null)) return;
    _media ??= HoldMediaApi(AppScope.of(context).api);
    setState(() => _loading = true);
    try {
      final p = await _media!.page(kind: 'audio', cursor: first ? null : _next, limit: 80);
      if (!mounted) return;
      setState(() {
        if (first) _items.clear();
        _items.addAll(p.items);
        _next = p.next;
        _total = p.total;
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'The audio files could not be loaded.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  ConsoleTrack _track(HoldMediaItem i) =>
      ConsoleTrack(id: 'library:${i.path}', title: i.name.replaceFirst(RegExp(r'\.[A-Za-z0-9]{2,5}$'), ''), uri: '$mediaUriPrefix${i.path}');

  ConsolePlayer get _player => ConsoleServices.of(AppScope.of(context)).player;

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) {
      if (_loading) return const Center(child: MiniSpinner());
      if (_error != null) return ErrorRetry(_error!, onRetry: () => _load(first: true));
      return const EmptyState('No audio yet', 'Music, voice notes and recordings in hold show here.', icon: Icons.headphones_rounded);
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.extentAfter < 600) _load();
        return false;
      },
      child: RefreshIndicator(
        onRefresh: () => _load(first: true),
        child: ListView.builder(
          key: const ValueKey('hold-audio'),
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 110),
          itemCount: _items.length + 1,
          itemBuilder: (context, i) {
            if (i == _items.length) {
              return Padding(
                padding: const EdgeInsets.all(14),
                child: Center(child: _loading ? const MiniSpinner() : Text('${_items.length} of $_total', style: T.tiny.copyWith(color: C.text3))),
              );
            }
            final a = _items[i];
            final t = _track(a);
            return ListenableBuilder(
              listenable: _player,
              builder: (context, _) {
                final now = _player.current?.id == t.id;
                return Material(
                  color: now ? C.greenBg : Colors.transparent,
                  borderRadius: BorderRadius.circular(Sz.rMd),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(Sz.rMd),
                    onTap: () => _player.addToQueue(t, playNow: true),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      child: Row(children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            gradient: const LinearGradient(colors: [C.greenBg2, C.surface], begin: Alignment.topLeft, end: Alignment.bottomRight),
                          ),
                          child: Icon(now ? Icons.graphic_eq_rounded : Icons.music_note_rounded, color: C.greenBright, size: 20),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: T.body.copyWith(fontSize: 13.5, fontWeight: now ? FontWeight.w700 : FontWeight.w500, color: now ? C.greenBright : C.text)),
                            Text(
                              [
                                if (a.duration > Duration.zero) clockOf(a.duration),
                                if (a.size > 0) '${(a.size / (1 << 20)).toStringAsFixed(1)} MB',
                                if (a.modified != null) '${a.modified!.day}/${a.modified!.month}/${a.modified!.year}',
                              ].join(' · '),
                              style: T.tiny.copyWith(color: C.text3),
                            ),
                          ]),
                        ),
                        IconButton(tooltip: 'Play next', icon: const Icon(Icons.playlist_play_rounded, size: 20, color: C.text2), onPressed: () => _player.playNext(t)),
                        IconButton(tooltip: 'Add to the queue', icon: const Icon(Icons.add_rounded, size: 20, color: C.text2), onPressed: () => _player.addToQueue(t)),
                      ]),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

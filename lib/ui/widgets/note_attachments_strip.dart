// BI26121516: a note page's photos and files, as a row of thumbnails and file cards (the composer and the notes list).

import 'dart:typed_data';

import 'dart:io' show File;

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../../services/note_attachments.dart';
import '../../theme.dart';
import 'centered_card.dart';

class NoteAttachmentStrip extends StatelessWidget {
  const NoteAttachmentStrip({super.key, required this.paths, this.onRemove, this.size = 64});
  final List<String> paths;
  final void Function(String path)? onRemove;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (paths.isEmpty) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: NoteAttachments.instance,
      builder: (context, _) => SizedBox(
        height: size,
        child: ListView.separated(
          key: const Key('note-attachments'),
          scrollDirection: Axis.horizontal,
          itemCount: paths.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (context, i) => _Tile(path: paths[i], size: size, onRemove: onRemove),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.path, required this.size, this.onRemove});
  final String path;
  final double size;
  final void Function(String path)? onRemove;

  String get _name {
    final n = path.split('/').last;
    final u = n.indexOf('_');
    return u > 0 ? n.substring(u + 1) : n;
  }

  @override
  Widget build(BuildContext context) {
    final image = NoteAttachments.isImage(path);
    if (NoteAttachments.isAudio(path)) return _VoiceTile(path: path, size: size, onRemove: onRemove);
    final pending = NoteAttachments.instance.pending(path);
    final tile = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: image ? size : size * 2.4,
        height: size,
        decoration: BoxDecoration(color: C.surface, border: Border.all(color: C.border), borderRadius: BorderRadius.circular(12)),
        child: image
            ? FutureBuilder<Uint8List?>(
                future: NoteAttachments.instance.bytesOf(path),
                builder: (context, snap) => snap.data == null
                    ? const Center(child: Icon(Icons.image_outlined, size: 20, color: C.text3))
                    : Image.memory(snap.data!, fit: BoxFit.cover, width: size, height: size, cacheWidth: (size * 3).round()),
              )
            : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(children: [
                  const Icon(Icons.description_outlined, size: 18, color: C.violet),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_name, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text))),
                ]),
              ),
      ),
    );
    return Stack(children: [
      GestureDetector(
        key: Key('note-attachment-open-${path.split('/').last}'),
        // BI26122181: a photo opens full screen, any other file in the phone's app for it.
        onTap: image ? () => _open(context) : () => _openFile(context),
        child: tile,
      ),
      if (pending)
        Positioned(
          left: 4,
          bottom: 4,
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(color: C.bg.withValues(alpha: 0.8), shape: BoxShape.circle),
            child: const Icon(Icons.cloud_upload_outlined, size: 11, color: C.amber),
          ),
        ),
      if (onRemove != null)
        Positioned(
          right: 2,
          top: 2,
          child: InkWell(
            key: Key('note-attachment-remove-${path.split('/').last}'),
            onTap: () => onRemove!(path),
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(color: C.bg.withValues(alpha: 0.85), shape: BoxShape.circle),
              child: const Icon(Icons.close_rounded, size: 12, color: C.text),
            ),
          ),
        ),
    ]);
  }

  Future<void> _openFile(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (await NoteAttachments.instance.openFile(path)) return;
    messenger?.showSnackBar(const SnackBar(content: Text('That file could not be opened yet. It may still be on its way.')));
  }

  void _open(BuildContext context) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.9),
      builder: (ctx) => GestureDetector(
        onTap: () => Navigator.pop(ctx),
        child: Center(
          child: FutureBuilder<Uint8List?>(
            future: NoteAttachments.instance.bytesOf(path),
            builder: (context, snap) => snap.data == null
                ? const CircularProgressIndicator(strokeWidth: 2)
                : InteractiveViewer(maxScale: 5, child: Image.memory(snap.data!)),
          ),
        ),
      ),
    );
  }
}

/// BI26121602: a voice note in a note: a play button and its length. One note plays at a time.
class _VoiceTile extends StatefulWidget {
  const _VoiceTile({required this.path, required this.size, this.onRemove});
  final String path;
  final double size;
  final void Function(String path)? onRemove;

  @override
  State<_VoiceTile> createState() => _VoiceTileState();
}

class _VoiceTileState extends State<_VoiceTile> {
  static AudioPlayer? _shared;
  static String? _playing;
  bool _busy = false;
  late final Future<String?> _transcript = NoteAttachments.instance.transcriptOf(widget.path);

  void _read(String words) => showCenteredCard<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: C.bgRaised,
        builder: (ctx) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('What you said', style: T.title),
            const SizedBox(height: 10),
            SelectableText(words, key: const Key('note-voice-transcript'), style: T.body2.copyWith(color: C.text, height: 1.5)),
          ]),
        ),
      );

  Future<void> _toggle() async {
    if (_busy) return;
    final p = _shared ??= AudioPlayer();
    if (_playing == widget.path && p.playing) {
      await p.pause();
      setState(() {});
      return;
    }
    setState(() => _busy = true);
    try {
      final bytes = await NoteAttachments.instance.bytesOf(widget.path);
      if (bytes == null) return;
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/play_${widget.path.split('/').last}');
      if (!await f.exists()) await f.writeAsBytes(bytes, flush: true);
      await p.setFilePath(f.path);
      _playing = widget.path;
      p.play();
    } catch (_) {
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _shared;
    return StreamBuilder<PlayerState>(
      stream: p?.playerStateStream,
      builder: (context, snap) {
        final on = _playing == widget.path && (snap.data?.playing ?? false) && snap.data?.processingState != ProcessingState.completed;
        return Stack(children: [
          Container(
            width: widget.size * 2.4,
            height: widget.size,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(color: C.surface, border: Border.all(color: C.border), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              InkWell(
                key: Key('note-voice-play-${widget.path.split('/').last}'),
                customBorder: const CircleBorder(),
                onTap: _toggle,
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(color: C.cyan.withValues(alpha: 0.14), shape: BoxShape.circle),
                  child: _busy
                      ? const Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator(strokeWidth: 2, color: C.cyan))
                      : Icon(on ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 18, color: C.cyan),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                // BI26122182: the first words once it is transcribed; a tap reads them all.
                child: FutureBuilder<String?>(
                  future: _transcript,
                  builder: (context, words) => InkWell(
                    key: Key('note-voice-words-${widget.path.split('/').last}'),
                    onTap: words.data == null ? null : () => _read(words.data!),
                    child: Text(words.data ?? 'Voice note', maxLines: 2, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text)),
                  ),
                ),
              ),
            ]),
          ),
          if (widget.onRemove != null)
            Positioned(
              right: 2,
              top: 2,
              child: InkWell(
                onTap: () => widget.onRemove!(widget.path),
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(color: C.bg.withValues(alpha: 0.85), shape: BoxShape.circle),
                  child: const Icon(Icons.close_rounded, size: 12, color: C.text),
                ),
              ),
            ),
        ]);
      },
    );
  }
}

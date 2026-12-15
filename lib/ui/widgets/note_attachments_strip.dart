// BI26121516: a note page's photos and files, as a row of thumbnails and file cards (the composer and the notes list).

import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../services/note_attachments.dart';
import '../../theme.dart';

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
        onTap: image ? () => _open(context) : null,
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

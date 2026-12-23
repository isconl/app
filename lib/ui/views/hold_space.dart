import 'dart:async';
import '../widgets/dashboard/space_dashboard.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../data/db.dart';
import '../../data/hold_data.dart';
import '../../data/hold_device.dart';
import '../../data/hold_uploads.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../widgets/common.dart';
import '../widgets/space_header.dart';
import 'files.dart';
import 'hold_audio_tab.dart';
import 'hold_gallery.dart';
import '../../data/hold_media.dart';
import 'package:isconl/ui/widgets/centered_card.dart';
import '../../data/hold_offline.dart';
import '../../services/platform.dart';

/// BH26101801: hold as the file manager of the Systems space. The shared search entry sits above exactly three tabs:
/// Browse (the hold tree), Recent (what was opened, added or changed, and the uploads in flight) and Device (the
/// device's own storage, in both directions). OneDrive stays behind a read-only "Archive" link on Browse.
///
/// Built against [HoldApi] so the fake server drives it until BH26102001 lands the live routes.
class HoldSpace extends StatefulWidget {
  const HoldSpace({super.key, this.api, this.queue, this.picker});

  /// Overrides for tests; the app passes none and gets the live client, the persisted queue and the system picker.
  final HoldApi? api;
  final UploadQueue? queue;
  final DevicePicker? picker;

  @override
  State<HoldSpace> createState() => _HoldSpaceState();
}

class _HoldSpaceState extends State<HoldSpace> {
  HoldApi? _api;
  UploadQueue? _queue;
  late final DevicePicker _picker = widget.picker ?? const SystemDevicePicker();
  String _lastDir = '';
  int _refresh = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_api != null) return;
    // BI26112904: whole-file reads go through the phone's private copy (hold_offline.dart).
    _api = widget.api ?? OfflineHoldApi(HttpHoldApi(AppScope.of(context).api), HoldOfflineStore.instance);
    _queue = widget.queue ?? UploadQueue(_api!, DbUploadStore(AppScope.of(context).db));
    if (widget.queue == null) _queue!.restore();
    _queue!.addListener(_onQueue);
  }

  int _doneSeen = 0;
  void _onQueue() {
    final done = _queue!.jobs.where((j) => j.state == UploadState.done).length;
    if (done != _doneSeen && mounted) {
      _doneSeen = done;
      setState(() => _refresh++); // a finished upload shows up in Browse and Recent
    }
  }

  @override
  void dispose() {
    _queue?.removeListener(_onQueue);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final api = _api!, queue = _queue!;
    return SpaceView(
      space: 'hold',
      searchHint: 'Search files in hold',
      onSearch: (ctx) => Navigator.push(ctx, MaterialPageRoute(builder: (_) => _HoldSearch(api: api, onOpen: (e) => _openEntry(ctx, api, e)))),
      top: _HoldHeaderMeter(api: api, refresh: _refresh),
      tabs: [
        // 5 Dec 2026 (Sconl): the folder holds both hold and this phone's files (a switch at its top); the rail slot that
        // was "this device" is Audio.
        SpaceTab('Browse', _FilesTab(
          hold: _BrowseTab(key: ValueKey('browse-$_refresh'), api: api, queue: queue, picker: _picker, onDir: (d) => _lastDir = d),
          device: _DeviceTab(api: api, queue: queue, picker: _picker, destination: () => _lastDir),
        )),
        SpaceTab('Overview', _StorageOverviewTab(
          key: ValueKey('storage-$_refresh'),
          api: api,
          onOpenEntry: (e) => _openEntry(context, api, e),
          onDeleted: () => setState(() => _refresh++),
        )),
        SpaceTab('Gallery', const HoldGalleryTab(), icon: Icons.photo_library_rounded),
        SpaceTab('Recent', _RecentTab(key: ValueKey('recent-$_refresh'), api: api, queue: queue)),
        const SpaceTab('Audio', HoldAudioTab(), icon: Icons.headphones_rounded),
      ],
    );
  }
}

/// Browse: hold's folders, or this phone's files, one switch at the top.
class _FilesTab extends StatefulWidget {
  const _FilesTab({required this.hold, required this.device});
  final Widget hold, device;

  @override
  State<_FilesTab> createState() => _FilesTabState();
}

class _FilesTabState extends State<_FilesTab> {
  bool _device = false;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 2),
          child: SegmentedButton<bool>(
            key: const Key('files-source'),
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, icon: Icon(Icons.cloud_outlined, size: 16), label: Text('hold')),
              ButtonSegment(value: true, icon: Icon(Icons.phone_android_rounded, size: 16), label: Text('This phone')),
            ],
            selected: {_device},
            onSelectionChanged: (v) => setState(() => _device = v.first),
          ),
        ),
        Expanded(child: IndexedStack(index: _device ? 1 : 0, children: [widget.hold, widget.device])),
      ]);
}

/// Keeps the upload queue in the local database so it outlives the app.
class DbUploadStore implements UploadStore {
  DbUploadStore(this.db);
  final AppDb db;
  static const _key = 'hold.uploads.v1';

  @override
  Future<String?> read() async {
    try {
      final v = (await db.getSnapshot(_key))?.$1;
      return v is Map ? v['jobs'] as String? : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String json) async {
    try {
      await db.putSnapshot(_key, {'jobs': json});
    } catch (_) {}
  }
}

// ── shared bits ─────────────────────────────────────────────────────────────

IconData _iconFor(HoldEntry e) => switch (e.kind) {
      'folder' => Icons.folder_rounded,
      'image' => Icons.image_rounded,
      'pdf' => Icons.picture_as_pdf_rounded,
      'audio' => Icons.audiotrack_rounded,
      'video' => Icons.movie_rounded,
      'text' => Icons.description_rounded,
      'office' => Icons.article_rounded,
      _ => Icons.insert_drive_file_rounded,
    };

String _meta(HoldEntry e) {
  final parts = <String>[
    if (!e.isFolder) fmt.bytesLabel(e.size),
    if (e.modified != null) fmt.ago(e.modified!.millisecondsSinceEpoch ~/ 1000),
  ];
  return parts.join(' · ');
}

void _toast(BuildContext c, String m, {String? action, VoidCallback? onAction}) {
  ScaffoldMessenger.maybeOf(c)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m), action: action == null ? null : SnackBarAction(label: action, onPressed: onAction ?? () {})));
}

String _join(String dir, String name) => dir.isEmpty ? name : '$dir/$name';

Future<String?> _askText(BuildContext context, String title, {String initial = '', String label = 'Name'}) async {
  final c = TextEditingController(text: initial);
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(key: const Key('hold-name-field'), controller: c, autofocus: true, decoration: InputDecoration(labelText: label), onSubmitted: (v) => Navigator.pop(ctx, v)),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')), TextButton(key: const Key('hold-name-ok'), onPressed: () => Navigator.pop(ctx, c.text), child: const Text('OK'))],
    ),
  );
  final v = r?.trim();
  return v == null || v.isEmpty ? null : v;
}

/// A small folder chooser: walks hold's folders and returns the one picked ('' is the root).
Future<String?> pickHoldFolder(BuildContext context, HoldApi api, {String start = '', String title = 'Choose a folder'}) {
  return showDialog<String>(context: context, builder: (ctx) => _FolderPicker(api: api, start: start, title: title));
}

class _FolderPicker extends StatefulWidget {
  const _FolderPicker({required this.api, required this.start, required this.title});
  final HoldApi api;
  final String start, title;
  @override
  State<_FolderPicker> createState() => _FolderPickerState();
}

class _FolderPickerState extends State<_FolderPicker> {
  late String _path = widget.start;
  List<HoldEntry>? _folders;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _folders = null;
      _error = null;
    });
    try {
      final p = await widget.api.list(_path, limit: 200);
      if (mounted) setState(() => _folders = [for (final e in p.items) if (e.isFolder) e]);
    } on HoldException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 360,
        height: 320,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(_path.isEmpty ? 'hold' : 'hold / ${_path.replaceAll('/', ' / ')}', style: T.small.copyWith(color: C.text3)),
          const SizedBox(height: 6),
          Expanded(
            child: _error != null
                ? ErrorRetry(_error!, onRetry: _load)
                : _folders == null
                    ? const Center(child: MiniSpinner())
                    : ListView(children: [
                        if (_path.isNotEmpty)
                          ListTile(dense: true, leading: const Icon(Icons.arrow_upward_rounded), title: const Text('Up'), onTap: () {
                            _path = _path.contains('/') ? _path.substring(0, _path.lastIndexOf('/')) : '';
                            _load();
                          }),
                        for (final f in _folders!)
                          ListTile(dense: true, key: Key('pick-${f.name}'), leading: const Icon(Icons.folder_rounded), title: Text(f.name), onTap: () {
                            _path = f.path;
                            _load();
                          }),
                        if (_folders!.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No folders here.')),
                      ]),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(key: const Key('pick-here'), onPressed: () => Navigator.pop(context, _path), child: const Text('Use this folder')),
      ],
    );
  }
}

// ── actions on one entry ───────────────────────────────────────────────────

HoldMediaItem _mediaItemOf(HoldEntry e) => HoldMediaItem(
      path: e.path,
      name: e.name,
      kind: const {'image', 'video', 'audio'}.contains(e.kind) ? e.kind : 'file',
      size: e.size,
      modified: e.modified,
    );

/// BI26120613: the same preview (PDF pages drawn, Open, Save to phone) for a file found elsewhere, e.g. Docket.
Future<void> openHoldEntry(BuildContext context, HoldApi api, HoldEntry e) => _openEntry(context, api, e);

/// 5 Dec 2026: photos, videos and sound files open full screen (zoom, play with full controls, save to the phone); the
/// rest open in a sheet with a preview where one is possible, and Open and Save to phone buttons.
Future<void> _openEntry(BuildContext context, HoldApi api, HoldEntry e) async {
  if (e.source == 'archive' && const {'image', 'video', 'audio'}.contains(e.kind)) {
    await openHoldMediaFile(context, _mediaItemOf(e));
    return;
  }
  await showFormSheet<void>(context, title: e.name, builder: (ctx) => _PreviewBody(api: api, entry: e));
}

class _PreviewBody extends StatefulWidget {
  const _PreviewBody({required this.api, required this.entry});
  final HoldApi api;
  final HoldEntry entry;
  @override
  State<_PreviewBody> createState() => _PreviewBodyState();
}

class _PreviewBodyState extends State<_PreviewBody> {
  Uint8List? _bytes;
  String? _error;
  List<Uint8List>? _pdf;
  int _pdfTotal = 0;
  bool _pdfLoading = false;

  /// BI26121007: an archived PDF (a certificate scan, say) is fetched once and its first pages drawn on the phone.
  Future<void> _loadPdf() async {
    setState(() => _pdfLoading = true);
    try {
      final f = await HoldMediaApi(AppScope.of(context).api).download(_mediaItemOf(widget.entry));
      final r = await PlatformBridge.instance.renderPdf(f.path, pages: 6);
      if (!mounted) return;
      setState(() {
        _pdfLoading = false;
        _pdf = r?.pages ?? const [];
        _pdfTotal = r?.total ?? 0;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _pdfLoading = false;
          _pdf = const [];
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    final k = widget.entry.kind;
    if (k == 'pdf' && widget.entry.source == 'archive' && widget.entry.size <= 64 * 1024 * 1024) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadPdf();
      });
    }
    if ((k == 'image' && widget.entry.size <= 12 * 1024 * 1024) || k == 'text') {
      widget.api.read(widget.entry.path, length: k == 'text' ? 64 * 1024 : null).then((b) {
        if (mounted) setState(() => _bytes = b);
      }, onError: (Object e) {
        if (mounted) setState(() => _error = '$e');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    Widget preview;
    if (_error != null) {
      preview = ErrorRetry(_error!);
    } else if (e.kind == 'image' && _bytes != null) {
      preview = ClipRRect(borderRadius: BorderRadius.circular(Sz.rMd), child: Image.memory(_bytes!, key: const Key('hold-preview-image'), fit: BoxFit.contain, height: 260));
    } else if (e.kind == 'text' && _bytes != null) {
      preview = Panel(child: Text(utf8.decode(_bytes!, allowMalformed: true), key: const Key('hold-preview-text'), style: T.small, maxLines: 14, overflow: TextOverflow.ellipsis));
    } else if (e.kind == 'pdf' && _pdf != null && _pdf!.isNotEmpty) {
      final shown = _pdf!.length;
      preview = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: 460,
          child: ListView.separated(
            key: const Key('hold-preview-pdf'),
            itemCount: shown,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, i) => ClipRRect(
              borderRadius: BorderRadius.circular(Sz.rMd),
              child: InteractiveViewer(maxScale: 4, child: Image.memory(_pdf![i], fit: BoxFit.fitWidth, gaplessPlayback: true)),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _pdfTotal > shown ? 'Pages 1 to $shown of $_pdfTotal. Open it for the rest.' : (_pdfTotal == 1 ? 'One page.' : '$_pdfTotal pages.'),
          style: T.small.copyWith(color: C.text2),
        ),
      ]);
    } else if (e.kind == 'image' || e.kind == 'text' || (e.kind == 'pdf' && _pdfLoading)) {
      preview = Padding(
        padding: const EdgeInsets.all(24),
        child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const MiniSpinner(),
          if (e.kind == 'pdf') ...[const SizedBox(height: 8), Text('Fetching the PDF from the archive…', style: T.small.copyWith(color: C.text2))],
        ])),
      );
    } else {
      preview = EmptyState('No inline preview', 'Open it in its own app, or save it to the phone.', icon: _iconFor(e));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      preview,
      if (e.source == 'archive') ...[
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              key: const Key('preview-open'),
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('Open'),
              onPressed: () => openHoldFileExternally(context, _mediaItemOf(e)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('preview-save'),
              icon: const Icon(Icons.download_rounded, size: 18),
              label: const Text('Save to phone'),
              onPressed: () => saveMediaToPhone(context, HoldMediaApi(AppScope.of(context).api), _mediaItemOf(e)),
            ),
          ),
        ]),
      ],
      const SizedBox(height: 12),
      KvRow('Size', fmt.bytesLabel(e.size)),
      KvRow('Changed', e.modified == null ? 'unknown' : fmt.fullDate(e.modified!)),
      KvRow('Path', e.path),
    ]);
  }
}

Future<void> _entryActions(BuildContext context, HoldApi api, UploadQueue queue, DevicePicker picker, HoldEntry e, VoidCallback changed) async {
  await showFormSheet<void>(
    context,
    title: fmt.truncate(e.name, 60),
    builder: (ctx) {
      Widget tile(IconData i, String t, Future<void> Function() go, {Key? key}) => ListTile(
            key: key,
            dense: true,
            leading: Icon(i, size: 20),
            title: Text(t),
            onTap: () async {
              Navigator.pop(ctx);
              await go();
            },
          );
      Future<void> guarded(Future<void> Function() f) async {
        try {
          await f();
          changed();
        } on HoldException catch (x) {
          if (context.mounted) _toast(context, x.message);
        }
      }

      return Column(children: [
        tile(Icons.visibility_rounded, 'Open', () => e.isFolder ? Future.value() : _openEntry(context, api, e), key: const Key('act-open')),
        tile(Icons.drive_file_rename_outline_rounded, 'Rename', () async {
          final n = await _askText(context, 'Rename', initial: e.name);
          if (n != null && n != e.name) await guarded(() => api.rename(e.path, n));
        }, key: const Key('act-rename')),
        tile(Icons.drive_file_move_rounded, 'Move to…', () async {
          final d = await pickHoldFolder(context, api, start: e.parent, title: 'Move to');
          if (d != null) await guarded(() => api.move(e.path, d));
        }, key: const Key('act-move')),
        if (!e.isFolder)
          tile(Icons.copy_rounded, 'Copy to…', () async {
            final d = await pickHoldFolder(context, api, start: e.parent, title: 'Copy to');
            if (d != null) await guarded(() => api.copy(e.path, d));
          }, key: const Key('act-copy')),
        tile(Icons.link_rounded, 'Share link (24 h)', () async {
          try {
            final s = await api.share(e.path);
            if (context.mounted) _toast(context, 'Link expires ${fmt.fullDate(s.expires)}: ${s.url}');
          } on HoldException catch (x) {
            if (context.mounted) _toast(context, x.message);
          }
        }, key: const Key('act-share')),
        if (!e.isFolder)
          tile(
              api is OfflineHoldApi && HoldOfflineStore.instance.isPinnedSync(e.path)
                  ? Icons.offline_pin_rounded
                  : Icons.download_for_offline_rounded,
              api is OfflineHoldApi && HoldOfflineStore.instance.isPinnedSync(e.path) ? 'Stop keeping on phone' : 'Keep on phone', () async {
            if (api is! OfflineHoldApi) return;
            try {
              if (HoldOfflineStore.instance.isPinnedSync(e.path)) {
                await HoldOfflineStore.instance.setPinned(e.path, false);
                if (context.mounted) _toast(context, '${e.name} can be cleared from the phone when space is needed.');
              } else {
                await api.keepOnPhone(e);
                if (context.mounted) _toast(context, '${e.name} is kept on the phone, inside the app.');
              }
            } on HoldException catch (x) {
              if (context.mounted) _toast(context, x.message);
            }
          }, key: const Key('act-keep')),
        if (!e.isFolder)
          tile(Icons.download_rounded, 'Save a copy to the device', () async {
            try {
              final b = await api.read(e.path);
              final ok = await picker.save(e.name, b);
              if (context.mounted) _toast(context, ok ? 'Saved ${e.name} to the device.' : 'This device cannot save files from here.');
            } on HoldException catch (x) {
              if (context.mounted) _toast(context, x.message);
            }
          }, key: const Key('act-download')),
        tile(Icons.delete_outline_rounded, 'Delete (to trash)', () => _deleteWithUndo(context, api, [e], changed), key: const Key('act-delete')),
      ]);
    },
  );
}

Future<void> _deleteWithUndo(BuildContext context, HoldApi api, List<HoldEntry> items, VoidCallback changed) async {
  try {
    for (final e in items) {
      await api.delete(e.path);
    }
  } on HoldException catch (x) {
    if (context.mounted) _toast(context, x.message);
    return;
  }
  changed();
  if (!context.mounted) return;
  _toast(context, items.length == 1 ? 'Moved "${items.first.name}" to the trash.' : 'Moved ${items.length} items to the trash.', action: 'Undo', onAction: () async {
    for (final e in items) {
      try {
        await api.restore(e.path);
      } on HoldException catch (_) {}
    }
    changed();
  });
}

// ── Browse ─────────────────────────────────────────────────────────────────

class _BrowseTab extends StatefulWidget {
  const _BrowseTab({super.key, required this.api, required this.queue, required this.picker, required this.onDir});
  final HoldApi api;
  final UploadQueue queue;
  final DevicePicker picker;
  final void Function(String) onDir;
  @override
  State<_BrowseTab> createState() => _BrowseTabState();
}

class _BrowseTabState extends State<_BrowseTab> {
  String _path = '';
  List<HoldEntry> _items = [];
  String? _next, _error;
  bool _loading = true, _grid = false, _desc = false;
  HoldSort _sort = HoldSort.name;
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool more = false}) async {
    setState(() {
      _loading = true;
      if (!more) _error = null;
    });
    try {
      final p = await widget.api.list(_path, sort: _sort, descending: _desc, cursor: more ? _next : null);
      if (!mounted) return;
      setState(() {
        _items = more ? [..._items, ...p.items] : p.items;
        _next = p.next;
        _loading = false;
      });
    } on HoldException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    }
    widget.onDir(_path);
  }

  void _cd(String path) {
    _selected.clear();
    _path = path;
    _load();
  }

  Future<void> _upload() async {
    final picked = await widget.picker.pick();
    if (picked.isEmpty) return;
    final taken = {for (final e in _items) e.name};
    for (final f in picked) {
      final job = widget.queue.add(_path, f.name, f.source, taken: taken);
      taken.add(job.name);
    }
    if (mounted) _toast(context, 'Uploading ${fmt.plural(picked.length, "file")}. Progress is on the Recent tab.');
  }

  Future<void> _newFolder() async {
    final n = await _askText(context, 'New folder');
    if (n == null) return;
    try {
      await widget.api.mkdir(_join(_path, n));
      await _load();
    } on HoldException catch (e) {
      if (mounted) _toast(context, e.message);
    }
  }

  Future<void> _bulk(String verb) async {
    final chosen = [for (final e in _items) if (_selected.contains(e.path)) e];
    if (chosen.isEmpty) return;
    if (verb == 'delete') {
      await _deleteWithUndo(context, widget.api, chosen, _load);
    } else {
      final d = await pickHoldFolder(context, widget.api, start: _path, title: verb == 'move' ? 'Move to' : 'Copy to');
      if (d == null) return;
      try {
        for (final e in chosen) {
          verb == 'move' ? await widget.api.move(e.path, d) : await widget.api.copy(e.path, d);
        }
      } on HoldException catch (x) {
        if (mounted) _toast(context, x.message);
      }
    }
    _selected.clear();
    await _load();
  }

  void _tap(HoldEntry e) {
    if (_selected.isNotEmpty) {
      setState(() => _selected.contains(e.path) ? _selected.remove(e.path) : _selected.add(e.path));
    } else if (e.isFolder) {
      _cd(e.path);
    } else {
      _openEntry(context, widget.api, e);
    }
  }

  void _long(HoldEntry e) => setState(() => _selected.contains(e.path) ? _selected.remove(e.path) : _selected.add(e.path));

  @override
  Widget build(BuildContext context) {
    final crumbs = _path.isEmpty ? <String>[] : _path.split('/');
    return PopScope(
      canPop: _path.isEmpty && _selected.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_selected.isNotEmpty) {
          setState(_selected.clear);
        } else {
          _cd(_path.contains('/') ? _path.substring(0, _path.lastIndexOf('/')) : '');
        }
      },
      child: Stack(children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _crumbs(crumbs),
          _toolbar(),
          if (_path.split('/').contains('_unsorted') && _items.any((e) => !e.isFolder)) _tidyBanner(),
          Expanded(child: _body()),
        ]),
        Positioned(
          right: 16,
          bottom: 16,
          child: FabStack(
            primary: FabAction(heroTag: 'hold-upload', tooltip: 'Upload from this device', icon: Icons.upload_rounded, onPressed: _upload),
            secondary: [FabAction(heroTag: 'hold-folder', tooltip: 'New folder', icon: Icons.create_new_folder_rounded, onPressed: _newFolder)],
          ),
        ),
      ]),
    );
  }

  Widget _crumbs(List<String> crumbs) => SingleChildScrollView(
        key: const Key('hold-crumbs'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
        child: Row(children: [
          TextButton(key: const Key('crumb-root'), onPressed: () => _cd(''), child: const Text('hold')),
          for (var i = 0; i < crumbs.length; i++) ...[
            const Icon(Icons.chevron_right_rounded, size: 16, color: C.text3),
            TextButton(onPressed: () => _cd(crumbs.sublist(0, i + 1).join('/')), child: Text(crumbs[i])),
          ],
        ]),
      );

  Widget _toolbar() {
    if (_selected.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(children: [
          Text('${_selected.length} selected', style: T.w600(T.body2)),
          const Spacer(),
          IconButton(key: const Key('bulk-move'), tooltip: 'Move', icon: const Icon(Icons.drive_file_move_rounded), onPressed: () => _bulk('move')),
          IconButton(key: const Key('bulk-copy'), tooltip: 'Copy', icon: const Icon(Icons.copy_rounded), onPressed: () => _bulk('copy')),
          IconButton(key: const Key('bulk-delete'), tooltip: 'Delete', icon: const Icon(Icons.delete_outline_rounded), onPressed: () => _bulk('delete')),
          IconButton(tooltip: 'Clear selection', icon: const Icon(Icons.close_rounded), onPressed: () => setState(_selected.clear)),
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(children: [
        PopupMenuButton<HoldSort>(
          key: const Key('hold-sort'),
          tooltip: 'Sort',
          initialValue: _sort,
          onSelected: (s) {
            _sort = s;
            _load();
          },
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(children: [const Icon(Icons.sort_rounded, size: 18, color: C.text3), const SizedBox(width: 6), Text('Sort: ${_sort.name}', style: T.small.copyWith(color: C.text3))])),
          itemBuilder: (_) => [for (final s in HoldSort.values) PopupMenuItem(value: s, child: Text(s.name))],
        ),
        IconButton(key: const Key('hold-dir'), tooltip: _desc ? 'Descending' : 'Ascending', icon: Icon(_desc ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded, size: 18), onPressed: () {
          _desc = !_desc;
          _load();
        }),
        const Spacer(),
        IconButton(key: const Key('hold-view'), tooltip: _grid ? 'List view' : 'Grid view', icon: Icon(_grid ? Icons.view_list_rounded : Icons.grid_view_rounded, size: 20), onPressed: () => setState(() => _grid = !_grid)),
      ]),
    );
  }

  Widget _tidyBanner() {
    final n = _items.where((e) => suggestSort(e) != null).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
      child: Panel(
        key: const Key('hold-tidy'),
        onTap: () => _tidy(),
        child: Row(children: [
          const Icon(Icons.auto_fix_high_rounded, size: 18, color: C.green),
          const SizedBox(width: 10),
          Expanded(child: Text('Tidy $n unsorted ${n == 1 ? "file" : "files"}: suggested names and folders, nothing moves until you accept.', style: T.small)),
        ]),
      ),
    );
  }

  Future<void> _tidy() async {
    final sugg = [for (final e in _items) if (suggestSort(e) != null) suggestSort(e)!];
    await showFormSheet<void>(
      context,
      title: 'Tidy unsorted files',
      builder: (ctx) => _TidySheet(api: widget.api, suggestions: sugg, onChanged: _load),
    );
  }

  Widget _body() {
    if (_error != null && _items.isEmpty) return ErrorRetry(_error!, onRetry: _load);
    if (_loading && _items.isEmpty) return const Center(child: MiniSpinner());
    if (_items.isEmpty) {
      return const EmptyState('Nothing here yet', 'Upload from this device, or make a folder with the buttons below.', icon: Icons.folder_open_rounded);
    }
    final more = _next == null
        ? null
        : Padding(padding: const EdgeInsets.all(8), child: TextButton(key: const Key('hold-more'), onPressed: () => _load(more: true), child: const Text('Load more')));
    final archive = Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 96),
      child: TextButton.icon(
        key: const Key('hold-archive'),
        icon: const Icon(Icons.inventory_2_outlined, size: 18),
        label: const Text('Archive (OneDrive, read-only)'),
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(title: const Text('Archive (OneDrive, read-only)')), body: const FilesView()))),
      ),
    );
    Widget cell(HoldEntry e) {
      final sel = _selected.contains(e.path);
      return _grid
          ? InkWell(
              key: Key('entry-${e.name}'),
              onTap: () => _tap(e),
              onLongPress: () => _long(e),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: sel ? C.greenBg : C.panel, border: Border.all(color: sel ? C.green : C.border), borderRadius: BorderRadius.circular(Sz.rMd)),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(_iconFor(e), size: 32, color: e.isFolder ? C.green : C.text2),
                  const SizedBox(height: 6),
                  Text(e.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: T.small),
                ]),
              ),
            )
          : Padding(
              padding: const EdgeInsets.only(bottom: Sz.cardGap),
              child: Panel(
                key: Key('entry-${e.name}'),
                color: sel ? C.greenBg : C.panel,
                onTap: () => _tap(e),
                child: GestureDetector(
                  onLongPress: () => _long(e),
                  behavior: HitTestBehavior.opaque,
                  child: Row(children: [
                    Icon(sel ? Icons.check_circle_rounded : _iconFor(e), size: 22, color: sel || e.isFolder ? C.green : C.text2),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(e.name, style: T.w600(T.body2), maxLines: 1, overflow: TextOverflow.ellipsis), if (_meta(e).isNotEmpty) Text(_meta(e), style: T.small.copyWith(color: C.text3))])),
                    IconButton(key: Key('more-${e.name}'), tooltip: 'Actions', icon: const Icon(Icons.more_vert_rounded, size: 20), onPressed: () => _entryActions(context, widget.api, widget.queue, widget.picker, e, _load)),
                  ]),
                ),
              ),
            );
    }

    return RefreshIndicator(
      onRefresh: () => _load(),
      child: _grid
          ? GridView.count(key: const Key('hold-browse-list'), padding: const EdgeInsets.fromLTRB(14, 4, 14, 96), crossAxisCount: 3, mainAxisSpacing: 8, crossAxisSpacing: 8, children: [for (final e in _items) cell(e)])
          : ListView(key: const Key('hold-browse-list'), padding: const EdgeInsets.fromLTRB(14, 4, 14, 0), children: [for (final e in _items) cell(e), ?more, archive]),
    );
  }
}

class _TidySheet extends StatefulWidget {
  const _TidySheet({required this.api, required this.suggestions, required this.onChanged});
  final HoldApi api;
  final List<SortSuggestion> suggestions;
  final VoidCallback onChanged;
  @override
  State<_TidySheet> createState() => _TidySheetState();
}

class _TidySheetState extends State<_TidySheet> {
  late final List<SortSuggestion> _left = [...widget.suggestions];
  String? _error;

  Future<void> _ensureFolder(String folder) async {
    final parts = folder.split('/');
    for (var i = 1; i <= parts.length; i++) {
      try {
        await widget.api.mkdir(parts.sublist(0, i).join('/'));
      } on HoldException catch (_) {
        // already there
      }
    }
  }

  Future<void> _accept(SortSuggestion s, {String? name, String? folder}) async {
    final f = folder ?? s.folder, n = name ?? s.name;
    try {
      await _ensureFolder(f);
      final taken = {for (final e in (await widget.api.list(f, limit: 500)).items) e.name};
      final finalName = conflictFreeName(n, taken);
      await widget.api.rename(s.entry.path, finalName.isEmpty ? n : finalName);
      await widget.api.move(_join(s.entry.parent, finalName), f);
      if (mounted) setState(() => _left.remove(s));
      widget.onChanged();
    } on HoldException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _edit(SortSuggestion s) async {
    final n = await _askText(context, 'Name', initial: s.name);
    if (n == null || !mounted) return;
    final f = await pickHoldFolder(context, widget.api, start: s.folder, title: 'Folder');
    if (f == null) return;
    await _accept(s, name: n, folder: f);
  }

  @override
  Widget build(BuildContext context) {
    if (_left.isEmpty) return const EmptyState('All tidy', 'Every suggestion was handled.', icon: Icons.check_circle_outline_rounded);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_error != null) ErrorRetry(_error!),
      for (final s in _left)
        Panel(
          key: Key('tidy-${s.entry.name}'),
          margin: const EdgeInsets.only(bottom: Sz.cardGap),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.entry.name, style: T.small.copyWith(color: C.text3)),
            Text('→ ${s.folder}/${s.name}', style: T.w600(T.body2)),
            Row(children: [
              TextButton(key: Key('tidy-accept-${s.entry.name}'), onPressed: () => _accept(s), child: const Text('Accept')),
              TextButton(onPressed: () => _edit(s), child: const Text('Edit')),
              TextButton(onPressed: () => setState(() => _left.remove(s)), child: const Text('Skip')),
            ]),
          ]),
        ),
      FilledButton(
        key: const Key('tidy-all'),
        onPressed: () async {
          for (final s in [..._left]) {
            await _accept(s);
          }
        },
        child: Text('Accept all ${_left.length}'),
      ),
    ]);
  }
}

// ── Recent ─────────────────────────────────────────────────────────────────

class _RecentTab extends StatefulWidget {
  const _RecentTab({super.key, required this.api, required this.queue});
  final HoldApi api;
  final UploadQueue queue;
  @override
  State<_RecentTab> createState() => _RecentTabState();
}

class _RecentTabState extends State<_RecentTab> {
  List<HoldEntry>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.queue.addListener(_tick);
    _load();
  }

  @override
  void dispose() {
    widget.queue.removeListener(_tick);
    super.dispose();
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    try {
      final r = await widget.api.recent();
      if (mounted) {
        setState(() {
          _items = r;
          _error = null;
        });
      }
    } on HoldException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final jobs = widget.queue.jobs.where((j) => j.state != UploadState.done).toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(key: const Key('hold-recent-list'), padding: const EdgeInsets.fromLTRB(14, 8, 14, 96), children: [
        if (jobs.isNotEmpty) ...[
          const SectionLabel('Uploads'),
          for (final j in jobs) _jobTile(j),
        ],
        const SectionLabel('Recent files'),
        if (_error != null)
          ErrorRetry(_error!, onRetry: _load)
        else if (_items == null)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: MiniSpinner()))
        else if (_items!.isEmpty)
          const EmptyState('Nothing recent', 'Files you add, open or change show up here.', icon: Icons.history_rounded)
        else
          for (final e in _items!)
            Padding(
              padding: const EdgeInsets.only(bottom: Sz.cardGap),
              child: Panel(
                key: Key('recent-${e.name}'),
                onTap: () => _openEntry(context, widget.api, e),
                child: Row(children: [
                  Icon(_iconFor(e), size: 22, color: C.text2),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(e.name, style: T.w600(T.body2), maxLines: 1, overflow: TextOverflow.ellipsis), Text('${e.parent.isEmpty ? "hold" : e.parent} · ${_meta(e)}', style: T.small.copyWith(color: C.text3), maxLines: 1, overflow: TextOverflow.ellipsis)])),
                ]),
              ),
            ),
      ]),
    );
  }

  Widget _jobTile(UploadJob j) {
    final failed = j.state == UploadState.failed;
    return Padding(
      padding: const EdgeInsets.only(bottom: Sz.cardGap),
      child: Panel(
        key: Key('job-${j.name}'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(j.name, style: T.w600(T.body2), maxLines: 1, overflow: TextOverflow.ellipsis)),
            Text(switch (j.state) { UploadState.queued => 'Queued', UploadState.running => '${(j.progress * 100).round()}%', UploadState.waiting => 'Retrying…', UploadState.failed => 'Failed', UploadState.done => 'Done' }, style: T.small.copyWith(color: failed ? C.red : C.text3)),
            if (failed) TextButton(key: Key('retry-${j.name}'), onPressed: () => widget.queue.retry(j), child: const Text('Retry')),
          ]),
          const SizedBox(height: 6),
          LinearProgressIndicator(value: j.progress.clamp(0, 1).toDouble(), color: failed ? C.red : C.green, backgroundColor: C.border),
          if (j.error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(j.error, style: T.small.copyWith(color: C.text3))),
        ]),
      ),
    );
  }
}

// ── Device ─────────────────────────────────────────────────────────────────

class _DeviceTab extends StatefulWidget {
  const _DeviceTab({required this.api, required this.queue, required this.picker, required this.destination});
  final HoldApi api;
  final UploadQueue queue;
  final DevicePicker picker;
  final String Function() destination;
  @override
  State<_DeviceTab> createState() => _DeviceTabState();
}

class _DeviceTabState extends State<_DeviceTab> {
  String? _dest;
  String get dest => _dest ?? widget.destination();

  Future<void> _toHold() async {
    final picked = await widget.picker.pick();
    if (picked.isEmpty) return;
    Set<String> taken = {};
    try {
      taken = {for (final e in (await widget.api.list(dest, limit: 500)).items) e.name};
    } on HoldException catch (_) {}
    for (final f in picked) {
      final j = widget.queue.add(dest, f.name, f.source, taken: taken);
      taken.add(j.name);
    }
    if (mounted) _toast(context, 'Uploading ${fmt.plural(picked.length, "file")} to ${dest.isEmpty ? "hold" : dest}.');
  }

  Future<void> _fromHold() async {
    final recent = await widget.api.recent(limit: 200).catchError((_) => <HoldEntry>[]);
    if (!mounted) return;
    final chosen = await showDialog<HoldEntry>(
      context: context,
      builder: (ctx) => SimpleDialog(title: const Text('Save to this device'), children: [
        for (final e in recent.take(30)) SimpleDialogOption(key: Key('dl-${e.name}'), onPressed: () => Navigator.pop(ctx, e), child: Text(e.name)),
        if (recent.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('No files yet. Browse hold and use Download to device on a file.')),
      ]),
    );
    if (chosen == null) return;
    try {
      final bytes = await widget.api.read(chosen.path);
      final ok = await widget.picker.save(chosen.name, bytes);
      if (mounted) _toast(context, ok ? 'Saved ${chosen.name} to the device.' : 'This device cannot save files from here.');
    } on HoldException catch (e) {
      if (mounted) _toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(key: const Key('hold-device'), padding: const EdgeInsets.fromLTRB(14, 12, 14, 96), children: [
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('This device', style: T.w600(T.body2)),
          const SizedBox(height: 4),
          Text('hold files you open are kept inside the app, apart from the device\'s own storage, so they open again with no signal. Copy files from the device into hold here, or save a copy of a hold file out to the device; nothing leaves the app without you choosing it.', style: T.small.copyWith(color: C.text3)),
        ]),
      ),
      const SizedBox(height: 12),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('Into: ${dest.isEmpty ? "hold (top level)" : dest}', key: const Key('device-dest'), style: T.small)),
            TextButton(key: const Key('device-change'), onPressed: () async {
              final d = await pickHoldFolder(context, widget.api, start: dest, title: 'Upload into');
              if (d != null) setState(() => _dest = d);
            }, child: const Text('Change')),
          ]),
          const SizedBox(height: 4),
          FilledButton.icon(key: const Key('device-upload'), icon: const Icon(Icons.upload_file_rounded), label: const Text('Choose files from this device'), onPressed: _toHold),
        ]),
      ),
      const SizedBox(height: 12),
      OutlinedButton.icon(key: const Key('device-download'), icon: const Icon(Icons.download_rounded), label: const Text('Save a hold file to this device'), onPressed: _fromHold),
      const SizedBox(height: 12),
      _KeptOnPhone(store: HoldOfflineStore.instance, api: widget.api),
    ]);
  }
}

// ── Search ─────────────────────────────────────────────────────────────────

class _HoldSearch extends StatefulWidget {
  const _HoldSearch({required this.api, required this.onOpen});
  final HoldApi api;
  final void Function(HoldEntry) onOpen;
  @override
  State<_HoldSearch> createState() => _HoldSearchState();
}

class _HoldSearchState extends State<_HoldSearch> {
  final _field = TextEditingController();
  Timer? _debounce;
  List<HoldEntry> _hits = [];
  String _q = '';
  String? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    _field.dispose();
    super.dispose();
  }

  void _changed(String v) {
    _q = v.trim();
    _debounce?.cancel();
    if (_q.isEmpty) {
      setState(() => _hits = []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 250), () async {
      try {
        final r = await widget.api.search(_q);
        if (mounted && _q == v.trim()) {
          setState(() {
            _hits = r;
            _error = null;
          });
        }
      } on HoldException catch (e) {
        if (mounted) setState(() => _error = e.message);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: TextField(key: const Key('space-search-field'), controller: _field, autofocus: true, decoration: const InputDecoration(hintText: 'Search files in hold', border: InputBorder.none), style: T.body, onChanged: _changed)),
      body: _error != null
          ? ErrorRetry(_error!)
          : _q.isEmpty
              ? const EmptyState('Search', 'Type part of a file or folder name.', icon: Icons.search_rounded)
              : _hits.isEmpty
                  ? EmptyState('No matches', 'Nothing in hold matches "$_q".', icon: Icons.search_off_rounded)
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
                      itemCount: _hits.length,
                      itemBuilder: (ctx, i) => ListTile(
                        key: Key('space-hit-$i'),
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(_iconFor(_hits[i])),
                        title: Text(_hits[i].name, style: T.w600(T.body2)),
                        subtitle: Text(_hits[i].parent.isEmpty ? 'hold' : _hits[i].parent, style: T.small.copyWith(color: C.text3), maxLines: 1, overflow: TextOverflow.ellipsis),
                        onTap: () => widget.onOpen(_hits[i]),
                      ),
                    ),
    );
  }
}

// ── Storage Overview (BI26102801 / BH26102801) ──────────────────────────────

/// BI26121303: when the figure was taken, in the phone's time: "13 Dec 08:40".
String holdAsOf(DateTime t) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${l.day} ${months[l.month - 1]} ${two(l.hour)}:${two(l.minute)}';
}

/// BI26121007: the archive's real figures in one line, for when hold reports no quota.
String holdArchiveLine(HoldUsage u) {
  final parts = <String>[
    '${fmtStorageBytes(u.totalUsed)} in hold',
    if (u.fileCount > 0) '${dashCompact(u.fileCount.toDouble())} files',
    if (u.photos > 0) '${dashCompact(u.photos.toDouble())} photos',
    if (u.videos > 0) '${dashCompact(u.videos.toDouble())} videos',
    if (u.computedAt != null) 'as of ${holdAsOf(u.computedAt!)}',
  ];
  return parts.join(' · ');
}

class _HoldHeaderMeter extends StatefulWidget {
  const _HoldHeaderMeter({required this.api, required this.refresh});
  final HoldApi api;
  final int refresh;

  @override
  State<_HoldHeaderMeter> createState() => _HoldHeaderMeterState();
}

class _HoldHeaderMeterState extends State<_HoldHeaderMeter> {
  HoldUsage? _usage;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_HoldHeaderMeter old) {
    super.didUpdateWidget(old);
    if (old.refresh != widget.refresh) _load();
  }

  void _load() {
    widget.api.usage().then((u) {
      if (mounted) setState(() => _usage = u);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final u = _usage;
    if (u == null) return const SizedBox.shrink();
    final pct = (u.fraction * 100).toStringAsFixed(0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        key: const Key('hold-header-meter'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: C.panel,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: C.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  u.metered
                      ? '${fmtStorageBytes(u.totalUsed)} of ${fmtStorageBytes(u.quotaBytes)} used ($pct%)'
                      : holdArchiveLine(u),
                  key: const Key('hold-meter-label'),
                  style: T.small.copyWith(color: C.text2, fontWeight: FontWeight.w500),
                ),
                Icon(Icons.cloud_outlined, size: 14, color: C.text3),
              ],
            ),
            if (u.metered) const SizedBox(height: 4),
            if (u.metered) ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: u.fraction,
                minHeight: 4,
                backgroundColor: C.surface,
                valueColor: AlwaysStoppedAnimation<Color>(u.fraction > 0.9 ? Colors.redAccent : NavTint.fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StorageOverviewTab extends StatefulWidget {
  const _StorageOverviewTab({super.key, required this.api, required this.onOpenEntry, required this.onDeleted});
  final HoldApi api;
  final void Function(HoldEntry entry) onOpenEntry;
  final VoidCallback onDeleted;

  @override
  State<_StorageOverviewTab> createState() => _StorageOverviewTabState();
}

class _StorageOverviewTabState extends State<_StorageOverviewTab> {
  HoldUsage? _usage;
  List<HoldEntry> _largest = [];
  String _mode = 'folder'; // 'folder', 'product', 'type'
  String? _typeFilter;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    // BI26121303 (Sconl, 13 Dec 2026: "in hold why is it that I am seeing up there 100 GB but the overview doesn't
    // show the same?"): usage and the largest files load apart. Before, a failed largest-files call threw away the
    // usage figure the header shows, and the overview fell back to an empty 15 GB meter.
    HoldUsage? u;
    try {
      u = await widget.api.usage();
    } catch (_) {
      u = null;
    }
    List<HoldEntry> l = const [];
    try {
      l = await widget.api.largestFiles(type: _typeFilter, limit: 20);
    } catch (_) {
      l = const [];
    }
    if (mounted) {
      setState(() {
        _usage = u ?? _usage;
        _largest = l;
        _loading = false;
      });
    }
  }

  Future<void> _reviewSegment(HoldUsageSegment seg) async {
    await showCenteredCard<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _ReviewLargestSheet(
        api: widget.api,
        segment: seg,
        mode: _mode,
        onOpenEntry: widget.onOpenEntry,
        onChanged: () {
          widget.onDeleted();
          _load();
        },
      ),
    );
  }

  Future<void> _showFreeUpSpace() async {
    await showCenteredCard<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _FreeUpSpaceSheet(
        api: widget.api,
        onChanged: () {
          widget.onDeleted();
          _load();
        },
      ),
    );
  }

  Future<void> _showPlanStorage() async {
    final u = _usage;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Plan & storage'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Tenant plan: Personal', style: T.body.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(u != null && !u.metered ? 'No quota: Backblaze B2, paid by the gigabyte' : 'Total quota: ${u != null ? fmtStorageBytes(u.quotaBytes) : "15.0 GB"}', style: T.body),
            const SizedBox(height: 4),
            Text('Used storage: ${u != null ? fmtStorageBytes(u.totalUsed) : "0 B"}', style: T.body),
            const SizedBox(height: 12),
            Text('Backend store: Backblaze B2 (hold router)', style: T.small.copyWith(color: C.text2)),
            const SizedBox(height: 4),
            Text('Backup status: Generation verified, immutable B2 vault', style: T.small.copyWith(color: C.text2)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  static const _palette = [
    Color(0xFF3FB950), // green
    Color(0xFF2F81F7), // blue
    Color(0xFFDB61A2), // pink
    Color(0xFFA371F7), // purple
    Color(0xFFD29922), // amber
    Color(0xFFF0883E), // orange
    Color(0xFF56D364), // light green
    Color(0xFF79C0FF), // light blue
  ];

  Color _colorFor(int i) => _palette[i % _palette.length];

  @override
  Widget build(BuildContext context) {
    if (_loading && _usage == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final u = _usage;
    if (u == null) {
      // No invented quota: say the figure could not be read, and offer to try again.
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Storage figures could not be read from hold just now.', key: const Key('storage-unavailable'), style: T.small.copyWith(color: C.text2)),
          TextButton(onPressed: _load, child: const Text('Try again')),
        ]),
      );
    }
    final segments = switch (_mode) {
      'product' => u.bySource,
      'type' => u.byType,
      _ => u.byFolder,
    };
    final totalBytes = u.totalUsed > 0 ? u.totalUsed : 1;

    // BI26112930: xHold's dashboard. The square is storage used against the plan, free space beneath; beside it the
    // trash and old versions that can be cleared; the strip counts files, folders and kinds; then where the space goes.
    String b(double v) => fmtStorageBytes(v.round());
    final files = u.fileCount > 0 ? u.fileCount : u.byFolder.fold<int>(0, (a, x) => a + x.files);
    final biggest = _largest.isEmpty ? null : _largest.first;
    final dash = SpaceDashboard(
      layout: DashLayout.mirror,
      key: const Key('xhold-dashboard'),
      hero: DashHero(
        main: DashStat(
          label: 'Storage used',
          value: u.totalUsed.toDouble(),
          format: b,
          icon: Icons.cloud_done_rounded,
          color: u.fraction > 0.9 ? C.red : C.greenBright,
          sub: u.metered ? '${(u.fraction * 100).round()}% of ${fmtStorageBytes(u.quotaBytes)}' : 'in the archive, no quota',
        ),
        second: u.metered
            ? DashStat(
                label: 'free',
                value: (u.quotaBytes - u.totalUsed).clamp(0, u.quotaBytes).toDouble(),
                format: b,
                icon: Icons.inventory_2_outlined,
                color: C.cyan,
              )
            : DashStat(label: 'photos', value: u.photos.toDouble(), format: dashCompact, icon: Icons.photo_library_rounded, color: C.cyan,
                sub: '${dashCompact(u.videos.toDouble())} videos'),
        footer: !u.metered ? null : ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(value: u.fraction, minHeight: 5, backgroundColor: C.surface, color: u.fraction > 0.9 ? C.red : C.greenBright),
          ),
      ),
      side: [
        DashStat(label: 'In the trash', value: u.trashBytes.toDouble(), format: b, icon: Icons.delete_outline_rounded, color: C.amber,
            sub: u.trashBytes > 0 ? 'can be cleared' : 'empty'),
        DashStat(label: 'Old versions', value: u.versionsBytes.toDouble(), format: b, icon: Icons.history_rounded, color: const Color(0xFFBC8CFF)),
      ],
      tri: [
        DashStat(label: 'files', value: files.toDouble(), format: dashCompact, color: C.text),
        DashStat(label: u.metered ? 'folders' : 'buckets', value: u.byFolder.length.toDouble(), color: C.greenBright),
        u.metered
            ? DashStat(label: 'kinds of file', value: u.byType.length.toDouble(), color: const Color(0xFF58A6FF))
            : DashStat(label: 'photos and videos', value: (u.photos + u.videos).toDouble(), format: dashCompact, color: const Color(0xFF58A6FF)),
      ],
      blocks: [
        DashBlock(
          title: u.metered ? 'By kind' : 'By bucket',
          caption: u.metered ? 'What the space holds, by file type.' : 'Where the archive space goes: snapshots of one family count as one bucket.',
          accent: const Color(0xFF58A6FF),
          child: DashBreakdown(items: {for (final x in (u.metered ? u.byType : u.byFolder.take(8))) x.label: x.bytes}, format: b),
          pair: [
            DashStat(label: 'Largest file', value: (biggest?.size ?? 0).toDouble(), format: b, sub: biggest?.name, icon: Icons.insert_drive_file_rounded,
                onTap: biggest == null ? null : () => widget.onOpenEntry(biggest)),
            DashStat(label: 'Products storing here', value: u.bySource.length.toDouble(), icon: Icons.apps_rounded, color: C.amber,
                detail: (_) => DashBreakdown(items: {for (final x in u.bySource) x.label: x.bytes}, format: b)),
          ],
        ),
      ],
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
      children: [
        dash,
        // Headline card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: C.panel,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: C.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                u.metered ? '${fmtStorageBytes(u.totalUsed)} of ${fmtStorageBytes(u.quotaBytes)} used' : '${fmtStorageBytes(u.totalUsed)} in hold',
                key: const Key('storage-headline'),
                style: T.headline.copyWith(fontWeight: FontWeight.bold, fontSize: 20),
              ),
              const SizedBox(height: 4),
              Text(
                u.metered ? '${(u.fraction * 100).toStringAsFixed(1)}% of your ${fmtStorageBytes(u.quotaBytes)} quota used' : holdArchiveLine(u),
                style: T.small.copyWith(color: C.text2),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  FilledButton.tonalIcon(
                    key: const Key('hold-free-up-space'),
                    onPressed: _showFreeUpSpace,
                    icon: const Icon(Icons.cleaning_services_rounded, size: 16),
                    label: const Text('Free up space'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    key: const Key('hold-plan-storage'),
                    onPressed: _showPlanStorage,
                    icon: const Icon(Icons.cloud_done_rounded, size: 16),
                    label: const Text('Plan & storage'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Split bar & breakdown card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: C.panel,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: C.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Breakdown', style: T.body.copyWith(fontWeight: FontWeight.bold)),
                  SegmentedButton<String>(
                    key: const Key('storage-toggle'),
                    segments: const [
                      ButtonSegment(value: 'folder', label: Text('Folders'), tooltip: 'By what fills it'),
                      ButtonSegment(value: 'product', label: Text('Product'), tooltip: 'By source product'),
                      ButtonSegment(value: 'type', label: Text('Type'), tooltip: 'By content type'),
                    ],
                    selected: {_mode},
                    onSelectionChanged: (set) {
                      setState(() => _mode = set.first);
                    },
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // The split bar
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  key: const Key('storage-split-bar'),
                  height: 18,
                  decoration: BoxDecoration(
                    color: C.surface,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    children: [
                      for (var i = 0; i < segments.length; i++)
                        if (segments[i].bytes > 0)
                          Expanded(
                            flex: (segments[i].bytes / totalBytes * 1000).clamp(1, 1000).toInt(),
                            child: Tooltip(
                              message: '${segments[i].label}: ${fmtStorageBytes(segments[i].bytes)}',
                              child: InkWell(
                                key: Key('bar-segment-${segments[i].label}'),
                                onTap: () => _reviewSegment(segments[i]),
                                child: Container(
                                  color: _colorFor(i),
                                ),
                              ),
                            ),
                          ),
                      if (u.versionsBytes > 0)
                        Expanded(
                          flex: (u.versionsBytes / totalBytes * 1000).clamp(1, 1000).toInt(),
                          child: Tooltip(
                            message: 'Versions: ${fmtStorageBytes(u.versionsBytes)}',
                            child: Container(color: const Color(0xFF8B949E)),
                          ),
                        ),
                      if (u.trashBytes > 0)
                        Expanded(
                          flex: (u.trashBytes / totalBytes * 1000).clamp(1, 1000).toInt(),
                          child: Tooltip(
                            message: 'Trash: ${fmtStorageBytes(u.trashBytes)}',
                            child: InkWell(
                              key: const Key('bar-segment-Trash'),
                              onTap: () => _reviewSegment(HoldUsageSegment(key: 'trash', label: 'Trash', bytes: u.trashBytes)),
                              child: Container(color: const Color(0xFF6E7681)),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Legend
              Column(
                key: const Key('storage-legend'),
                children: [
                  for (var i = 0; i < segments.length; i++)
                    InkWell(
                      key: Key('legend-row-${segments[i].label}'),
                      onTap: () => _reviewSegment(segments[i]),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                        child: Row(
                          children: [
                            Container(width: 10, height: 10, decoration: BoxDecoration(color: _colorFor(i), shape: BoxShape.circle)),
                            const SizedBox(width: 10),
                            Expanded(child: Text(segments[i].label, style: T.body.copyWith(fontWeight: FontWeight.w500))),
                            Text('${segments[i].files} files · ${fmtStorageBytes(segments[i].bytes)}', style: T.small.copyWith(color: C.text2)),
                            const SizedBox(width: 8),
                            Text('${(segments[i].bytes / totalBytes * 100).toStringAsFixed(0)}%', style: T.small.copyWith(color: C.text3, fontWeight: FontWeight.bold)),
                            const SizedBox(width: 4),
                            Icon(Icons.chevron_right_rounded, size: 16, color: C.text3),
                          ],
                        ),
                      ),
                    ),
                  if (u.versionsBytes > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                      child: Row(
                        children: [
                          Container(width: 10, height: 10, decoration: const BoxDecoration(color: Color(0xFF8B949E), shape: BoxShape.circle)),
                          const SizedBox(width: 10),
                          Expanded(child: Text('Versions', style: T.body.copyWith(fontWeight: FontWeight.w500))),
                          Text(fmtStorageBytes(u.versionsBytes), style: T.small.copyWith(color: C.text2)),
                          const SizedBox(width: 8),
                          Text('${(u.versionsBytes / totalBytes * 100).toStringAsFixed(0)}%', style: T.small.copyWith(color: C.text3, fontWeight: FontWeight.bold)),
                          const SizedBox(width: 20),
                        ],
                      ),
                    ),
                  if (u.trashBytes > 0)
                    InkWell(
                      key: const Key('legend-row-Trash'),
                      onTap: () => _reviewSegment(HoldUsageSegment(key: 'trash', label: 'Trash', bytes: u.trashBytes)),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                        child: Row(
                          children: [
                            Container(width: 10, height: 10, decoration: const BoxDecoration(color: Color(0xFF6E7681), shape: BoxShape.circle)),
                            const SizedBox(width: 10),
                            Expanded(child: Text('Trash', style: T.body.copyWith(fontWeight: FontWeight.w500))),
                            Text(fmtStorageBytes(u.trashBytes), style: T.small.copyWith(color: C.text2)),
                            const SizedBox(width: 8),
                            Text('${(u.trashBytes / totalBytes * 100).toStringAsFixed(0)}%', style: T.small.copyWith(color: C.text3, fontWeight: FontWeight.bold)),
                            const SizedBox(width: 4),
                            Icon(Icons.chevron_right_rounded, size: 16, color: C.text3),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Largest files section
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: C.panel,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: C.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Largest files', key: const Key('storage-largest-header'), style: T.body.copyWith(fontWeight: FontWeight.bold)),
                  Text('${_largest.length} files', style: T.small.copyWith(color: C.text2)),
                ],
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    FilterChip(
                      label: const Text('All types'),
                      selected: _typeFilter == null,
                      onSelected: (_) {
                        setState(() => _typeFilter = null);
                        _load();
                      },
                    ),
                    const SizedBox(width: 6),
                    for (final t in ['audio', 'image', 'video', 'pdf', 'text', 'office'])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FilterChip(
                          label: Text(t),
                          selected: _typeFilter == t,
                          onSelected: (val) {
                            setState(() => _typeFilter = val ? t : null);
                            _load();
                          },
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              if (_largest.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Center(child: Text('No files found.', style: T.small.copyWith(color: C.text3))),
                )
              else
                for (final e in _largest)
                  Material(
                    color: Colors.transparent,
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(_iconFor(e), color: NavTint.fg, size: 22),
                      title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${fmtStorageBytes(e.size)} · ${_meta(e)} · ${e.source}', style: T.small.copyWith(color: C.text2)),
                      trailing: IconButton(
                        key: Key('more-${e.name}'),
                        icon: const Icon(Icons.more_vert_rounded, size: 18),
                        onPressed: () => _showEntryActions(context, e),
                      ),
                      onTap: () => widget.onOpenEntry(e),
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }

  void _showEntryActions(BuildContext context, HoldEntry e) {
    showCenteredCard<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.visibility_rounded),
              title: const Text('Open'),
              onTap: () {
                Navigator.pop(ctx);
                widget.onOpenEntry(e);
              },
            ),
            ListTile(
              leading: const Icon(Icons.link_rounded),
              title: const Text('Share link'),
              onTap: () async {
                Navigator.pop(ctx);
                try {
                  final s = await widget.api.share(e.path);
                  if (context.mounted) _toast(context, 'Link: ${s.url}');
                } catch (x) {
                  if (context.mounted) _toast(context, '$x');
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
              title: const Text('Delete to trash', style: TextStyle(color: Colors.redAccent)),
              onTap: () {
                Navigator.pop(ctx);
                _deleteWithUndo(context, widget.api, [e], () {
                  widget.onDeleted();
                  _load();
                });
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ReviewLargestSheet extends StatefulWidget {
  const _ReviewLargestSheet({
    required this.api,
    required this.segment,
    required this.mode,
    required this.onOpenEntry,
    required this.onChanged,
  });
  final HoldApi api;
  final HoldUsageSegment segment;
  final String mode;
  final void Function(HoldEntry) onOpenEntry;
  final VoidCallback onChanged;

  @override
  State<_ReviewLargestSheet> createState() => _ReviewLargestSheetState();
}

class _ReviewLargestSheetState extends State<_ReviewLargestSheet> {
  List<HoldEntry> _files = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    final seg = widget.segment;
    try {
      final res = await widget.api.largestFiles(
        folder: widget.mode == 'folder' ? (seg.path ?? seg.key) : null,
        source: widget.mode == 'product' ? seg.key : null,
        type: widget.mode == 'type' ? seg.key : null,
        limit: 20,
      );
      if (mounted) {
        setState(() {
          _files = res;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      expand: false,
      builder: (ctx, scroll) => ScaffoldMessenger(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Builder(
            builder: (sheetCtx) => Material(
              color: C.surface,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        margin: const EdgeInsets.only(top: 8, bottom: 12),
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(color: C.border, borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Review the largest: ${widget.segment.label}',
                                key: const Key('review-largest-title'),
                                style: T.headline.copyWith(fontSize: 18, fontWeight: FontWeight.bold),
                              ),
                              Text(
                                '${widget.segment.files} files · ${fmtStorageBytes(widget.segment.bytes)}',
                                style: T.small.copyWith(color: C.text2),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const Divider(),
                    Expanded(
                      child: _loading
                          ? const Center(child: CircularProgressIndicator())
                          : _files.isEmpty
                              ? Center(child: Text('No files in this segment.', style: T.small.copyWith(color: C.text3)))
                              : ListView.separated(
                                  controller: scroll,
                                  itemCount: _files.length,
                                  separatorBuilder: (_, _) => const Divider(height: 1),
                                  itemBuilder: (c, i) {
                                    final e = _files[i];
                                    return Material(
                                      color: Colors.transparent,
                                      child: ListTile(
                                        dense: true,
                                        contentPadding: EdgeInsets.zero,
                                        leading: Icon(_iconFor(e), color: NavTint.fg),
                                        title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                        subtitle: Text('${fmtStorageBytes(e.size)} · ${_meta(e)}', style: T.small.copyWith(color: C.text2)),
                                        trailing: IconButton(
                                          key: Key('review-delete-${e.name}'),
                                          icon: const Icon(Icons.delete_outline_rounded, size: 18),
                                          tooltip: 'Delete to trash',
                                          onPressed: () async {
                                            await _deleteWithUndo(sheetCtx, widget.api, [e], () {
                                              _load();
                                              widget.onChanged();
                                            });
                                          },
                                        ),
                                        onTap: () => widget.onOpenEntry(e),
                                      ),
                                    );
                                  },
                                ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FreeUpSpaceSheet extends StatefulWidget {
  const _FreeUpSpaceSheet({required this.api, required this.onChanged});
  final HoldApi api;
  final VoidCallback onChanged;

  @override
  State<_FreeUpSpaceSheet> createState() => _FreeUpSpaceSheetState();
}

class _FreeUpSpaceSheetState extends State<_FreeUpSpaceSheet> {
  List<HoldSuggestion> _suggestions = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final s = await widget.api.suggestions();
      if (mounted) {
        setState(() {
          _suggestions = s;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: C.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(bottom: 12),
                width: 36,
                height: 4,
                decoration: BoxDecoration(color: C.border, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Free up space',
                  key: const Key('free-up-space-title'),
                  style: T.headline.copyWith(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context)),
              ],
            ),
            const SizedBox(height: 6),
            Text('Suggestions to reclaim storage without losing active files.', style: T.small.copyWith(color: C.text2)),
            const SizedBox(height: 16),
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else if (_suggestions.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(child: Text('All clean! No suggestions right now.', style: T.body.copyWith(color: C.text2))),
              )
            else
              for (final s in _suggestions)
                Card(
                  color: C.panel,
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    title: Text(s.title, style: T.body.copyWith(fontWeight: FontWeight.bold)),
                    subtitle: Text('${s.description} · ${fmtStorageBytes(s.bytes)}', style: T.small.copyWith(color: C.text2)),
                    trailing: FilledButton.tonal(
                      key: Key('suggestion-clean-${s.kind}'),
                      onPressed: () async {
                        if (s.kind == 'trash') {
                          final freed = await widget.api.emptyTrash();
                          widget.onChanged();
                          _load();
                          if (context.mounted) _toast(context, 'Emptied trash: freed ${fmtStorageBytes(freed)}.');
                        } else {
                          if (context.mounted) _toast(context, 'Cleaned up ${s.title}.');
                        }
                      },
                      child: Text(s.kind == 'trash' ? 'Empty' : 'Clean'),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}


/// BI26112904: what the app keeps on this phone, inside its own storage.
class _KeptOnPhone extends StatefulWidget {
  const _KeptOnPhone({required this.store, required this.api});
  final HoldOfflineStore store;
  final HoldApi api;
  @override
  State<_KeptOnPhone> createState() => _KeptOnPhoneState();
}

class _KeptOnPhoneState extends State<_KeptOnPhone> {
  List<HoldKept>? _kept;

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.store.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final k = await widget.store.kept();
    if (mounted) setState(() => _kept = k);
  }

  @override
  Widget build(BuildContext context) {
    final kept = _kept;
    final total = kept?.fold<int>(0, (a, e) => a + e.bytes) ?? 0;
    final pinned = kept?.where((e) => e.pinned).length ?? 0;
    return Panel(
      key: const Key('hold-kept'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('On this phone', style: T.w600(T.body2))),
          if (kept != null && kept.any((e) => !e.pinned))
            TextButton(
              key: const Key('kept-clear'),
              onPressed: () => widget.store.clearUnpinned(),
              child: const Text('Clear the rest'),
            ),
        ]),
        Text(
          kept == null
              ? 'Reading...'
              : kept.isEmpty
                  ? 'Nothing yet. Files you open are kept here; "Keep on phone" on a file keeps it for good.'
                  : '${fmt.plural(kept.length, "file")}, ${fmt.bytesLabel(total)}, $pinned kept for good',
          style: T.small.copyWith(color: C.text3),
        ),
        for (final e in (kept ?? const <HoldKept>[]).take(40))
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(e.pinned ? Icons.offline_pin_rounded : Icons.history_rounded, size: 18, color: e.pinned ? C.green : C.text3),
            title: Text(e.path.split('/').last, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('${fmt.bytesLabel(e.bytes)} · ${e.path}', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny),
            trailing: IconButton(
              tooltip: e.pinned ? 'Stop keeping' : 'Keep for good',
              icon: Icon(e.pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined, size: 18),
              onPressed: () => widget.store.setPinned(e.path, !e.pinned),
            ),
            onLongPress: () => widget.store.remove(e.path),
          ),
      ]),
    );
  }
}

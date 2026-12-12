/// BH26101801: everything the hold file manager reads and writes, behind one typed interface.
///
/// hold's file API is its own row (BH26102001). Until it lands the space is built against [FakeHoldApi]; [HttpHoldApi]
/// speaks the contract below and is the only thing that changes when the live routes are confirmed. Every route is
/// under /api/hold, behind guard, and names paths relative to the tenant root ("sconl/Crate/Media").
///
///   GET  /api/hold/list?path=&limit=&cursor=&sort=&dir=  -> {items:[entry], next:cursor|null}
///   GET  /api/hold/read?path=&start=&length=              -> raw bytes (ranged)
///   GET  /api/hold/recent?limit=                          -> {items:[entry]}
///   GET  /api/hold/search?q=&limit=                       -> {items:[entry]}
///   POST /api/hold/mkdir      {path}
///   POST /api/hold/rename     {path, name}
///   POST /api/hold/move       {path, to}
///   POST /api/hold/copy       {path, to}
///   POST /api/hold/delete     {path}                      (to trash, restorable)
///   POST /api/hold/restore    {path}
///   POST /api/hold/share      {path, ttl_hours}           -> {url, expires}
///   POST /api/hold/upload/begin  {path, size, hash}       -> {id, offset}
///   POST /api/hold/upload/chunk  {id, offset, data(b64)}  -> {offset}
///   POST /api/hold/upload/finish {id}                     -> {entry}
library;

import 'dart:convert';
import 'dart:typed_data';

import '../api/client.dart';
import '../util/fmt.dart' as fmt;

/// One file or folder in hold.
class HoldEntry {
  const HoldEntry({required this.path, required this.name, required this.isFolder, this.size = 0, this.modified, this.mime = '', this.trashed = false, this.source = 'uploads'});
  final String path, name, mime, source;
  final bool isFolder, trashed;
  final int size;
  final DateTime? modified;

  String get parent => path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';
  String get extension {
    final i = name.lastIndexOf('.');
    return i <= 0 ? '' : name.substring(i + 1).toLowerCase();
  }

  /// image, pdf, audio, video, text, office, other (folders are 'folder').
  String get kind {
    if (isFolder) return 'folder';
    final m = mime.toLowerCase();
    final e = extension;
    if (m.startsWith('image/') || const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'heic'}.contains(e)) return 'image';
    if (m == 'application/pdf' || e == 'pdf') return 'pdf';
    if (m.startsWith('audio/') || const {'mp3', 'm4a', 'wav', 'ogg', 'flac', 'opus', 'aac'}.contains(e)) return 'audio';
    if (m.startsWith('video/') || const {'mp4', 'mkv', 'mov', 'webm'}.contains(e)) return 'video';
    if (m.startsWith('text/') || const {'txt', 'md', 'csv', 'json', 'log'}.contains(e)) return 'text';
    if (const {'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'odt', 'ods'}.contains(e)) return 'office';
    return 'other';
  }

  static HoldEntry from(Map<String, dynamic> m) {
    final path = fmt.s(m['path']);
    final name = fmt.s(m['name']).isNotEmpty ? fmt.s(m['name']) : path.split('/').last;
    final ms = fmt.i(m['modified']);
    return HoldEntry(
      path: path,
      name: name,
      isFolder: fmt.b(m['folder']) || fmt.b(m['isFolder']),
      size: fmt.i(m['size']),
      modified: ms > 0 ? DateTime.fromMillisecondsSinceEpoch(ms * (ms < 100000000000 ? 1000 : 1)) : null,
      mime: fmt.s(m['mime']),
      trashed: fmt.b(m['trashed']),
      source: fmt.s(m['source']).isNotEmpty ? fmt.s(m['source']) : (fmt.s(m['provenance']).isNotEmpty ? fmt.s(m['provenance']) : 'uploads'),
    );
  }
}

/// Binary units formatted as GB, MB, KB, B with one decimal place the way Drive does.
String fmtStorageBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const kb = 1024;
  const mb = 1024 * kb;
  const gb = 1024 * mb;
  if (bytes >= gb) {
    return '${(bytes / gb).toStringAsFixed(1)} GB';
  }
  if (bytes >= mb) {
    return '${(bytes / mb).toStringAsFixed(1)} MB';
  }
  if (bytes >= kb) {
    return '${(bytes / kb).toStringAsFixed(1)} KB';
  }
  return '$bytes B';
}

/// One breakdown segment: folder, product or file kind.
class HoldUsageSegment {
  const HoldUsageSegment({
    required this.key,
    required this.label,
    required this.bytes,
    this.files = 0,
    this.path,
  });
  final String key;
  final String label;
  final int bytes;
  final int files;
  final String? path;

  static HoldUsageSegment from(Map<String, dynamic> m) {
    final p = fmt.s(m['path']);
    final src = fmt.s(m['source']);
    final typ = fmt.s(m['type']);
    final lbl = fmt.s(m['label']);
    final key = p.isNotEmpty ? p : (src.isNotEmpty ? src : typ);
    final label = lbl.isNotEmpty ? lbl : (src.isNotEmpty ? src : (typ.isNotEmpty ? typ : (p.contains('/') ? p.split('/').last : p)));
    return HoldUsageSegment(
      key: key,
      label: label.isEmpty ? 'Files' : label,
      bytes: fmt.i(m['bytes']),
      files: fmt.i(m['files']),
      path: p.isNotEmpty ? p : null,
    );
  }
}

/// BI26102801 / BH26102801: tenant storage usage and breakdown.
class HoldUsage {
  const HoldUsage({
    required this.quotaBytes,
    required this.usedBytes,
    this.versionsBytes = 0,
    this.trashBytes = 0,
    this.byFolder = const [],
    this.bySource = const [],
    this.byType = const [],
    this.computedAt,
    this.metered = true,
    this.fileCount = 0,
    this.photos = 0,
    this.videos = 0,
  });
  final int quotaBytes;
  /// BI26121007: false when the figures come from hold's archive index (Backblaze B2, paid by the gigabyte, no quota).
  final bool metered;
  final int fileCount;
  final int photos;
  final int videos;
  final int usedBytes;
  final int versionsBytes;
  final int trashBytes;
  final List<HoldUsageSegment> byFolder;
  final List<HoldUsageSegment> bySource;
  final List<HoldUsageSegment> byType;
  final DateTime? computedAt;

  int get totalUsed => usedBytes + versionsBytes + trashBytes;
  double get fraction => metered && quotaBytes > 0 ? (totalUsed / quotaBytes).clamp(0.0, 1.0) : 0.0;

  static HoldUsage from(Map<String, dynamic> m) {
    final ca = fmt.i(m['computed_at']);
    return HoldUsage(
      quotaBytes: fmt.i(m['quota_bytes']) > 0 ? fmt.i(m['quota_bytes']) : 15 * 1024 * 1024 * 1024,
      usedBytes: fmt.i(m['used_bytes']),
      versionsBytes: fmt.i(m['versions_bytes']),
      trashBytes: fmt.i(m['trash_bytes']),
      byFolder: [for (final x in fmt.lm(m['by_folder'])) HoldUsageSegment.from(x)],
      bySource: [for (final x in fmt.lm(m['by_source'])) HoldUsageSegment.from(x)],
      byType: [for (final x in fmt.lm(m['by_type'])) HoldUsageSegment.from(x)],
      computedAt: ca > 0 ? DateTime.fromMillisecondsSinceEpoch(ca * 1000) : null,
    );
  }
}

/// A space clean-up suggestion: empty trash, old versions, duplicates, untouched.
class HoldSuggestion {
  const HoldSuggestion({
    required this.id,
    required this.kind,
    required this.title,
    required this.description,
    required this.bytes,
    this.count = 0,
    this.filePaths = const [],
  });
  final String id;
  final String kind;
  final String title;
  final String description;
  final int bytes;
  final int count;
  final List<String> filePaths;

  static HoldSuggestion from(Map<String, dynamic> m) => HoldSuggestion(
    id: fmt.s(m['id']).isNotEmpty ? fmt.s(m['id']) : fmt.s(m['kind']),
    kind: fmt.s(m['kind']),
    title: fmt.s(m['title']),
    description: fmt.s(m['description']),
    bytes: fmt.i(m['bytes']),
    count: fmt.i(m['count']),
    filePaths: [for (final s in fmt.l(m['file_paths'])) fmt.s(s)],
  );
}

class HoldPage {
  const HoldPage(this.items, {this.next});
  final List<HoldEntry> items;

  /// Cursor for the next page, null when the list is complete.
  final String? next;
}

enum HoldSort { name, modified, size, type }

class HoldShare {
  const HoldShare(this.url, this.expires);
  final String url;
  final DateTime expires;
}

/// A started upload: its id and how many bytes the server already holds (the resume point).
class HoldUploadSession {
  const HoldUploadSession(this.id, this.offset);
  final String id;
  final int offset;
}

/// A failure the UI shows as a sentence; [retryable] failures go back into the upload queue's backoff.
class HoldException implements Exception {
  HoldException(this.message, {this.retryable = false});
  final String message;
  final bool retryable;
  @override
  String toString() => message;
}

abstract class HoldApi {
  Future<HoldPage> list(String path, {HoldSort sort = HoldSort.name, bool descending = false, String? cursor, int limit = 100});
  Future<List<HoldEntry>> recent({int limit = 50});
  Future<List<HoldEntry>> search(String q, {int limit = 60});
  Future<Uint8List> read(String path, {int start = 0, int? length});
  Future<void> mkdir(String path);
  Future<void> rename(String path, String name);
  Future<void> move(String path, String to);
  Future<void> copy(String path, String to);
  Future<void> delete(String path);
  Future<void> restore(String path);
  Future<HoldShare> share(String path, {int ttlHours = 24});
  Future<HoldUploadSession> beginUpload(String path, int size, String hash);
  Future<int> sendChunk(String id, int offset, Uint8List data);
  Future<HoldEntry> finishUpload(String id);
  Future<HoldUsage> usage({bool refresh = false});
  Future<List<HoldEntry>> largestFiles({String? folder, String? source, String? type, int limit = 20});
  Future<List<HoldSuggestion>> suggestions();
  Future<int> emptyTrash();
}

/// "photo.jpg" taken -> "photo (2).jpg"; never overwrites (BH26101801: conflicts keep both, with a suffix).
String conflictFreeName(String name, Set<String> taken) {
  if (!taken.contains(name)) return name;
  final dot = name.lastIndexOf('.');
  final stem = dot <= 0 ? name : name.substring(0, dot);
  final ext = dot <= 0 ? '' : name.substring(dot);
  for (var n = 2;; n++) {
    final c = '$stem ($n)$ext';
    if (!taken.contains(c)) return c;
  }
}

/// Sorts a loaded list: folders always first, then by [sort].
List<HoldEntry> sortEntries(List<HoldEntry> items, HoldSort sort, {bool descending = false}) {
  int cmp(HoldEntry a, HoldEntry b) {
    final r = switch (sort) {
      HoldSort.name => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      HoldSort.modified => (a.modified ?? DateTime(0)).compareTo(b.modified ?? DateTime(0)),
      HoldSort.size => a.size.compareTo(b.size),
      HoldSort.type => a.extension.compareTo(b.extension) != 0 ? a.extension.compareTo(b.extension) : a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    };
    return descending ? -r : r;
  }

  final out = [...items]..sort((a, b) {
      if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
      return cmp(a, b);
    });
  return out;
}

/// Smart sorting: a suggested name and destination for a file sitting in an `_unsorted` folder, from its date and kind.
/// Nothing moves without acceptance (the caller shows it and the user accepts or edits). The destination follows the
/// hold tree canon: Media/Photos/YYYY/MM, Media/Audio, Media/Video, Documents/YYYY.
class SortSuggestion {
  const SortSuggestion(this.entry, this.name, this.folder);
  final HoldEntry entry;
  final String name, folder;
}

SortSuggestion? suggestSort(HoldEntry e, {String root = 'sconl/Crate'}) {
  if (e.isFolder) return null;
  final d = e.modified;
  final yyyy = d == null ? 'undated' : '${d.year}';
  final mm = d == null ? '' : d.month.toString().padLeft(2, '0');
  final stamp = d == null ? '' : '${d.year}$mm${d.day.toString().padLeft(2, '0')}_';
  final base = RegExp(r'^\d{8}_').hasMatch(e.name) ? e.name : '$stamp${e.name}';
  final clean = base.replaceAll(RegExp(r'\s+'), '_').toLowerCase();
  switch (e.kind) {
    case 'image':
      return SortSuggestion(e, clean, '$root/Media/Photos/$yyyy${mm.isEmpty ? '' : '/$mm'}');
    case 'audio':
      return SortSuggestion(e, clean, '$root/Media/Audio');
    case 'video':
      return SortSuggestion(e, clean, '$root/Media/Video');
    case 'pdf':
    case 'office':
    case 'text':
      return SortSuggestion(e, clean, '$root/Documents/$yyyy');
    default:
      return null;
  }
}

/// BI26121007: the bucket a top archive folder belongs to: "october-cold-002" -> "october-cold",
/// "certificates-20261210" -> "certificates", "photos-2019" stays as it is; call recordings and phone backups are
/// gathered into one bucket each.
String holdBucketOf(String name) {
  final n = name.toLowerCase();
  if (n.startsWith('recording-') || RegExp(r'^\d{8}_\d{4}_recording').hasMatch(n)) return 'recordings';
  if (n.startsWith('phone-')) return 'phone backups';
  final m = RegExp(r'^(.*?)-(\d{1,3}|\d{8})$').firstMatch(name);
  return m == null ? name : m.group(1)!;
}

class HttpHoldApi implements HoldApi {
  HttpHoldApi(this.api);
  final ApiClient api;

  String _q(Map<String, String> p) => p.entries.map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}').join('&');

  Future<Map<String, dynamic>> _post(String route, Map<String, dynamic> body) async {
    try {
      // BI26121235: a file change is never queued for later. hold's archive takes no writes through hub yet, so a
      // queued mkdir only sat in the outbox for ever; offline, the change is refused now and says so.
      return fmt.m(await api.postJson('/api/hold/$route', body, queueIfOffline: false));
    } on ApiException catch (e) {
      throw HoldException(e.message, retryable: e.status == 0 || e.status >= 500);
    } on OfflineException {
      throw HoldException('Offline.', retryable: true);
    }
  }

  Future<Map<String, dynamic>> _get(String route, Map<String, String> p) async {
    try {
      return fmt.m(await api.getJson('/api/hold/$route?${_q(p)}'));
    } on ApiException catch (e) {
      throw HoldException(e.message, retryable: e.status == 0 || e.status >= 500);
    } on OfflineException {
      throw HoldException('Offline.', retryable: true);
    }
  }

  @override
  Future<HoldPage> list(String path, {HoldSort sort = HoldSort.name, bool descending = false, String? cursor, int limit = 100}) async {
    final r = await _get('list', {'path': path, 'limit': '$limit', 'sort': sort.name, 'dir': descending ? 'desc' : 'asc', 'cursor': ?cursor});
    final next = fmt.s(r['next']);
    return HoldPage([for (final m in fmt.lm(r['items'])) HoldEntry.from(m)], next: next.isEmpty ? null : next);
  }

  @override
  Future<List<HoldEntry>> recent({int limit = 50}) async =>
      [for (final m in fmt.lm((await _get('recent', {'limit': '$limit'}))['items'])) HoldEntry.from(m)];

  @override
  Future<List<HoldEntry>> search(String q, {int limit = 60}) async =>
      [for (final m in fmt.lm((await _get('search', {'q': q, 'limit': '$limit'}))['items'])) HoldEntry.from(m)];

  @override
  Future<Uint8List> read(String path, {int start = 0, int? length}) async {
    try {
      final r = await api.getBytes('/api/hold/read?${_q({'path': path, 'start': '$start', 'length': ?(length == null ? null : '$length')})}');
      return Uint8List.fromList(r.bytes);
    } on ApiException catch (e) {
      throw HoldException(e.message, retryable: e.status == 0 || e.status >= 500);
    } on OfflineException {
      throw HoldException('Offline.', retryable: true);
    }
  }

  @override
  Future<void> mkdir(String path) async => _post('mkdir', {'path': path});
  @override
  Future<void> rename(String path, String name) async => _post('rename', {'path': path, 'name': name});
  @override
  Future<void> move(String path, String to) async => _post('move', {'path': path, 'to': to});
  @override
  Future<void> copy(String path, String to) async => _post('copy', {'path': path, 'to': to});
  @override
  Future<void> delete(String path) async => _post('delete', {'path': path});
  @override
  Future<void> restore(String path) async => _post('restore', {'path': path});

  @override
  Future<HoldShare> share(String path, {int ttlHours = 24}) async {
    final r = await _post('share', {'path': path, 'ttl_hours': ttlHours});
    return HoldShare(fmt.s(r['url']), DateTime.fromMillisecondsSinceEpoch(fmt.i(r['expires']) * 1000));
  }

  @override
  Future<HoldUploadSession> beginUpload(String path, int size, String hash) async {
    final r = await _post('upload/begin', {'path': path, 'size': size, 'hash': hash});
    return HoldUploadSession(fmt.s(r['id']), fmt.i(r['offset']));
  }

  @override
  Future<int> sendChunk(String id, int offset, Uint8List data) async =>
      fmt.i((await _post('upload/chunk', {'id': id, 'offset': offset, 'data': base64Encode(data)}))['offset']);

  @override
  Future<HoldEntry> finishUpload(String id) async => HoldEntry.from(fmt.m((await _post('upload/finish', {'id': id}))['entry']));

  @override
  Future<HoldUsage> usage({bool refresh = false}) async {
    try {
      final r = await _get('usage', {if (refresh) 'refresh': 'true'});
      final u = HoldUsage.from(r);
      if (u.usedBytes > 0) return u;
    } on HoldException catch (e) {
      // BI26121106 (Sconl, 11 Dec 2026: the xHold dashboard "is not showing the actual data and usage in b2, I have
      // over 100gb in use"): hub has no /usage route, and an unknown route there answers 501, which counted as
      // retryable and was rethrown, so the dashboard fell back to an empty 15 GB meter and never read the archive.
      // Any failure of /usage now reads the archive; only when that fails too is the first error shown.
      try {
        return await archiveUsage();
      } on HoldException {
        throw e;
      }
    }
    return archiveUsage();
  }

  /// BI26121007: hold has no /usage route on the live hub (404), so the real figures come from the archive index:
  /// the root listing's bytes and file count, the top folders grouped into their buckets (october-cold-001..003 is
  /// one bucket), and the photo and video counts from the media index. B2 has no quota, so nothing is drawn as a share.
  Future<HoldUsage> archiveUsage() async {
    final root = await _get('list', {'path': '', 'limit': '500', 'sort': 'size', 'dir': 'desc'});
    Map<String, dynamic> media = const {};
    try {
      media = fmt.m(await api.getJson('/api/hold/media?kind=all&limit=1', stored: false));
    } on Object {
      media = const {};
    }
    final archive = fmt.m(root['archive']);
    // BI26121106: the folders exactly as they sit in the archive's top level (the restic snapshots in B2), each with
    // its real size and item count, not regrouped into invented buckets.
    final byFolder = [
      for (final x in fmt.lm(root['items']))
        if (x['folder'] == true)
          HoldUsageSegment(key: fmt.s(x['name']), label: fmt.s(x['name']), bytes: fmt.i(x['size']), files: fmt.i(x['items']), path: fmt.s(x['path'])),
    ]..sort((a, b) => b.bytes.compareTo(a.bytes));
    final used = fmt.i(archive['bytes']) > 0 ? fmt.i(archive['bytes']) : byFolder.fold<int>(0, (a, x) => a + x.bytes);
    final built = DateTime.tryParse(fmt.s(root['built']));
    return HoldUsage(
      quotaBytes: 0,
      usedBytes: used,
      byFolder: byFolder,
      // The B2 layout (hold canon, storage architecture v2): bucket sconl-files-active holds the restic archive under
      // hold-active/ and hold's live files under hold-files/.
      bySource: [HoldUsageSegment(key: 'archive', label: 'B2 sconl-files-active / hold-active (archive)', bytes: used, files: fmt.i(archive['files']))],
      computedAt: built,
      metered: false,
      fileCount: fmt.i(archive['files']),
      photos: fmt.i(media['images']),
      videos: fmt.i(media['videos']),
    );
  }

  @override
  Future<List<HoldEntry>> largestFiles({String? folder, String? source, String? type, int limit = 20}) async {
    final p = <String, String>{
      'sort': 'size',
      'dir': 'desc',
      'limit': '$limit',
      if (folder != null && folder.isNotEmpty) 'folder': folder,
      if (source != null && source.isNotEmpty) 'source': source,
      if (type != null && type.isNotEmpty) 'type': type,
    };
    final r = await _get('files', p);
    return [for (final m in fmt.lm(r['items'])) HoldEntry.from(m)];
  }

  @override
  Future<List<HoldSuggestion>> suggestions() async {
    final r = await _get('usage/suggestions', {});
    return [for (final m in fmt.lm(r['suggestions'])) HoldSuggestion.from(m)];
  }

  @override
  Future<int> emptyTrash() async {
    final r = await _post('trash/empty', {});
    return fmt.i(r['freed_bytes']);
  }
}

/// An in-memory hold, for tests and for building the space before BH26102001 lands. [failNextChunks] makes the next n
/// chunk calls throw a retryable error, so resume is tested without a flaky network.
class FakeHoldApi implements HoldApi {
  FakeHoldApi({Map<String, Uint8List>? files, Iterable<String> folders = const ['sconl', 'acexoft']}) {
    for (final f in folders) {
      _folders.add(f);
    }
    files?.forEach((p, b) {
      _files[p] = b;
      _modified[p] = DateTime.now();
    });
  }

  final Map<String, Uint8List> _files = {};
  final Set<String> _folders = {};
  final Map<String, DateTime> _modified = {};
  final Set<String> _trash = {};
  final Map<String, ({String path, int size, BytesBuilder data})> _uploads = {};
  final Map<String, String> _sources = {};
  int versionsBytes = 0;
  int failNextChunks = 0;
  int chunkCalls = 0;
  int _seq = 0;

  void setSource(String path, String source) {
    _sources[path] = source;
  }

  Uint8List? bytesOf(String path) => _files[path];
  bool exists(String path) => _files.containsKey(path) || _folders.contains(path);
  bool isTrashed(String path) => _trash.contains(path);

  String _parent(String p) => p.contains('/') ? p.substring(0, p.lastIndexOf('/')) : '';
  String _name(String p) => p.split('/').last;

  HoldEntry _entry(String path) {
    final isFolder = _folders.contains(path);
    return HoldEntry(
        path: path,
        name: _name(path),
        isFolder: isFolder,
        size: isFolder ? 0 : _files[path]!.length,
        modified: _modified[path],
        trashed: _trash.contains(path),
        source: _sources[path] ?? 'uploads');
  }

  Iterable<String> get _all => [..._folders, ..._files.keys];

  @override
  Future<HoldPage> list(String path, {HoldSort sort = HoldSort.name, bool descending = false, String? cursor, int limit = 100}) async {
    if (path.isNotEmpty && !_folders.contains(path)) throw HoldException('No such folder: $path');
    final all = sortEntries([for (final p in _all) if (_parent(p) == path && !_trash.contains(p)) _entry(p)], sort, descending: descending);
    final start = int.tryParse(cursor ?? '') ?? 0;
    final end = (start + limit).clamp(0, all.length);
    return HoldPage(all.sublist(start, end), next: end < all.length ? '$end' : null);
  }

  @override
  Future<List<HoldEntry>> recent({int limit = 50}) async {
    final files = [for (final p in _files.keys) if (!_trash.contains(p)) _entry(p)]
      ..sort((a, b) => (b.modified ?? DateTime(0)).compareTo(a.modified ?? DateTime(0)));
    return files.take(limit).toList();
  }

  @override
  Future<List<HoldEntry>> search(String q, {int limit = 60}) async {
    final words = q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    return [
      for (final p in _all)
        if (!_trash.contains(p) && words.every(_name(p).toLowerCase().contains)) _entry(p)
    ].take(limit).toList();
  }

  @override
  Future<Uint8List> read(String path, {int start = 0, int? length}) async {
    final b = _files[path];
    if (b == null) throw HoldException('Not found: $path');
    return Uint8List.sublistView(b, start.clamp(0, b.length), (length == null ? b.length : start + length).clamp(0, b.length));
  }

  @override
  Future<void> mkdir(String path) async {
    if (exists(path)) throw HoldException('"${_name(path)}" already exists here.');
    _folders.add(path);
    _modified[path] = DateTime.now();
  }

  @override
  Future<void> rename(String path, String name) => move(path, _parent(path).isEmpty ? name : '${_parent(path)}/$name');

  @override
  Future<void> move(String path, String to) async {
    final dest = _folders.contains(to) ? '$to/${_name(path)}' : to;
    if (!exists(path)) throw HoldException('Not found: $path');
    if (exists(dest)) throw HoldException('"${_name(dest)}" already exists there.');
    if (_files.containsKey(path)) {
      _files[dest] = _files.remove(path)!;
      _modified[dest] = DateTime.now();
      _modified.remove(path);
    } else {
      final moved = [for (final p in _all) if (p == path || p.startsWith('$path/')) p];
      for (final p in moved) {
        final np = dest + p.substring(path.length);
        if (_files.containsKey(p)) {
          _files[np] = _files.remove(p)!;
        } else {
          _folders.remove(p);
          _folders.add(np);
        }
      }
    }
  }

  @override
  Future<void> copy(String path, String to) async {
    final dest = _folders.contains(to) ? '$to/${_name(path)}' : to;
    if (!_files.containsKey(path)) throw HoldException('Only files can be copied here.');
    if (exists(dest)) throw HoldException('"${_name(dest)}" already exists there.');
    _files[dest] = Uint8List.fromList(_files[path]!);
    _modified[dest] = DateTime.now();
  }

  @override
  Future<void> delete(String path) async {
    if (!exists(path)) throw HoldException('Not found: $path');
    _trash.add(path);
  }

  @override
  Future<void> restore(String path) async {
    if (!_trash.remove(path)) throw HoldException('"${_name(path)}" is not in the trash.');
  }

  @override
  Future<HoldShare> share(String path, {int ttlHours = 24}) async {
    if (!exists(path)) throw HoldException('Not found: $path');
    return HoldShare('https://hold.test/s/${path.hashCode.abs()}', DateTime.now().add(Duration(hours: ttlHours)));
  }

  @override
  Future<HoldUploadSession> beginUpload(String path, int size, String hash) async {
    if (!_folders.contains(_parent(path)) && _parent(path).isNotEmpty) throw HoldException('No such folder: ${_parent(path)}');
    // A second begin for the same path and size resumes the first.
    for (final e in _uploads.entries) {
      if (e.value.path == path) return HoldUploadSession(e.key, e.value.data.length);
    }
    final id = 'u${++_seq}';
    _uploads[id] = (path: path, size: size, data: BytesBuilder());
    return HoldUploadSession(id, 0);
  }

  @override
  Future<int> sendChunk(String id, int offset, Uint8List data) async {
    chunkCalls++;
    if (failNextChunks > 0) {
      failNextChunks--;
      throw HoldException('The connection dropped.', retryable: true);
    }
    final u = _uploads[id];
    if (u == null) throw HoldException('Unknown upload.');
    if (offset != u.data.length) return u.data.length; // the server's offset wins; the client resumes from it
    u.data.add(data);
    return u.data.length;
  }

  @override
  Future<HoldEntry> finishUpload(String id) async {
    final u = _uploads.remove(id);
    if (u == null) throw HoldException('Unknown upload.');
    if (u.data.length != u.size) throw HoldException('The upload is incomplete.', retryable: true);
    _files[u.path] = u.data.toBytes();
    _modified[u.path] = DateTime.now();
    return _entry(u.path);
  }

  @override
  Future<HoldUsage> usage({bool refresh = false}) async {
    final nonTrashed = [for (final p in _files.keys) if (!_trash.contains(p)) p];
    final used = nonTrashed.fold<int>(0, (acc, p) => acc + _files[p]!.length);
    final trash = [for (final p in _files.keys) if (_trash.contains(p)) p].fold<int>(0, (acc, p) => acc + _files[p]!.length);

    // Group by folder
    final folderMap = <String, ({String label, int bytes, int files})>{};
    for (final p in nonTrashed) {
      final size = _files[p]!.length;
      final seg = _classifyFolder(p);
      final cur = folderMap[seg.path] ?? (label: seg.label, bytes: 0, files: 0);
      folderMap[seg.path] = (label: cur.label, bytes: cur.bytes + size, files: cur.files + 1);
    }
    final byFolder = [
      for (final e in folderMap.entries)
        HoldUsageSegment(key: e.key, label: e.value.label, bytes: e.value.bytes, files: e.value.files, path: e.key)
    ]..sort((a, b) => b.bytes.compareTo(a.bytes));

    // Group by source
    final sourceMap = <String, ({int bytes, int files})>{};
    for (final p in nonTrashed) {
      final size = _files[p]!.length;
      final src = _sources[p] ?? 'uploads';
      final cur = sourceMap[src] ?? (bytes: 0, files: 0);
      sourceMap[src] = (bytes: cur.bytes + size, files: cur.files + 1);
    }
    final bySource = [
      for (final e in sourceMap.entries)
        HoldUsageSegment(key: e.key, label: e.key, bytes: e.value.bytes, files: e.value.files)
    ]..sort((a, b) => b.bytes.compareTo(a.bytes));

    // Group by type
    final typeMap = <String, ({int bytes, int files})>{};
    for (final p in nonTrashed) {
      final size = _files[p]!.length;
      final k = _entry(p).kind;
      final cur = typeMap[k] ?? (bytes: 0, files: 0);
      typeMap[k] = (bytes: cur.bytes + size, files: cur.files + 1);
    }
    final byType = [
      for (final e in typeMap.entries)
        HoldUsageSegment(key: e.key, label: e.key, bytes: e.value.bytes, files: e.value.files)
    ]..sort((a, b) => b.bytes.compareTo(a.bytes));

    return HoldUsage(
      quotaBytes: 15 * 1024 * 1024 * 1024,
      usedBytes: used,
      versionsBytes: versionsBytes,
      trashBytes: trash,
      byFolder: byFolder,
      bySource: bySource,
      byType: byType,
      computedAt: DateTime.now(),
    );
  }

  ({String path, String label}) _classifyFolder(String p) {
    final lower = p.toLowerCase();
    if (lower.contains('audio-recordings')) return (path: 'audio-recordings', label: 'Recordings');
    if (lower.contains('voice-notes')) return (path: 'voice-notes', label: 'Voice notes');
    if (lower.contains('learning-audio') || lower.contains('study-audio')) return (path: 'learning-audio', label: 'Study audio');
    if (lower.contains('photos')) return (path: 'Media/Photos', label: 'Photos');
    if (lower.contains('documents')) return (path: 'Documents', label: 'Documents');
    final parts = p.split('/');
    if (parts.length <= 2) return (path: '', label: 'Loose files');
    return (path: parts[1], label: parts[1]);
  }

  @override
  Future<List<HoldEntry>> largestFiles({String? folder, String? source, String? type, int limit = 20}) async {
    final matched = <HoldEntry>[];
    for (final p in _files.keys) {
      if (_trash.contains(p)) continue;
      if (folder != null && folder.isNotEmpty) {
        final f = _classifyFolder(p);
        if (!p.contains(folder) && f.path != folder) continue;
      }
      if (source != null && source.isNotEmpty) {
        if ((_sources[p] ?? 'uploads') != source) continue;
      }
      if (type != null && type.isNotEmpty) {
        if (_entry(p).kind != type) continue;
      }
      matched.add(_entry(p));
    }
    matched.sort((a, b) => b.size.compareTo(a.size));
    return matched.take(limit).toList();
  }

  @override
  Future<List<HoldSuggestion>> suggestions() async {
    final list = <HoldSuggestion>[];
    final trashFiles = [for (final p in _files.keys) if (_trash.contains(p)) p];
    if (trashFiles.isNotEmpty) {
      final bytes = trashFiles.fold<int>(0, (acc, p) => acc + _files[p]!.length);
      list.add(HoldSuggestion(
        id: 'trash',
        kind: 'trash',
        title: 'Empty trash',
        description: 'Remove ${trashFiles.length} files currently in trash',
        bytes: bytes,
        count: trashFiles.length,
        filePaths: trashFiles,
      ));
    }
    if (versionsBytes > 0) {
      list.add(HoldSuggestion(
        id: 'versions',
        kind: 'versions',
        title: 'Clean old versions',
        description: 'Past the 30-day version retention rule',
        bytes: versionsBytes,
        count: 5,
      ));
    }
    return list;
  }

  @override
  Future<int> emptyTrash() async {
    final trashFiles = [for (final p in _files.keys) if (_trash.contains(p)) p];
    final freed = trashFiles.fold<int>(0, (acc, p) => acc + _files[p]!.length);
    for (final p in trashFiles) {
      _files.remove(p);
      _trash.remove(p);
      _modified.remove(p);
    }
    return freed;
  }
}

import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../api/client.dart';
import '../services/platform.dart';
import '../util/fmt.dart' as fmt;

/// xHold Gallery (5 Dec 2026, Sconl: "a dedicated view just for media, like photos, videos, a sort of gallery ... a
/// tile mosaic like google photos, no compromise on an elegant user experience").
///
/// hold answers `/api/hold/media` (through hub) with every photo and video in the archive, newest first, one entry per
/// photo, each with its thumbnail state and, once the trusted machine has measured it, its width, height and length.
/// Thumbnails come from `/api/hold/thumb`. The full file is opened the way any archive file is (`/api/hold/open`, the
/// archive machine decrypts it) and then read or streamed from `/api/hold/file`, which answers byte ranges.
class HoldMediaItem {
  const HoldMediaItem({
    required this.path,
    required this.name,
    required this.kind,
    this.size = 0,
    this.modified,
    this.thumb = 'pending',
    this.width = 0,
    this.height = 0,
    this.duration = Duration.zero,
    this.tags = const [],
  });

  final String path, name, kind, thumb;

  /// BI26121222: what the photo analysis (xsweep, BI26121228) says is in it, when hold serves it.
  final List<String> tags;
  final int size, width, height;
  final DateTime? modified;
  final Duration duration;

  bool get isVideo => kind == 'video';
  bool get isAudio => kind == 'audio';

  /// Played in the video player (which plays sound files too).
  bool get playable => isVideo || isAudio;
  bool get hasThumb => thumb == 'ready';

  /// Width over height, from the measured original; a square until it is known.
  double get aspect {
    if (width <= 0 || height <= 0) return 1;
    return (width / height).clamp(0.4, 3.0);
  }

  String get mime {
    final e = name.contains('.') ? name.substring(name.lastIndexOf('.') + 1).toLowerCase() : '';
    return switch (e) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'gif' => 'image/gif',
      'webp' => 'image/webp',
      'heic' || 'heif' => 'image/heic',
      'mp4' || 'm4v' => 'video/mp4',
      'mov' => 'video/quicktime',
      'webm' => 'video/webm',
      '3gp' => 'video/3gpp',
      'mkv' => 'video/x-matroska',
      'mp3' => 'audio/mpeg',
      'm4a' || 'aac' => 'audio/mp4',
      'ogg' || 'opus' => 'audio/ogg',
      'wav' => 'audio/wav',
      'flac' => 'audio/flac',
      'pdf' => 'application/pdf',
      'txt' || 'md' || 'csv' || 'log' => 'text/plain',
      'doc' => 'application/msword',
      'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'xlsx' => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'pptx' => 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      _ => isVideo ? 'video/mp4' : (kind == 'image' ? 'image/jpeg' : 'application/octet-stream'),
    };
  }

  static HoldMediaItem from(Map<String, dynamic> m) {
    final dur = (m['duration'] is num) ? (m['duration'] as num).toDouble() : double.tryParse(fmt.s(m['duration'])) ?? 0;
    return HoldMediaItem(
      path: fmt.s(m['path']),
      name: fmt.s(m['name']).isNotEmpty ? fmt.s(m['name']) : fmt.s(m['path']).split('/').last,
      kind: const {'video', 'audio', 'file'}.contains(fmt.s(m['kind'])) ? fmt.s(m['kind']) : 'image',
      size: fmt.i(m['size']),
      modified: DateTime.tryParse(fmt.s(m['modified'])),
      thumb: fmt.s(m['thumb']).isEmpty ? 'pending' : fmt.s(m['thumb']),
      width: fmt.i(m['w']),
      height: fmt.i(m['h']),
      duration: Duration(milliseconds: (dur * 1000).round()),
      tags: [
        for (final t in (m['tags'] is List ? (m['tags'] as List).map((x) => '$x') : fmt.s(m['tags']).split(',')))
          if (t.trim().isNotEmpty) t.trim().toLowerCase(),
      ],
    );
  }
}

/// BI26121222 (Sconl, 12 Dec 2026: "I have some of them as frames, have the frames placed in their own dedicated view,
/// they seem to clutter my photos"). A frame: a still pulled from a video, a photo frame overlay or a screen grab sequence:
/// anything under a folder named like frames, named frame_0012 or similar, or tagged frame by the analysis.
bool isGalleryFrame(HoldMediaItem i) {
  if (i.isVideo || i.isAudio) return false;
  if (i.tags.contains('frame')) return true;
  final p = i.path.toLowerCase();
  if (RegExp(r'(^|/)(frames?|video[-_ ]?frames|stills|keyframes)(/|$)').hasMatch(p)) return true;
  final n = i.name.toLowerCase();
  return RegExp(r'^(frame|frm|keyframe|still)[-_ ]?\d{2,}').hasMatch(n) || RegExp(r'[-_]f\d{4,}\.(jpe?g|png|webp)$').hasMatch(n);
}

/// BI26121222: the gallery's filter, applied on the phone to what has loaded.
class GalleryFilter {
  const GalleryFilter({this.frames = false, this.year, this.folder, this.orientation, this.tag, this.query = ''});

  /// True for the Frames view (frames only); false everywhere else (frames left out).
  final bool frames;
  final int? year;
  final String? folder;

  /// 'portrait', 'landscape' or 'square'.
  final String? orientation;
  final String? tag;
  final String query;

  bool get narrowed => year != null || folder != null || orientation != null || tag != null || query.isNotEmpty;

  GalleryFilter copy({bool? frames, int? year, String? folder, String? orientation, String? tag, String? query, bool clear = false}) =>
      clear
          ? GalleryFilter(frames: frames ?? this.frames)
          : GalleryFilter(
              frames: frames ?? this.frames,
              year: year ?? this.year,
              folder: folder ?? this.folder,
              orientation: orientation ?? this.orientation,
              tag: tag ?? this.tag,
              query: query ?? this.query,
            );

  static String topFolder(HoldMediaItem i) {
    final parts = i.path.split('/').where((x) => x.isNotEmpty).toList();
    return parts.length > 1 ? parts.first : '';
  }

  static String orientationOf(HoldMediaItem i) {
    if (i.width <= 0 || i.height <= 0) return '';
    final r = i.width / i.height;
    return r > 1.1 ? 'landscape' : (r < 0.9 ? 'portrait' : 'square');
  }

  bool keeps(HoldMediaItem i) {
    if (isGalleryFrame(i) != frames) return false;
    if (year != null && i.modified?.year != year) return false;
    if (folder != null && topFolder(i) != folder) return false;
    if (orientation != null && orientationOf(i) != orientation) return false;
    if (tag != null && !i.tags.contains(tag)) return false;
    if (query.isNotEmpty) {
      final q = query.toLowerCase();
      if (!i.path.toLowerCase().contains(q) && !i.tags.any((t) => t.contains(q))) return false;
    }
    return true;
  }

  List<HoldMediaItem> apply(List<HoldMediaItem> items) => [for (final i in items) if (keeps(i)) i];
}

/// One page of the gallery and where the next starts.
class HoldMediaPage {
  const HoldMediaPage(this.items, this.next, {this.total = 0, this.images = 0, this.videos = 0});
  final List<HoldMediaItem> items;
  final String? next;
  final int total, images, videos;

  static HoldMediaPage from(dynamic body) {
    final m = fmt.m(body);
    return HoldMediaPage(
      [for (final i in fmt.lm(m['items'])) HoldMediaItem.from(fmt.m(i))],
      fmt.s(m['next']).isEmpty ? null : fmt.s(m['next']),
      total: fmt.i(m['total']),
      images: fmt.i(m['images']),
      videos: fmt.i(m['videos']),
    );
  }
}

/// The months a gallery is grouped by, newest first; items without a date go last under "Undated".
/// 5 Dec 2026 (Sconl: "granular, like to show by date and actual day instead of just month"): one group per day,
/// "Today", "Yesterday", then "Friday 5 December" (with the year when it is not this year).
List<({String label, List<HoldMediaItem> items})> groupByDay(List<HoldMediaItem> items, {DateTime? now}) {
  const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final out = <({String label, List<HoldMediaItem> items})>[];
  final undated = <HoldMediaItem>[];
  String? current;
  for (final i in items) {
    final m = i.modified?.toLocal();
    if (m == null) {
      undated.add(i);
      continue;
    }
    final d = DateTime(m.year, m.month, m.day);
    final diff = today.difference(d).inDays;
    final label = diff == 0
        ? 'Today'
        : diff == 1
            ? 'Yesterday'
            : '${days[d.weekday - 1]} ${d.day} ${months[d.month - 1]}${d.year == n.year ? '' : ' ${d.year}'}';
    if (label != current) {
      out.add((label: label, items: <HoldMediaItem>[]));
      current = label;
    }
    out.last.items.add(i);
  }
  if (undated.isNotEmpty) out.add((label: 'Undated', items: undated));
  return out;
}

List<({String label, List<HoldMediaItem> items})> groupByMonth(List<HoldMediaItem> items, {DateTime? now}) {
  const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  final year = (now ?? DateTime.now()).year;
  final out = <({String label, List<HoldMediaItem> items})>[];
  final undated = <HoldMediaItem>[];
  String? current;
  for (final i in items) {
    final d = i.modified;
    if (d == null) {
      undated.add(i);
      continue;
    }
    final label = d.year == year ? months[d.month - 1] : '${months[d.month - 1]} ${d.year}';
    if (label != current) {
      out.add((label: label, items: <HoldMediaItem>[]));
      current = label;
    }
    out.last.items.add(i);
  }
  if (undated.isNotEmpty) out.add((label: 'Undated', items: undated));
  return out;
}

/// Lays [aspects] into rows [width] wide whose height is near [target], the way Google Photos does: each row fills the
/// width exactly, and the last row keeps the target height instead of being stretched.
List<List<({int index, double w, double h})>> justifiedRows(List<double> aspects, double width, {double target = 150, double gap = 3}) {
  final rows = <List<({int index, double w, double h})>>[];
  var start = 0;
  while (start < aspects.length) {
    var sum = 0.0;
    var end = start;
    while (end < aspects.length) {
      sum += aspects[end];
      end++;
      final h = (width - gap * (end - start - 1)) / sum;
      if (h <= target) break;
    }
    final n = end - start;
    var h = (width - gap * (n - 1)) / sum;
    final last = end >= aspects.length;
    if (last && h > target * 1.25) h = target;
    rows.add([for (var i = start; i < end; i++) (index: i, w: aspects[i] * h, h: h)]);
    start = end;
  }
  return rows;
}

class HoldMediaApi {
  HoldMediaApi(this.api, {this.pollEvery = const Duration(seconds: 3), this.waitFor = const Duration(seconds: 120)});
  final ApiClient api;
  final Duration pollEvery, waitFor;

  Future<HoldMediaPage> page({String kind = 'all', String? cursor, int limit = 240}) async {
    final q = 'kind=$kind&limit=$limit${cursor == null ? '' : '&cursor=${Uri.encodeQueryComponent(cursor)}'}';
    return HoldMediaPage.from(await api.getJson('/api/hold/media?$q', stored: cursor == null));
  }

  String thumbUrl(String path) => api.uriFor('/api/hold/thumb?path=${Uri.encodeQueryComponent(path)}').toString();
  String fileUrl(String path) => api.uriFor('/api/hold/file?path=${Uri.encodeQueryComponent(path)}').toString();
  Map<String, String> get headers => api.authHeaders;

  /// Asks the archive machine to open [path] and waits until it is ready ([onWait] hears each poll). Throws an
  /// [ApiException] with a message for the person when it cannot.
  Future<void> ensureOpen(String path, {void Function(String status)? onWait}) async {
    final q = '/api/hold/open?path=${Uri.encodeQueryComponent(path)}';
    var st = fmt.s(fmt.m(await api.getJson(q, stored: false))['status']);
    if (st == 'ready') return;
    st = fmt.s(fmt.m(await api.postJson(q, const {}))['status']);
    final until = DateTime.now().add(waitFor);
    while (st != 'ready') {
      if (st == 'sealed') throw ApiException(409, 'This file is in the sealed tier and cannot be opened on the phone.');
      if (DateTime.now().isAfter(until)) {
        throw ApiException(409, 'The archive machine has not opened this yet (it may be off). Try again in a minute.');
      }
      onWait?.call(st);
      await Future<void>.delayed(pollEvery);
      st = fmt.s(fmt.m(await api.getJson(q, stored: false))['status']);
    }
  }

  /// Downloads [item] to a private file, reporting progress from 0 to 1, and returns it.
  Future<File> download(HoldMediaItem item, {void Function(double)? onProgress}) async {
    await ensureOpen(item.path);
    final dir = Directory('${(await getTemporaryDirectory()).path}/hold-downloads');
    if (!await dir.exists()) await dir.create(recursive: true);
    final out = File('${dir.path}/${item.name.replaceAll(RegExp(r'[/\\]'), '_')}');
    final client = http.Client();
    try {
      final res = await client.send(http.Request('GET', Uri.parse(fileUrl(item.path)))..headers.addAll(headers));
      if (res.statusCode != 200) throw ApiException(res.statusCode, 'hold could not send that file (${res.statusCode}).');
      final total = res.contentLength ?? item.size;
      final sink = out.openWrite();
      var got = 0;
      await for (final chunk in res.stream) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) onProgress?.call((got / total).clamp(0, 1));
      }
      await sink.close();
      return out;
    } finally {
      client.close();
    }
  }

  /// Downloads [item] into the phone's own Pictures or Movies folder. Returns where it went, or null when the phone
  /// cannot keep it there (the file is then handed to whatever app opens it).
  Future<String?> saveToPhone(HoldMediaItem item, {void Function(double)? onProgress}) async {
    final f = await download(item, onProgress: onProgress);
    final where = await PlatformBridge.instance.saveToPhone(f.path, item.name, item.mime);
    if (where == null) {
      // Kept for the app that opens it.
      await PlatformBridge.instance.openFile(f.path, mime: item.mime);
      return null;
    }
    try {
      await f.delete();
    } catch (_) {}
    return where;
  }
}

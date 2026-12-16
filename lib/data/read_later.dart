/// BI26102007 (split from BI26100403, Sconl's tip adopted 4 Oct 2026): Read later, the app half.
///
/// One list of things saved for the evening (a course module, a slate doc, a deck draft or board, a web page), kept by
/// hub at `/api/read-later` (BI26102006) so the phone and the web console read the same list. A save made offline goes
/// through the outbox and shows in the list at once, marked as waiting to sync; hub treats the same source and ref
/// again as the item already saved, so a retried save never makes a duplicate.
///
/// The pure functions here (parsing, the local patches the screen shows before the server answers) are tested.
library;

import '../util/fmt.dart' as fmt;

/// What a saved item points at. Hub accepts exactly these.
const readLaterSources = ['module', 'slate', 'deck', 'web'];

/// The snapshot key and path the list lives under.
const readLaterKind = 'readlater';
const readLaterId = 'list';
const readLaterPath = '/api/read-later';

class ReadLaterItem {
  const ReadLaterItem({
    required this.id,
    required this.source,
    required this.ref,
    required this.title,
    this.place = '',
    this.savedAt = '',
    this.readAt,
    this.queued = false,
  });

  final String id, source, ref, title, place, savedAt;
  final String? readAt;

  /// Saved on this phone while offline; not on the server yet.
  final bool queued;

  bool get read => readAt != null && readAt!.isNotEmpty;

  /// A module ref is `course/file`.
  String get course => source == 'module' && ref.contains('/') ? ref.substring(0, ref.indexOf('/')) : '';
  String get file => source == 'module' && ref.contains('/') ? ref.substring(ref.indexOf('/') + 1) : ref;

  /// A deck ref is `draft:<id>` or `board:<id>`; a bare id is a draft.
  String get deckKind => source == 'deck' && ref.startsWith('board:') ? 'board' : 'draft';
  String get deckId => source == 'deck' && ref.contains(':') ? ref.substring(ref.indexOf(':') + 1) : ref;

  static ReadLaterItem from(Map<String, dynamic> m) {
    final readAt = fmt.s(m['readAt']);
    return ReadLaterItem(
      id: fmt.s(m['id']),
      source: fmt.s(m['source']),
      ref: fmt.s(m['ref']),
      title: fmt.s(m['title']).isEmpty ? fmt.s(m['ref']) : fmt.s(m['title']),
      place: fmt.s(m['place']),
      savedAt: fmt.s(m['savedAt']),
      readAt: readAt.isEmpty ? null : readAt,
      queued: m['queued'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'source': source,
        'ref': ref,
        'title': title,
        'place': place,
        'savedAt': savedAt,
        'readAt': readAt,
        'read': read,
        if (queued) 'queued': true,
      };
}

/// The key hub dedupes on, so the phone can tell whether something is already saved. A web address is compared with
/// its host lowercased and its fragment dropped, the way hub normalises it.
String readLaterKey(String source, String ref) {
  if (source == 'web') {
    final u = Uri.tryParse(ref.trim());
    if (u != null && u.hasScheme) {
      final n = u.removeFragment().replace(host: u.host.toLowerCase(), path: u.path.isEmpty ? '/' : u.path);
      return 'web:$n';
    }
  }
  return '$source:${ref.trim()}';
}

/// Unread first, newest saved first; then read ones, most recently read first. The same order hub uses.
List<ReadLaterItem> readLaterItems(dynamic data) {
  final items = [for (final m in fmt.lm(fmt.m(data)['items'])) ReadLaterItem.from(m)]..removeWhere((i) => i.ref.isEmpty);
  items.sort((a, b) {
    if (a.read != b.read) return a.read ? 1 : -1;
    if (a.read) return (b.readAt ?? '').compareTo(a.readAt ?? '');
    return b.savedAt.compareTo(a.savedAt);
  });
  return items;
}

int readLaterUnread(dynamic data) => readLaterItems(data).where((i) => !i.read).length;

/// The saved item for this source and ref, if any.
ReadLaterItem? readLaterFind(dynamic data, String source, String ref) {
  final k = readLaterKey(source, ref);
  for (final i in readLaterItems(data)) {
    if (readLaterKey(i.source, i.ref) == k) return i;
  }
  return null;
}

Map<String, dynamic> _withItems(dynamic current, List<ReadLaterItem> items) {
  final unread = items.where((i) => !i.read).length;
  return {
    ...fmt.m(current),
    'ok': true,
    'items': [for (final i in items) i.toJson()],
    'counts': {'unread': unread, 'total': items.length},
  };
}

/// Show a save at once, before the server answers. Saving something already in the list changes nothing (hub does
/// the same), except that a read item saved again comes back as unread here, as a nudge that it was wanted again.
dynamic readLaterAddLocal(dynamic current, {required String source, required String ref, required String title, String place = '', DateTime? now}) {
  final items = readLaterItems(current);
  final k = readLaterKey(source, ref);
  if (items.any((i) => readLaterKey(i.source, i.ref) == k)) return _withItems(current, items);
  final at = (now ?? DateTime.now()).toUtc().toIso8601String();
  items.insert(0, ReadLaterItem(id: 'queued-$k', source: source, ref: ref, title: title.isEmpty ? ref : title, place: place, savedAt: at, queued: true));
  return _withItems(current, items);
}

/// Show an item read (or unread again) at once.
dynamic readLaterMarkLocal(dynamic current, {required String id, required bool read, DateTime? now}) {
  final at = (now ?? DateTime.now()).toUtc().toIso8601String();
  final items = [
    for (final i in readLaterItems(current))
      if (i.id == id)
        ReadLaterItem(id: i.id, source: i.source, ref: i.ref, title: i.title, place: i.place, savedAt: i.savedAt, readAt: read ? (i.readAt ?? at) : null, queued: i.queued)
      else
        i,
  ];
  return _withItems(current, items);
}

/// BI26102009: the evening nudge. The next time at [minuteOfDay] (today if it is still ahead, else tomorrow), naming
/// the newest unread item and how many more wait. Null when nothing unread is saved.
({DateTime at, String title, String body})? readLaterNudge(dynamic data, DateTime now, int minuteOfDay) {
  final unread = readLaterItems(data).where((i) => !i.read).toList();
  if (unread.isEmpty) return null;
  var at = DateTime(now.year, now.month, now.day, minuteOfDay ~/ 60, minuteOfDay % 60);
  if (!at.isAfter(now)) at = DateTime(now.year, now.month, now.day + 1, minuteOfDay ~/ 60, minuteOfDay % 60);
  final more = unread.length - 1;
  final title = unread.length == 1 ? '1 thing saved to read' : '${unread.length} things saved to read';
  final body = more == 0 ? unread.first.title : '${unread.first.title}, and $more more';
  return (at: at, title: title, body: body);
}

/// BI26102008: where a saved item's text is kept on the phone, so it opens with no signal. The same snapshot keys the
/// readers use, so the reader finds the copy. A web page has none: it opens in the browser.
({String kind, String id, String path})? readLaterCacheTarget(String source, String ref) {
  switch (source) {
    case 'module':
      final i = ref.indexOf('/');
      if (i <= 0) return null;
      final course = ref.substring(0, i), file = ref.substring(i + 1);
      return (kind: 'lesson', id: ref, path: '/api/learning/lesson?course=${Uri.encodeComponent(course)}&file=${Uri.encodeComponent(file)}');
    case 'slate':
      return (kind: 'slatedoc', id: ref, path: '/api/slate/docs/${Uri.encodeComponent(ref)}');
    case 'deck':
      final board = ref.startsWith('board:');
      final id = ref.contains(':') ? ref.substring(ref.indexOf(':') + 1) : ref;
      return board
          ? (kind: 'deckboard', id: id, path: '/api/deck/board/${Uri.encodeComponent(id)}/items')
          : (kind: 'deckdraft', id: id, path: '/api/deck/drafts/${Uri.encodeComponent(id)}');
  }
  return null;
}

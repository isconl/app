/// BI26122541 (Sconl, 25 Dec 2026): deck in the app as a proper deck app, "with all documents from my tenant loading".
///
/// One list of every document in the tenant (hub's `/api/deck/app/library`), kept on the phone, with the filters the
/// Documents page works on. Sharing is read as deck states it; nothing here changes who can open a document.
library;

import '../util/fmt.dart' as fmt;

class DeckDoc {
  const DeckDoc({
    required this.id,
    required this.title,
    this.space = '',
    this.folder = '',
    this.version = '',
    this.rev = 0,
    this.sent = 'draft',
    this.visibility = 'private',
    this.link = '',
    this.webUrl = '',
    this.archived = false,
    this.password = false,
    this.kind = '',
    this.sourceKind = 'mdoc',
    this.updated,
  });

  factory DeckDoc.from(dynamic json) {
    final m = fmt.m(json);
    return DeckDoc(
      id: fmt.s(m['id']),
      title: fmt.s(m['title']).isEmpty ? 'Untitled' : fmt.s(m['title']),
      space: fmt.s(m['space']),
      folder: fmt.s(m['folder']),
      version: fmt.s(m['version']),
      rev: fmt.i(m['rev']),
      sent: fmt.s(m['sent']).isEmpty ? 'draft' : fmt.s(m['sent']),
      visibility: fmt.s(m['visibility']).isEmpty ? 'private' : fmt.s(m['visibility']),
      link: fmt.s(m['link']),
      webUrl: fmt.s(m['webUrl']),
      archived: m['archived'] == true,
      password: m['password'] == true,
      kind: fmt.s(m['kind']),
      sourceKind: fmt.s(m['sourceKind']),
      updated: fmt.parseDate(m['updated']),
    );
  }

  final String id, title, space, folder, version, sent, visibility, link, webUrl, kind, sourceKind;
  final int rev;
  final bool archived, password;
  final DateTime? updated;

  bool get private => visibility == 'private';

  /// Where it sits: "wabba · Offer sheets".
  String get place => [space, folder].where((e) => e.isNotEmpty).join(' · ');

  /// Who can open it, in words.
  String get whoCanOpen => switch (visibility) {
        'private' => 'Only you can open it',
        'public' => 'Public: anyone can find and open it',
        _ => password ? 'Anyone with the link and the password' : 'Anyone with the link',
      };

  String get status => archived ? 'Archived' : (sentLabels[sent] ?? 'Draft');
}

const sentLabels = {'draft': 'Draft', 'pending_send': 'Waiting to send', 'sent': 'Sent'};

class DeckLibrary {
  const DeckLibrary(this.docs, this.total);
  final List<DeckDoc> docs;

  /// How many deck says there are: the list on screen is complete only when it is this long.
  final int total;

  static DeckLibrary parse(dynamic json) {
    final m = fmt.m(json);
    final docs = [for (final d in fmt.lm(m['documents'])) if (fmt.s(d['id']).isNotEmpty) DeckDoc.from(d)];
    return DeckLibrary(docs, m['total'] is num ? (m['total'] as num).toInt() : docs.length);
  }

  DeckDoc? byId(String id) => docs.where((d) => d.id == id).firstOrNull;

  Map<String, int> _count(String Function(DeckDoc) of) {
    final out = <String, int>{};
    for (final d in docs) {
      final k = of(d);
      if (k.isNotEmpty) out[k] = (out[k] ?? 0) + 1;
    }
    return Map.fromEntries(out.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
  }

  Map<String, int> get spaces => _count((d) => d.space);
  Map<String, int> get folders => _count((d) => d.folder);
}

/// What the Documents page is showing. An empty value means "all of them".
class DeckFilter {
  const DeckFilter({this.space = '', this.folder = '', this.status = '', this.sharing = '', this.byTitle = false});
  final String space, folder, status, sharing;
  final bool byTitle;

  bool get none => space.isEmpty && folder.isEmpty && status.isEmpty && sharing.isEmpty;

  /// Archived documents live in deck's own second list.
  bool get archived => status == 'archived';

  DeckFilter copyWith({String? space, String? folder, String? status, String? sharing, bool? byTitle}) => DeckFilter(
        space: space ?? this.space,
        folder: folder ?? this.folder,
        status: status ?? this.status,
        sharing: sharing ?? this.sharing,
        byTitle: byTitle ?? this.byTitle,
      );

  List<DeckDoc> apply(List<DeckDoc> all) {
    final out = [
      for (final d in all)
        if ((space.isEmpty || d.space == space) &&
            (folder.isEmpty || d.folder == folder) &&
            (archived ? d.archived : !d.archived && (status.isEmpty || d.sent == status)) &&
            (sharing.isEmpty || (sharing == 'private') == d.private))
          d,
    ];
    if (byTitle) out.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return out;
  }
}

/// The documents opened last on this phone, newest first; Home continues from here.
const deckRecentKey = 'deck.recent.v1';

List<String> deckRecentWith(List<String> before, String id, {int keep = 12}) => [id, ...before.where((x) => x != id)].take(keep).toList();

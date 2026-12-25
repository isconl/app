/// BI26121220 (Sconl, 12 Dec 2026, on his second phone): "the data from my other isconl phone seems not to have been
/// pulled here ... have this sync more functional and state aware".
///
/// One plain picture of where every space stands on this phone: when it last came from the server, whether that pull
/// failed, and how many spaces are current. The Sync tile and the sync sheet read it, so a phone that is behind says
/// which spaces are behind instead of a single "Synced 3 min ago".
library;

/// How one space stands. [never] means this phone has no copy from the server yet. [unserved] means the server has
/// no engine for it yet (BI26121392): not behind, not an error, shown once at the foot of the list.
enum SpaceSync { fresh, stale, failed, never, unserved }

class SpaceSyncState {
  const SpaceSyncState({required this.key, required this.label, required this.state, this.at, this.error});
  final String key, label;
  final SpaceSync state;
  final DateTime? at;
  final String? error;
}

class SyncPicture {
  const SyncPicture(this.spaces, {this.pending = 0});
  final List<SpaceSyncState> spaces;
  final int pending;

  /// Spaces the server serves; an [SpaceSync.unserved] one is not counted, so it can never read as behind.
  int get total => spaces.where((s) => s.state != SpaceSync.unserved).length;
  int get fresh => spaces.where((s) => s.state == SpaceSync.fresh).length;
  List<SpaceSyncState> get behind => [
    for (final s in spaces)
      if (s.state != SpaceSync.fresh && s.state != SpaceSync.unserved) s,
  ];
  List<SpaceSyncState> get unserved => [
    for (final s in spaces)
      if (s.state == SpaceSync.unserved) s,
  ];
  bool get allFresh => total > 0 && fresh == total;

  /// "28 of 28 spaces current", or "25 of 28 current · 3 behind".
  String get line {
    if (total == 0) return 'no spaces yet';
    if (allFresh) return '$total of $total spaces current';
    return '$fresh of $total current · ${total - fresh} behind';
  }
}

/// A space pulled within [freshFor] is current. Pure, so it is tested without a server.
SyncPicture syncPicture(
  Iterable<({String key, DateTime? at, String? error, bool notServed})> snaps, {
  required DateTime now,
  int pending = 0,
  Duration freshFor = const Duration(minutes: 15),
  String Function(String key)? labelOf,
}) {
  final out = <SpaceSyncState>[];
  for (final s in snaps) {
    final err = (s.error ?? '').trim();
    final SpaceSync st;
    if (s.notServed) {
      st = SpaceSync.unserved;
    } else if (s.at == null) {
      st = err.isNotEmpty ? SpaceSync.failed : SpaceSync.never;
    } else if (err.isNotEmpty && err != 'offline') {
      st = SpaceSync.failed;
    } else if (now.difference(s.at!) <= freshFor) {
      st = SpaceSync.fresh;
    } else {
      st = SpaceSync.stale;
    }
    out.add(
      SpaceSyncState(
        key: s.key,
        label: labelOf?.call(s.key) ?? spaceSyncLabel(s.key),
        state: st,
        at: s.at,
        error: err.isEmpty ? null : err,
      ),
    );
  }
  // Behind first, so the sheet leads with what needs attention.
  int rank(SpaceSync s) => switch (s) {
    SpaceSync.failed => 0,
    SpaceSync.never => 1,
    SpaceSync.stale => 2,
    SpaceSync.fresh => 3,
    SpaceSync.unserved => 4,
  };
  out.sort((a, b) {
    final r = rank(a.state).compareTo(rank(b.state));
    return r != 0 ? r : a.label.compareTo(b.label);
  });
  return SyncPicture(out, pending: pending);
}

/// BI26122501: why a space is behind, in words he can act on, never a status code.
String plainSyncReason(String? error) {
  final e = (error ?? '').trim().toLowerCase();
  if (e.isEmpty) return '';
  if (e == 'offline') return 'waiting for the server';
  if (e.contains('timed out') || e.contains('timeout')) return 'took too long';
  if (e.contains('401') || e.contains('403') || e.contains('session expired') || e.contains('forbidden')) return 'needs you to sign in again';
  if (e.contains('not running')) return 'its part of the server is off';
  if (e.contains('did not answer') || RegExp(r'\b5\d\d\b').hasMatch(e)) return 'its part of the server did not answer';
  return 'could not be read';
}

/// Plain names for the snapshot keys in Store.syncSet.
String spaceSyncLabel(String key) => switch (key) {
  'state' => 'Today and tasks',
  'signals' => 'Signals',
  'day' || 'dayBlock' => 'Day plan',
  'deckLibrary' => 'Deck documents',
  'tileLayouts' => 'Dashboard layouts',
  'deckStudio' => 'Deck boards',
  'notifications' => 'Notifications',
  'orientation' => 'Orientation',
  'jira' => 'Jira',
  'calendar' => 'Calendar',
  'dates' => 'Key dates',
  'finance' => 'Money',
  'journal' => 'Journal',
  'circle' => 'People',
  'learning' => 'Study progress',
  'spaces' => 'Spaces',
  'plans' => 'Plans',
  'projects' => 'Projects',
  'corporate' => 'Engagements',
  'articles' => 'Articles',
  'ventures' => 'Ventures',
  'github' => 'GitHub',
  'ideas' => 'Ideas',
  'rhythm' => 'Rhythm',
  'moodMetrics' => 'Wellbeing',
  'decisions' => 'Decisions',
  'audit' => 'Audit',
  'refs' => 'References',
  'hostedServices' => 'Hosted services',
  'dataHealth' => 'Data health',
  'wishlist' => 'Wishlist',
  _ => key.isEmpty ? key : key[0].toUpperCase() + key.substring(1),
};

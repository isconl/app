/// BI26122360 (Sconl, 23 Dec 2026): "eventually the whole menu list, i would like it to mirror the structure of the
/// app... five main spaces correlating with the bottom navigation, in web, this will be the main menu groups. then each
/// with five subtabs 'these become the menu items' and then the rail items become the top bar in each view on the web...
/// this menu should be from the same manifest... every menu item that is orphaned, bundle it in the settings space
/// intelligently". And: "we have spaces and projects, which naturally flow into the restructure we had already done".
///
/// This is that one manifest, as data: the five spaces in bottom-bar order, each with its five sub-tabs. The phone's
/// bottom bar and sub-tab labels (shell.dart) and the web sidebar (sidebar_rail.dart) both read it, and a test pins
/// them to it, so the two can no longer drift. Each item's rail is its space's destinations (space_manifest.dart),
/// which the web draws as the view's top bar. Views that had a menu entry but no tab are folded into Settings by
/// purpose ([settingsFolds]); views that already live inside another one (Ideas and Journal in Codex, Teams in Docket,
/// the circle rings in iSocial) stay reachable by address ([navAliases]) without a menu line of their own.
///
/// The app carries this copy so the menu works offline; hub serving the same manifest is the engine half (Rust, CLAUDE.md
/// s48), filed separately.
library;

class NavEntry {
  const NavEntry(this.id, this.label);

  /// The view id: the web address (`#/v/<id>`) and the key the sidebar builds the view from.
  final String id;
  final String label;
}

class NavSpace {
  const NavSpace(this.id, this.label, this.items);
  final String id;
  final String label;
  final List<NavEntry> items;
}

/// The five spaces, in bottom-bar order, five sub-tabs each. BI26122713 (Sconl, 27 Dec 2026): place 1 is the space's own,
/// 2 iSconl, 3 QProw, 4 xKeel, 5 Sconl's own; Personal sits in the middle, under the thumb. The number of a space is its
/// place here everywhere in the app: the bottom bar, the shell's tabs and the web sidebar.
const appSpaces = [
  NavSpace('home', 'Home', [
    NavEntry('hub', 'Hub'),
    NavEntry('calendar', 'iSignal'),
    NavEntry('sail', 'QSail'),
    NavEntry('zest', 'Zest'),
    NavEntry('notifications', 'Alertx'),
  ]),
  NavSpace('channels', 'Channels', [
    NavEntry('inbox', 'Inbox'),
    NavEntry('isocial', 'iSocial'),
    NavEntry('tide', 'QTide'),
    NavEntry('cove', 'xCove'),
    NavEntry('beau', 'Beaux'),
  ]),
  NavSpace('personal', 'Personal', [
    NavEntry('rhythm', 'Rhythm'),
    NavEntry('learning', 'iSpark'),
    NavEntry('finance', 'QMint'),
    NavEntry('files', 'xHold'),
    NavEntry('codex', 'Codex'),
  ]),
  NavSpace('work', 'Work', [
    NavEntry('corporate', 'Docket'),
    NavEntry('practice', 'iArc'),
    NavEntry('deck', 'QDeck'),
    NavEntry('xkeel', 'xKeel'),
    NavEntry('tools', 'toolx'),
  ]),
  NavSpace('systems', 'Systems', [
    NavEntry('settings', 'Settings'),
    NavEntry('opsec', 'iOps'),
    NavEntry('tasks', 'QSlate'),
    NavEntry('rope', 'xRope'),
    NavEntry('vitals', 'Vitalx'),
  ]),
];

/// Views with no tab of their own, grouped under Settings by what they are for.
const settingsFolds = [
  NavSpace('settings-tools', 'Settings · Tools', [
    NavEntry('accounts', 'Accounts'),
    NavEntry('planning', 'Compass'),
    NavEntry('jira', 'Kanban'),
    NavEntry('github', 'GitHub'),
    NavEntry('buffer', 'Buffer'),
    NavEntry('outbox', 'Outbox'),
  ]),
  NavSpace('settings-records', 'Settings · Records', [
    NavEntry('articles', 'Articles'),
    NavEntry('decisions', 'Decisions & Risks'),
    NavEntry('audit', 'Audit'),
    NavEntry('media', 'Media'),
  ]),
  NavSpace('settings-places', 'Settings · Places', [
    NavEntry('spaces', 'Spaces'),
    NavEntry('projects', 'Projects'),
    NavEntry('qprow', 'QProw'),
    NavEntry('qtrue', 'QTrue'),
    NavEntry('hosted-services', 'Services'),
  ]),
];

/// Views that live inside another view, reachable by address but given no menu line: (id, label, the item that holds it).
const navAliases = [
  ('ideas', 'Ideas', 'codex'),
  ('journal', 'Journal', 'codex'),
  ('teams', 'Teams', 'corporate'),
  ('family', 'Family', 'isocial'),
  ('professional', 'Professional', 'isocial'),
  ('social', 'Social', 'isocial'),
];

/// The bottom-bar labels, in order.
List<String> get appSpaceLabels => [for (final s in appSpaces) s.label];

/// The sub-tab labels of the space at [index].
List<String> subLabelsOf(int index) => [for (final e in appSpaces[index].items) e.label];

/// Where the entry [id] sits: (space, sub-tab), or null when it has no tab. Ask this instead of writing a number.
(int, int)? navPlaceOf(String id) {
  for (var s = 0; s < appSpaces.length; s++) {
    final i = appSpaces[s].items.indexWhere((e) => e.id == id);
    if (i >= 0) return (s, i);
  }
  return null;
}

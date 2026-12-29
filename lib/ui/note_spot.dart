import 'package:flutter/widgets.dart';

/// 5 Dec 2026 (Sconl's note on the logo FAB): notes can be taken from anywhere in the app, so the note card needs to
/// know where it was opened from. This is that ledger.
///
/// Every place in the app that can be written about is a [NoteSpot]: the space (Hub, iSignal, xHold, iSpark...), a
/// short title from that space, and the finer place inside it (a module paragraph, a calendar month, a folder). Views
/// say where they are with [NoteSpots.set], keyed by their route, and the card reads the topmost one when the pen is
/// tapped. A view that changes place often (the module reader, which moves paragraph by paragraph) registers a
/// resolver instead, so the place is read at the moment of the tap, offline or not.
class NoteSpot {
  const NoteSpot({
    required this.space,
    this.title = '',
    this.where = '',
    this.course,
    this.file,
    this.anchor,
    this.quote = '',
  });

  /// The space the note belongs to: "Hub", "iSignal", "xHold", "iSpark".
  final String space;

  /// The title inside that space (a module's name, a view's name). Shown at most three words long.
  final String title;

  /// The finer place, when not a module paragraph: "Calendar · December", "Gallery · 2026-12-05".
  final String where;

  /// A module note: its course and file, and the paragraph.
  final String? course;
  final String? file;
  final int? anchor;
  final String quote;

  bool get isModule => course != null && file != null;

  /// Where the note is stored on the server. Module notes stay with the module; every other note goes to the
  /// `app-notes` course, one file per space, so the study-notes pull reads them the same way.
  String get storeCourse => course ?? 'app-notes';
  String get storeFile => file ?? '${slug(space)}.md';

  /// "iSpark: Layers By Permanence".
  String get heading {
    final t = threeWords(title);
    return t.isEmpty ? space : '$space: $t';
  }

  /// The third part of the line under the heading: "Paragraph 02" on a module, else the place in the space.
  String get place {
    if (anchor != null) return 'Paragraph ${(anchor! + 1).toString().padLeft(2, '0')}';
    if (where.isNotEmpty) return where;
    return isModule ? 'Whole module' : (title.isEmpty ? space : threeWords(title));
  }

  NoteSpot copyWith({int? anchor, String? quote, String? where}) => NoteSpot(
        space: space,
        title: title,
        where: where ?? this.where,
        course: course,
        file: file,
        anchor: anchor ?? this.anchor,
        quote: quote ?? this.quote,
      );

  static String slug(String s) {
    final v = s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    return v.isEmpty ? 'app' : v;
  }

  /// A title cut to three words and put in title case ("layers by permanence and more" -> "Layers By Permanence").
  static String threeWords(String s) {
    var t = s.trim();
    // "Module 00: Layers by permanence" reads as its name.
    t = t.replaceFirst(RegExp(r'^module\s*\d+\s*[:.\-–]\s*', caseSensitive: false), '');
    final words = t.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(3);
    return words.map((w) {
      if (w.length > 1 && w.substring(1).contains(RegExp(r'[A-Z]'))) return w; // iSpark, xHold, QProw keep theirs
      return w[0].toUpperCase() + w.substring(1);
    }).join(' ');
  }
}

typedef NoteSpotResolver = NoteSpot Function();

class NoteSpots extends ChangeNotifier {
  NoteSpots._();
  static final instance = NoteSpots._();

  final Map<Route<dynamic>, NoteSpotResolver> _byRoute = {};
  final List<Route<dynamic>> _stack = [];

  /// Fallback while no view has said where it is.
  NoteSpot fallback = const NoteSpot(space: 'iSconl', title: 'Quick Note');

  /// Routes whose spot was set by the view itself, not by a generic frame (SecondaryScreen).
  final Set<Route<dynamic>> _own = {};

  void set(BuildContext context, NoteSpot spot, {bool own = true}) => setResolver(context, () => spot, own: own);

  void setResolver(BuildContext context, NoteSpotResolver resolve, {bool own = true}) {
    final route = ModalRoute.of(context);
    if (route == null) {
      fallback = resolve();
      return;
    }
    if (!own && _own.contains(route)) return;
    if (own) _own.add(route);
    _byRoute[route] = resolve;
  }

  bool hasOwn(BuildContext context) {
    final route = ModalRoute.of(context);
    return route != null && _own.contains(route);
  }

  void clear(BuildContext context) {
    final route = ModalRoute.of(context);
    if (route != null) _byRoute.remove(route);
  }

  /// Called by [NoteSpotObserver].
  void pushed(Route<dynamic> r) {
    _stack.add(r);
    notifyListeners();
  }

  void popped(Route<dynamic> r) {
    _stack.remove(r);
    _byRoute.remove(r);
    _own.remove(r);
    notifyListeners();
  }

  /// The spot of the topmost page that has one.
  NoteSpot current() {
    for (final r in _stack.reversed) {
      final f = _byRoute[r];
      if (f != null) return f();
    }
    for (final f in _byRoute.values) {
      return f();
    }
    return fallback;
  }

  /// The routes on the stack, top last (for the floating button: hide over dialogs, lift over the bottom bar).
  List<Route<dynamic>> get stack => List.unmodifiable(_stack);
}

class NoteSpotObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => NoteSpots.instance.pushed(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => NoteSpots.instance.popped(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => NoteSpots.instance.popped(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null) NoteSpots.instance.popped(oldRoute);
    if (newRoute != null) NoteSpots.instance.pushed(newRoute);
  }
}

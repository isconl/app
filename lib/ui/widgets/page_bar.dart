/// BI26122667 (Sconl, 25 Dec 2026: the bottom bar should be on almost every view, and some, such as the courses list,
/// still hide it). Views drew the bar one by one, so every view that forgot it had none. Now the page itself carries it:
/// each page opened on top of the shell comes in through the theme's page transition, and this puts the bar under it.
///
/// Without a bar are only the full-screen viewers, which open on a PageRouteBuilder of their own:
///  - a video, photo or sound file from hold (hold_gallery, hold_videos_sheet);
///  - the Console's video in full screen (console_faces);
///  - a table opened to the whole screen (pannable_table);
///  - the navigation menu, which is itself the way around (nav_menu).
/// Sign-in and the lock screen come before the shell and never have it. test/bi26122667_bottom_bar_test.dart holds this
/// list and fails when a new route of that kind appears.
library;

import 'package:flutter/material.dart';

import 'global_fab.dart';

class PageBar extends PageTransitionsBuilder {
  const PageBar(this.inner, this.bar);
  final PageTransitionsBuilder inner;
  final WidgetBuilder bar;

  /// [theme] with the bar under every page opened on top of the shell.
  static ThemeData on(ThemeData theme, WidgetBuilder bar) {
    final t = theme.pageTransitionsTheme;
    return theme.copyWith(
      pageTransitionsTheme: PageTransitionsTheme(builders: {
        for (final p in TargetPlatform.values) p: PageBar(t.builders[p] ?? const ZoomPageTransitionsBuilder(), bar),
      }),
    );
  }

  @override
  Duration get transitionDuration => inner.transitionDuration;

  @override
  Duration get reverseTransitionDuration => inner.reverseTransitionDuration;

  @override
  DelegatedTransitionBuilder? get delegatedTransition => inner.delegatedTransition;

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation, Widget child) =>
      inner.buildTransitions(route, context, animation, secondaryAnimation, _WithBar(route: route, bar: bar, child: child));

  @override
  bool operator ==(Object other) => other is PageBar && other.inner == inner && other.bar == bar;

  @override
  int get hashCode => Object.hash(inner, bar);
}

class _WithBar extends StatelessWidget {
  const _WithBar({required this.route, required this.bar, required this.child});
  final PageRoute<dynamic> route;
  final WidgetBuilder bar;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    // The first page is the shell (or sign-in): it draws its own. The bar steps aside for the keyboard.
    final show = GlobalFab.instance.shellUp && !route.isFirst && mq.viewInsets.bottom == 0;
    // The page keeps its place in the tree either way, so nothing typed in it is lost when the bar comes or goes.
    return Column(children: [
      Expanded(child: MediaQuery.removePadding(context: context, removeBottom: show, child: child)),
      if (show) ReportHeight(onHeight: (h) => GlobalFab.instance.barHeight = h, child: Material(color: const Color(0xFF0D1117), child: Builder(builder: bar))),
    ]);
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:kit_l10n/kit_l10n.dart';
import 'package:kit_tokens/kit_tokens.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app.dart';

/// Opens a web app. The default uses the system's in-app browser (a Custom Tab on Android, SFSafariViewController on
/// iOS), never a WebView inside this app, so the app can never read that site's cookies.
typedef KitAppLauncher = Future<bool> Function(Uri url);

Future<bool> launchInAppBrowser(Uri url) => launchUrl(url, mode: LaunchMode.inAppBrowserView);

/// Width from which the grid opens as a popover-style dialog instead of a bottom sheet.
const double kitAppGridWide = 720;

/// Tiles per row in the grid.
const int kitAppGridColumns = 3;

/// The 2x2 grid icon that opens [showAppGrid]: a 44 px target.
class AppGridButton extends StatelessWidget {
  const AppGridButton({super.key, this.native = const {}, this.owner = false, this.current, this.lang = KitLang.en, this.launcher = launchInAppBrowser});

  final Map<String, WidgetBuilder> native;
  final bool owner;
  final String? current;
  final KitLang lang;
  final KitAppLauncher launcher;

  @override
  Widget build(BuildContext context) {
    final label = KitL10n(lang).t('apps.title');
    return SizedBox(
      width: 44,
      height: 44,
      child: IconButton(
        tooltip: label,
        icon: const Icon(Icons.apps, color: TokenColors.text2),
        onPressed: () => showAppGrid(context, native: native, owner: owner, current: current, lang: lang, launcher: launcher),
      ),
    );
  }
}

/// Shows the app grid: a bottom sheet on a phone, a dialog near the top on a wide screen. A tile whose app id is a key
/// of [native] pushes that module; any other opens its web link with [launcher]. With [owner], the owner-only apps
/// follow under "Only you". [current] is the id of the app showing the grid, marked as current.
Future<void> showAppGrid(
  BuildContext context, {
  Map<String, WidgetBuilder> native = const {},
  bool owner = false,
  String? current,
  KitLang lang = KitLang.en,
  KitAppLauncher launcher = launchInAppBrowser,
}) {
  final grid = KitAppGrid(native: native, owner: owner, current: current, lang: lang, launcher: launcher);
  if (MediaQuery.sizeOf(context).width >= kitAppGridWide) {
    return showDialog<void>(
      context: context,
      builder: (_) => Align(
        alignment: Alignment.topRight,
        child: Padding(
          padding: const EdgeInsets.only(top: 56, right: 16),
          child: Material(
            color: TokenColors.panel,
            borderRadius: BorderRadius.circular(TokenSize.rLg),
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: grid),
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(context: context, backgroundColor: TokenColors.panel, isScrollControlled: true, builder: (_) => SafeArea(child: grid));
}

/// The grid itself, for a product that wants to place it on its own page.
class KitAppGrid extends StatelessWidget {
  const KitAppGrid({super.key, this.native = const {}, this.owner = false, this.current, this.lang = KitLang.en, this.launcher = launchInAppBrowser});

  final Map<String, WidgetBuilder> native;
  final bool owner;
  final String? current;
  final KitLang lang;
  final KitAppLauncher launcher;

  @override
  Widget build(BuildContext context) {
    final l = KitL10n(lang);
    Widget section(String head, List<KitApp> apps) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(padding: const EdgeInsets.fromLTRB(4, 8, 4, 8), child: Text(head.toUpperCase(), style: TokenType.label)),
            // BI26120611 (Sconl, 6 Dec): three columns, each tile as wide as a third of the row.
            LayoutBuilder(builder: (context, c) {
              final w = ((c.maxWidth - 2 * TokenSize.gap) / kitAppGridColumns).floorToDouble();
              return Wrap(spacing: TokenSize.gap, runSpacing: TokenSize.gap, children: [for (final a in apps) _Tile(app: a, grid: this, l: l, width: w)]);
            }),
          ],
        );
    return SingleChildScrollView(
      padding: const EdgeInsets.all(TokenSize.pad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          section(l.t('apps.title'), gridApps()),
          if (owner && gridApps(owner: true).isNotEmpty) section(l.t('apps.onlyYou'), gridApps(owner: true)),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.app, required this.grid, required this.l, this.width = 120});

  final KitApp app;
  final double width;
  final KitAppGrid grid;
  final KitL10n l;

  @override
  Widget build(BuildContext context) {
    final nativeBuilder = grid.native[app.id];
    final url = app.url();
    final soon = nativeBuilder == null && url == null;
    final me = grid.current == app.id;
    final tint = app.tint;
    final body = Container(
      key: ValueKey('kit-app-tile-${app.id}'),
      width: width,
      padding: const EdgeInsets.all(TokenSize.gap),
      decoration: BoxDecoration(
        // A subtle wash of the app's own colour over the surface; the current app keeps the green mark.
        color: me ? TokenColors.greenBg : Color.alphaBlend(tint.withValues(alpha: 0.10), TokenColors.surface),
        borderRadius: BorderRadius.circular(TokenSize.rMd),
        border: Border.all(color: me ? TokenColors.greenDim : tint.withValues(alpha: 0.30)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: tint.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(TokenSize.rSm)),
            child: ExcludeSemantics(child: Text(app.mark, style: TokenType.title.copyWith(color: tint))),
          ),
          const SizedBox(height: 6),
          Text(app.name, style: TokenType.body.copyWith(fontWeight: TokenWeights.semibold), maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(soon ? '${l.t('apps.soon')} · ${app.line}' : app.line, style: TokenType.tiny, maxLines: 2, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
    if (soon) {
      // No host yet: greyed and inert, never a link to a host that does not exist.
      return Semantics(key: ValueKey('kit-app-${app.id}'), enabled: false, child: Opacity(opacity: 0.45, child: body));
    }
    return Semantics(
      key: ValueKey('kit-app-${app.id}'),
      button: true,
      selected: me,
      child: InkWell(
        borderRadius: BorderRadius.circular(TokenSize.rMd),
        onTap: () {
          final nav = Navigator.of(context);
          nav.pop();
          if (nativeBuilder != null) {
            unawaited(nav.push(MaterialPageRoute<void>(builder: nativeBuilder)));
          } else {
            unawaited(grid.launcher(Uri.parse(url!)));
          }
        },
        child: body,
      ),
    );
  }
}

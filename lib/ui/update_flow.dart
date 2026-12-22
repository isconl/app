import 'package:flutter/material.dart';
import 'package:isconl/ui/widgets/centered_card.dart';

import '../services/updater.dart';
import '../util/fmt.dart' as fmt;
import '../theme.dart';
import 'widgets/common.dart';

/// The one way the app checks for and installs an update (4 Oct 2026).
///
/// Every "check for updates" button calls this, never [UpdateService.check]
/// on its own: a check that finds a newer build always offers to install it,
/// so a button can't again stop at "v0.3.54 available" with nothing to tap.
/// test/update_entry_points_test.dart enforces this.
Future<void> runUpdateFlow(BuildContext context, UpdateService updater) async {
  final newer = await updater.check();
  if (newer == null || !context.mounted) return;
  final size = fmt.s(updater.available?['sizeLabel']);
  final go = await confirmDialog(
      context,
      'Update to v$newer?',
      'The agent hands over the signed build'
          '${size.isEmpty ? '' : ' ($size)'} '
          'and Android installs it over this version. Your data stays.',
      action: 'Install');
  if (go) await updater.downloadAndInstall();
}

/// The versions already offered this run, so a "Later" holds until the next launch rather than nagging on every resume.
final Set<String> _offered = {};

/// BI26121004 (Sconl, 10 Dec): "I don't want to dig for the update button." On open and every time the app comes
/// back to the front, a quiet look for a newer build (at most once in 30 minutes, [UpdateService.refreshAvailability]);
/// when one exists, a sheet offers it with one tap. Installing still goes through [UpdateService.downloadAndInstall].
Future<void> offerUpdateIfNewer(BuildContext? Function() contextOf, UpdateService updater) async {
  await updater.refreshAvailability();
  final latest = updater.latestVersion;
  if (!updater.updateAvailable || latest == null || _offered.contains(latest)) return;
  final context = contextOf();
  if (context == null || !context.mounted) return;
  _offered.add(latest);
  final size = fmt.s(updater.available?['sizeLabel']);
  final go = await showCenteredCard<bool>(
    context: context,
    showDragHandle: true,
    backgroundColor: C.panel,
    builder: (ctx) => SafeArea(
      child: Padding(
        key: const Key('update-sheet'),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.system_update_rounded, color: C.green, size: 22),
            const SizedBox(width: 10),
            Expanded(child: Text('v$latest is ready', style: T.title.copyWith(fontSize: 18))),
          ]),
          const SizedBox(height: 8),
          Text(
            'You are on v${updater.installedVersion}.${size.isEmpty ? '' : ' The download is $size.'} '
            'Android installs it over this version and your data stays.',
            style: T.body2.copyWith(color: C.text3, height: 1.5),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const Key('update-sheet-install'),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.download_rounded),
            label: const Text('Update now'),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Later')),
        ]),
      ),
    ),
  );
  if (go == true) await updater.downloadAndInstall();
}

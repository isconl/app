/// BI26121107: the first thing Settings shows. Sconl, 11 Dec 2026: "one of the primary items I want to see here is the
/// sync status, app version and app update, rendered elegantly, functionally and aesthetically."
///
/// Three tiles side by side (Sync, Version, Backup), each with one plain line of state and its one action, so nothing
/// is dug for: Sync now, Update to vX, Back up or Restore.
library;

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../data/sync.dart';
import '../../services/restore.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../update_flow.dart';
import 'common.dart';

class SyncUpdateHero extends StatefulWidget {
  const SyncUpdateHero({super.key, this.restore});

  /// Tests pass their own; the app uses the running one.
  final RestoreService? restore;

  @override
  State<SyncUpdateHero> createState() => _SyncUpdateHeroState();
}

class _SyncUpdateHeroState extends State<SyncUpdateHero> {
  RestoreService? _restore;
  bool _checked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = AppScope.of(context);
    if (_restore == null) {
      _restore = widget.restore ?? RestoreService.of(services);
      _restore!.load();
    }
    // Ask once per visit whether a newer build exists, so the Version tile is current without a tap.
    if (!_checked && services.sync.online && !services.updater.busy && services.updater.latestVersion == null) {
      _checked = true;
      services.updater.refreshAvailability().catchError((_) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final restore = _restore!;
    return ListenableBuilder(
      listenable: Listenable.merge([services.sync, services.updater, services.outbox, restore]),
      builder: (context, _) {
        final sync = services.sync;
        final up = services.updater;
        final queued = services.outbox.pending;
        final syncing = sync.phase != SyncPhase.idle;
        final syncColor = !sync.online || sync.serverUnreachable
            ? C.amber
            : sync.lastError != null
                ? C.red
                : C.green;
        final syncTitle = !sync.online
            ? 'Offline'
            : sync.serverUnreachable
                ? 'Server not answering'
                : syncing
                    ? 'Syncing'
                    : sync.lastError != null
                        ? 'Last sync failed'
                        : 'In sync';
        final syncSub = [
          if (sync.lastFullSync != null) 'last ${fmt.ago(sync.lastFullSync!.toIso8601String())}' else 'not synced yet',
          if (queued > 0) '${fmt.plural(queued, 'change')} waiting',
        ].join(' · ');

        final hasUpdate = up.updateAvailable;
        final versionSub = up.busy
            ? (up.state ?? 'Working…')
            : hasUpdate
                ? 'v${up.latestVersion} is ready'
                : up.latestVersion == null
                    ? 'checking for a newer build'
                    : 'the newest build';

        final backupSub = restore.running
            ? 'restoring ${restore.label}'
            : restore.backingUp
                ? 'backing up…'
                : restore.lastBackupAt == null
                    ? 'not backed up yet'
                    : 'backed up ${fmt.ago(restore.lastBackupAt!.toIso8601String())}';

        return Panel(
          key: const ValueKey('sync-update-hero'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(builder: (context, box) {
                final tiles = [
                  _Tile(
                    key: const ValueKey('hero-sync'),
                    icon: syncing ? Icons.sync_rounded : Icons.cloud_done_rounded,
                    color: syncColor,
                    title: syncTitle,
                    sub: syncSub,
                    busy: syncing,
                    action: sync.online && !syncing ? ('Sync now', () => sync.fullSync()) : null,
                  ),
                  _Tile(
                    key: const ValueKey('hero-version'),
                    icon: hasUpdate ? Icons.system_update_rounded : Icons.verified_rounded,
                    color: hasUpdate ? C.cyan : C.green,
                    title: 'v${up.installedVersion}',
                    sub: versionSub,
                    busy: up.busy,
                    primary: hasUpdate,
                    action: up.busy || !sync.online
                        ? null
                        : (hasUpdate ? 'Update to v${up.latestVersion}' : 'Check again', () => runUpdateFlow(context, up)),
                  ),
                  _Tile(
                    key: const ValueKey('hero-backup'),
                    icon: Icons.restore_page_rounded,
                    color: restore.lastBackupAt == null ? C.amber : C.green,
                    title: 'Your data',
                    sub: backupSub,
                    busy: restore.running || restore.backingUp,
                    action: restore.running || restore.backingUp || !sync.online
                        ? null
                        : ('Back up now', () async {
                            final ok = await restore.backupNow();
                            if (context.mounted) toast(context, ok ? 'Backed up to hold' : 'Backup failed; it tries again tomorrow', error: !ok);
                          }),
                  ),
                ];
                if (box.maxWidth >= 560) {
                  return IntrinsicHeight(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      for (var i = 0; i < tiles.length; i++) ...[
                        if (i > 0) const SizedBox(width: 10),
                        Expanded(child: tiles[i]),
                      ],
                    ]),
                  );
                }
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (var i = 0; i < tiles.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    tiles[i],
                  ],
                ]);
              }),
              if (up.busy && up.progress > 0) ...[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(value: up.progress, minHeight: 4),
                ),
              ],
              if (restore.running) ...[
                const SizedBox(height: 12),
                Text('Restoring ${restore.label} (${restore.done}/${restore.total})', style: T.tiny.copyWith(color: C.cyan)),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(value: restore.fraction, minHeight: 4),
                ),
              ],
              if (restore.error != null) ...[
                const SizedBox(height: 8),
                Text(restore.error!, style: T.tiny.copyWith(color: C.amber)),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Sync runs by itself whenever there is signal. A new phone signed in gets every space and this '
                      "phone's own settings back${restore.lastRestoreAt == null ? '' : ' (last restore ${fmt.ago(restore.lastRestoreAt!.toIso8601String())})'}.",
                      style: T.tiny.copyWith(color: C.text3),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('hero-restore'),
                    onPressed: restore.running || !sync.online
                        ? null
                        : () async {
                            final go = await confirmDialog(context, 'Restore from the server?',
                                'Every space is pulled again and the newest phone backup is merged in. Nothing on this phone is overwritten unless the backup copy is newer.');
                            if (go != true) return;
                            final ok = await restore.restore();
                            if (context.mounted) {
                              toast(context, ok ? 'Restored: ${restore.lastSummary?.line ?? 'every space'}' : (restore.error ?? 'Restore failed'), error: !ok);
                            }
                          },
                    child: const Text('Restore'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.sub,
    this.action,
    this.busy = false,
    this.primary = false,
  });
  final IconData icon;
  final Color color;
  final String title, sub;
  final (String, VoidCallback)? action;
  final bool busy, primary;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(Sz.rMd),
        border: Border.all(color: primary ? color : C.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: color.withValues(alpha: 0.14), shape: BoxShape.circle),
              alignment: Alignment.center,
              child: busy ? const MiniSpinner(size: 14) : Icon(icon, size: 17, color: color),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(title, style: T.w600(T.body), maxLines: 1, overflow: TextOverflow.ellipsis)),
          ]),
          const SizedBox(height: 6),
          Text(sub, style: T.small.copyWith(color: C.text2), maxLines: 2, overflow: TextOverflow.ellipsis),
          if (action != null) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: primary
                  ? FilledButton(onPressed: action!.$2, child: Text(action!.$1, maxLines: 1, overflow: TextOverflow.ellipsis))
                  : OutlinedButton(onPressed: action!.$2, child: Text(action!.$1, maxLines: 1, overflow: TextOverflow.ellipsis)),
            ),
          ],
        ],
      ),
    );
  }
}

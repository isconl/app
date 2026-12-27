/// BI26121107, reworked by BI26121220: the first thing Settings shows.
///
/// Sconl, 11 Dec 2026: "the sync status, app version and app update, rendered elegantly". Then 12 Dec 2026: "the
/// three items, the sync, app version and backup as three in a row the way we rendered the world time ones, they
/// should be clickable and the update should be triggerable from this view".
///
/// One strip, three tiles side by side on every width, each a single tap:
///   Sync     opens the sync sheet (every space and what is behind, Sync now, Pull everything again)
///   Version  runs the update (or checks again when this is the newest build)
///   Backup   opens the backup sheet (Back up now, Restore from the server)
library;

import 'package:flutter/material.dart';
import 'package:isconl/ui/widgets/centered_card.dart';

import '../../app_scope.dart';
import '../../data/sync.dart';
import '../../services/restore.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../update_flow.dart';
import 'common.dart';
import 'sync_sheet.dart';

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
      // After this frame: the check tells its listeners at once, and they may be building now.
      WidgetsBinding.instance.addPostFrameCallback((_) => services.updater.refreshAvailability().catchError((_) {}));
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
        final picture = sync.picture;
        final syncColor = !sync.online || sync.serverUnreachable
            ? C.amber
            : sync.lastError != null
                ? C.red
                : picture.allFresh || syncing
                    ? C.green
                    : C.amber;
        final syncTitle = !sync.online
            ? 'Offline'
            : sync.serverUnreachable
                ? 'No server'
                : syncing
                    ? 'Syncing'
                    : sync.lastError != null
                        ? 'Failed'
                        : picture.allFresh
                            ? 'In sync'
                            : '${picture.total - picture.fresh} behind';
        final syncSub = queued > 0
            ? '${fmt.plural(queued, 'change')} waiting'
            : sync.lastFullSync != null
                ? fmt.ago(sync.lastFullSync!.toIso8601String())
                : 'not yet';

        final hasUpdate = up.updateAvailable;
        final versionSub = up.busy
            ? (up.state ?? 'working')
            : hasUpdate
                ? 'tap to update'
                : up.latestVersion == null
                    ? 'checking'
                    : 'newest';

        final backupSub = restore.running
            ? 'restoring'
            : restore.backingUp
                ? 'backing up'
                : restore.lastBackupAt == null
                    ? 'not yet'
                    : fmt.ago(restore.lastBackupAt!.toIso8601String());

        return Column(
          key: const ValueKey('sync-update-hero'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: _Tile(
                  key: const ValueKey('hero-sync'),
                  label: 'SYNC',
                  icon: syncing ? Icons.sync_rounded : Icons.cloud_done_rounded,
                  color: syncColor,
                  title: syncTitle,
                  sub: syncSub,
                  busy: syncing,
                  onTap: () => showSyncSheet(context),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Tile(
                  key: const ValueKey('hero-version'),
                  label: 'VERSION',
                  icon: hasUpdate ? Icons.system_update_rounded : Icons.verified_rounded,
                  color: hasUpdate ? C.cyan : C.green,
                  title: hasUpdate ? 'v${up.latestVersion}' : 'v${up.installedVersion}',
                  sub: versionSub,
                  busy: up.busy,
                  highlight: hasUpdate,
                  onTap: up.busy
                      ? null
                      : () {
                          if (!sync.online) {
                            toast(context, 'Offline: the update check needs a network', error: true);
                            return;
                          }
                          runUpdateFlow(context, up);
                        },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Tile(
                  key: const ValueKey('hero-backup'),
                  label: 'BACKUP',
                  icon: Icons.restore_page_rounded,
                  color: restore.lastBackupAt == null ? C.amber : C.green,
                  title: restore.lastBackupAt == null ? 'None' : 'Saved',
                  sub: backupSub,
                  busy: restore.running || restore.backingUp,
                  onTap: () => showBackupSheet(context, restore),
                ),
              ),
            ]),
            if (up.busy && up.progress > 0) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(value: up.progress, minHeight: 3),
              ),
            ],
            if (restore.running) ...[
              const SizedBox(height: 8),
              Text('Restoring ${restore.label} (${restore.done}/${restore.total})', style: T.tiny.copyWith(color: C.cyan)),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(value: restore.fraction, minHeight: 3),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Back up now, Restore from the server, and when each last ran.
Future<void> showBackupSheet(BuildContext context, RestoreService restore) {
  final services = AppScope.of(context);
  return showCenteredCard<void>(
    context: context,
    showDragHandle: true,
    backgroundColor: C.bgRaised,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => ListenableBuilder(
      listenable: Listenable.merge([restore, services.sync]),
      builder: (ctx, _) {
        final online = services.sync.online;
        final busy = restore.running || restore.backingUp;
        return Padding(
          key: const Key('backup-sheet'),
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Your data', style: T.title),
            const SizedBox(height: 6),
            Text(
              "This phone's own settings, playlists, chats, reading places and study sessions go to hold once a day. "
              'A new phone, or this one after Restore, pulls every space again and merges the newest backup.',
              style: T.small.copyWith(color: C.text3),
            ),
            const SizedBox(height: 12),
            Text(
              [
                'Backed up ${restore.lastBackupAt == null ? 'never' : fmt.ago(restore.lastBackupAt!.toIso8601String())}',
                'restored ${restore.lastRestoreAt == null ? 'never' : fmt.ago(restore.lastRestoreAt!.toIso8601String())}',
              ].join(' · '),
              style: T.small.copyWith(color: C.text2),
            ),
            if (restore.error != null) ...[
              const SizedBox(height: 6),
              Text(restore.error!, style: T.tiny.copyWith(color: C.amber)),
            ],
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const Key('backup-now'),
              onPressed: busy || !online
                  ? null
                  : () async {
                      final ok = await restore.backupNow();
                      if (ctx.mounted) toast(ctx, ok ? 'Backed up to hold' : 'Backup failed; it tries again tomorrow', error: !ok);
                    },
              icon: const Icon(Icons.backup_rounded, size: 18),
              label: const Text('Back up now'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('hero-restore'),
              onPressed: busy || !online
                  ? null
                  : () async {
                      final go = await confirmDialog(ctx, 'Restore from the server?',
                          'Every space is pulled again and the newest phone backup is merged in. Nothing on this phone is overwritten unless the backup copy is newer.');
                      if (go != true) return;
                      final ok = await restore.restore();
                      if (ctx.mounted) {
                        toast(ctx, ok ? 'Restored: ${restore.lastSummary?.line ?? 'every space'}' : (restore.error ?? 'Restore failed'), error: !ok);
                      }
                    },
              icon: const Icon(Icons.settings_backup_restore_rounded, size: 18),
              label: const Text('Restore from the server'),
            ),
          ]),
        );
      },
    ),
  );
}

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.title,
    required this.sub,
    this.onTap,
    this.busy = false,
    this.highlight = false,
  });
  final String label;
  final IconData icon;
  final Color color;
  final String title, sub;
  final VoidCallback? onTap;
  final bool busy, highlight;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: C.panel,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: highlight ? color : C.border),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              SizedBox(
                width: 16,
                height: 16,
                child: busy ? const MiniSpinner(size: 12) : Icon(icon, size: 15, color: color),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(label,
                    maxLines: 1, overflow: TextOverflow.clip, style: T.label.copyWith(color: C.text3, letterSpacing: 0.9, fontSize: 10)),
              ),
            ]),
            const SizedBox(height: 8),
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.w600(T.body).copyWith(color: color == C.green ? C.text : color)),
            const SizedBox(height: 2),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text3)),
          ]),
        ),
      ),
    );
  }
}

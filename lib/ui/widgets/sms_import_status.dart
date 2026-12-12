import 'package:flutter/material.dart';

import '../../services/sms_ingest.dart';
import '../../theme.dart';

/// BI26121105: what the SMS import is doing right now, so a long run reads as work and a finished one says what it did.
/// Shows the phase and "n of N" with a bar while it runs, then the last run's one-line result, and any error.
class SmsImportStatus extends StatelessWidget {
  const SmsImportStatus({super.key, required this.sms});
  final SmsIngest sms;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: sms,
      builder: (context, _) {
        final children = <Widget>[];
        if (sms.busy) {
          final total = sms.progressTotal;
          final done = sms.progressDone;
          children.addAll([
            Text(
              total > 0 ? '${sms.phase}: $done of $total' : (sms.phase.isEmpty ? 'Working' : sms.phase),
              key: const Key('sms-progress-text'),
              style: T.small.copyWith(color: C.text2),
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                key: const Key('sms-progress-bar'),
                value: total > 0 ? (done / total).clamp(0.0, 1.0) : null,
                minHeight: 5,
                backgroundColor: C.border,
                color: C.green,
              ),
            ),
          ]);
        } else if (sms.lastSummary != null) {
          children.add(Text(sms.lastSummary!, key: const Key('sms-last-summary'), style: T.small.copyWith(color: C.text2)));
        }
        if (sms.lastError != null) {
          if (children.isNotEmpty) children.add(const SizedBox(height: 6));
          children.add(Text(sms.lastError!, style: T.tiny.copyWith(color: C.amber, height: 1.5)));
        }
        if (children.isEmpty) return const SizedBox.shrink();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: children);
      },
    );
  }
}

/// Grant if needed, then import, and say what happened. One entry point for Settings and QFloat.
Future<String> runSmsImport(SmsIngest sms) async {
  if (sms.busy) return 'Already importing: ${sms.progressDone} of ${sms.progressTotal} so far';
  if (!sms.granted) {
    await sms.refreshPermission();
    if (!sms.granted && !await sms.request()) return 'SMS permission not granted';
  }
  await sms.run();
  return sms.lastError ?? sms.lastSummary ?? 'Nothing new to import';
}


/// BI26121221 (Sconl, 12 Dec 2026: "a dedicated SMS import button that should actually work... SMS import is denied
/// because of some restrictions, help me allow on my devices"). The steps Android needs for an app installed from an
/// APK: since Android 13 SMS is a restricted setting, so the permission sheet refuses until it is allowed by hand.
const smsAllowSteps = [
  'Tap Open iSconl settings below (or open Settings, Apps, iSconl).',
  'Tap the three dots at the top right and choose Allow restricted settings. Confirm with your PIN or fingerprint.',
  'Go back to Permissions, open SMS and choose Allow.',
  'Come back here and tap Import SMS.',
];

class SmsAllowGuide extends StatelessWidget {
  const SmsAllowGuide({super.key, required this.sms});
  final SmsIngest sms;

  @override
  Widget build(BuildContext context) => Container(
        key: const Key('sms-allow-guide'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: C.amber.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: C.amber.withValues(alpha: 0.35)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Android is holding back SMS for iSconl', style: T.w600(T.small).copyWith(color: C.amber)),
          const SizedBox(height: 4),
          Text('Apps installed from an APK need one extra switch before they can read M-Pesa messages. Once on each phone:',
              style: T.tiny.copyWith(color: C.text2, height: 1.4)),
          const SizedBox(height: 8),
          for (var i = 0; i < smsAllowSteps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 18, child: Text('${i + 1}.', style: T.tiny.copyWith(color: C.amber, fontWeight: FontWeight.w700))),
                Expanded(child: Text(smsAllowSteps[i], style: T.tiny.copyWith(color: C.text, height: 1.4))),
              ]),
            ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const Key('sms-open-settings'),
              onPressed: () => sms.openAppSettings(),
              icon: const Icon(Icons.settings_rounded, size: 16),
              label: const Text('Open iSconl settings'),
            ),
          ),
        ]),
      );
}

/// BI26121221: QFloat's dedicated SMS import: one button, what it last did, its progress, and the steps to allow SMS
/// when Android refuses.
class SmsImportCard extends StatelessWidget {
  const SmsImportCard({super.key, required this.sms, required this.onImport});
  final SmsIngest sms;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: sms,
        builder: (context, _) => Container(
          key: const Key('sms-import-card'),
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.sms_rounded, size: 18, color: C.green),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('M-Pesa from SMS', style: T.w600(T.body2)),
                  Text(
                    sms.lastRun == null ? 'Not read on this phone yet' : '${sms.imported} imported in all',
                    style: T.tiny.copyWith(color: C.text3),
                  ),
                ]),
              ),
              FilledButton.icon(
                key: const Key('sms-import-button'),
                onPressed: sms.busy ? null : onImport,
                icon: const Icon(Icons.download_rounded, size: 16),
                label: Text(sms.busy ? 'Importing' : 'Import SMS'),
              ),
            ]),
            const SizedBox(height: 6),
            SmsImportStatus(sms: sms),
            if (!sms.granted && sms.refused) ...[const SizedBox(height: 8), SmsAllowGuide(sms: sms)],
          ]),
        ),
      );
}

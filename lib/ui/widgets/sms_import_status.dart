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

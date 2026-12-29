// BI26121515: the lights-out settings (Settings, Day and night) and the nights card (Rhythm).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../services/alerts.dart';
import '../../services/lights_out.dart';
import '../../theme.dart';

/// Lights out, grey from and wake times, and the greyscale switch.
class LightsOutSettings extends StatelessWidget {
  const LightsOutSettings({super.key});

  Future<void> _pick(BuildContext context, int current, Future<void> Function(int) set) async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60));
    if (t == null) return;
    HapticFeedback.selectionClick();
    await set(t.hour * 60 + t.minute);
    await AlertService.instance.scheduleLightsOut();
  }

  @override
  Widget build(BuildContext context) {
    final lo = LightsOut.instance;
    return ListenableBuilder(
      listenable: lo,
      builder: (context, _) => Container(
        key: const Key('lights-out-settings'),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: C.violet.withValues(alpha: 0.30)),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [C.violet.withValues(alpha: 0.14), C.panel],
          ),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.nightlight_round, size: 18, color: C.violet),
            const SizedBox(width: 8),
            Expanded(child: Text('Lights out', style: T.title.copyWith(fontWeight: FontWeight.w700))),
          ]),
          const SizedBox(height: 4),
          Text('Nothing from iSconl between lights out and wake. Any use of the app in that window marks the night missed.',
              style: T.small.copyWith(color: C.text3, height: 1.4)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _TimeTile(key: const Key('lights-out-time'), label: 'Lights out', minutes: lo.lightsOutMin, icon: Icons.bedtime_rounded, onTap: () => _pick(context, lo.lightsOutMin, (m) => lo.set(lightsOut: m)))),
            const SizedBox(width: 8),
            Expanded(child: _TimeTile(key: const Key('lights-grey-time'), label: 'Grey from', minutes: lo.greyMin, icon: Icons.filter_b_and_w_rounded, onTap: () => _pick(context, lo.greyMin, (m) => lo.set(grey: m)))),
            const SizedBox(width: 8),
            Expanded(child: _TimeTile(key: const Key('lights-wake-time'), label: 'Wake', minutes: lo.wakeMin, icon: Icons.wb_twilight_rounded, onTap: () => _pick(context, lo.wakeMin, (m) => lo.set(wake: m)))),
          ]),
          const SizedBox(height: 6),
          SwitchListTile(
            key: const Key('lights-grey-switch'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: lo.greyOn,
            onChanged: (v) => lo.set(greyEnabled: v),
            title: Text('Turn the app grey in the evening', style: T.body2),
            subtitle: Text('From ${hhmm(lo.greyMin)} until ${hhmm(lo.wakeMin)}', style: T.tiny.copyWith(color: C.text3)),
          ),
        ]),
      ),
    );
  }
}

class _TimeTile extends StatelessWidget {
  const _TimeTile({super.key, required this.label, required this.minutes, required this.icon, required this.onTap});
  final String label;
  final int minutes;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: C.surface,
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: C.border)),
        child: InkWell(
          customBorder: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(icon, size: 13, color: C.violet),
                const SizedBox(width: 5),
                Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text3))),
              ]),
              const SizedBox(height: 4),
              Text(hhmm(minutes), style: T.title.copyWith(fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])),
            ]),
          ),
        ),
      );
}

/// The last seven nights: kept or missed, and the hours of quiet between the last and first use.
class LightsOutNights extends StatelessWidget {
  const LightsOutNights({super.key});

  @override
  Widget build(BuildContext context) {
    final lo = LightsOut.instance;
    return ListenableBuilder(
      listenable: lo,
      builder: (context, _) {
        final today = lo.eveningOf(lo.now());
        // Past nights only (tonight is still open).
        final nights = lo.nights.where((n) => n.date.compareTo(today) < 0).toList();
        final last = nights.length > 7 ? nights.sublist(nights.length - 7) : nights;
        if (last.isEmpty) {
          return Text('Your nights show here from tomorrow morning: kept when the app stays quiet from ${hhmm(lo.lightsOutMin)} to ${hhmm(lo.wakeMin)}.',
              style: T.small.copyWith(color: C.text3));
        }
        final kept = last.where(lo.kept).length;
        final avg = last.map((n) => lo.restOf(n).inMinutes).fold<int>(0, (a, b) => a + b) / last.length;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Text('$kept of ${last.length}', style: T.title.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(width: 6),
            Text('nights kept', style: T.small.copyWith(color: C.text3)),
            const Spacer(),
            Text('${(avg / 60).toStringAsFixed(1)} h', style: T.title.copyWith(fontWeight: FontWeight.w700, color: C.violet)),
            const SizedBox(width: 6),
            Text('quiet a night', style: T.small.copyWith(color: C.text3)),
          ]),
          const SizedBox(height: 12),
          SizedBox(
            height: 92,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final n in last)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                      Text((lo.restOf(n).inMinutes / 60).toStringAsFixed(1), style: T.tiny.copyWith(color: C.text3, fontSize: 9)),
                      const SizedBox(height: 2),
                      Container(
                        height: 52 * (lo.restOf(n).inMinutes / (9 * 60)).clamp(0.05, 1.0),
                        decoration: BoxDecoration(
                          color: lo.kept(n) ? C.violet.withValues(alpha: 0.75) : C.amber.withValues(alpha: 0.75),
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Icon(lo.kept(n) ? Icons.check_circle_rounded : Icons.cancel_rounded, size: 12, color: lo.kept(n) ? C.violet : C.amber),
                      Text(const ['M', 'T', 'W', 'T', 'F', 'S', 'S'][DateTime.parse(n.date).weekday - 1], style: T.tiny.copyWith(color: C.text3, fontSize: 9)),
                    ]),
                  ),
                ),
            ]),
          ),
        ]);
      },
    );
  }
}

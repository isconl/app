import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../console/console_services.dart';
import '../../services/notify_center.dart';
import '../../services/notify_prefs.dart';
import '../../services/weather.dart';
import '../../theme.dart';
import '../widgets/common.dart';

/// BI26112929: every notification switch in one place, opened from the Alerts gear and from Systems.
void openNotificationSettings(BuildContext context) => Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Notifications')),
          body: const SafeArea(child: NotificationSettingsView()),
        ),
      ),
    );

class NotificationSettingsView extends StatelessWidget {
  const NotificationSettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final prefs = NotifyPrefs.instance;
    final services = AppScope.maybeOf(context);
    final player = services == null ? null : ConsoleServices.of(services).player;
    return ListenableBuilder(
      listenable: Listenable.merge([prefs, WeatherService.instance, if (player != null) player]),
      builder: (context, _) {
        final allOn = prefs.onCount == NotifyKind.values.length;
        return ListView(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 32),
          children: [
            Panel(
              child: SwitchListTile(
                key: const ValueKey('notify-all'),
                contentPadding: EdgeInsets.zero,
                title: Text('All notifications', style: T.w600(T.body)),
                subtitle: Text('${prefs.onCount} of ${NotifyKind.values.length} on', style: T.tiny),
                value: allOn,
                onChanged: prefs.setAll,
              ),
            ),
            _section('Your day'),
            _toggle(prefs, NotifyKind.timeBlocks, extra: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Wrap(spacing: 6, children: [
                  for (final m in NotifyPrefs.leads)
                    ChoiceChip(
                      key: ValueKey('block-lead-$m'),
                      label: Text(m == 0 ? 'At the start' : '$m min before'),
                      selected: prefs.blockLeadMin == m,
                      onSelected: prefs.allows(NotifyKind.timeBlocks) ? (_) => prefs.setBlockLead(m) : null,
                    ),
                ]),
              ),
            ]),
            _toggle(prefs, NotifyKind.dayClose),
            _toggle(prefs, NotifyKind.clock),
            _toggle(prefs, NotifyKind.readiness),
            _section('Weather'),
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SwitchListTile(
                  key: const ValueKey('notify-location'),
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.my_location_rounded),
                  title: const Text('Use my location'),
                  subtitle: Text(
                    NotifyCenter.instance.locationNote ??
                        'Weather for where you are. Only a rounded position (about a kilometre) is sent, to Open-Meteo.',
                    style: T.tiny,
                  ),
                  value: prefs.useLocation,
                  onChanged: (v) async {
                    await prefs.setUseLocation(v);
                    await NotifyCenter.instance.askLocation();
                  },
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 56, bottom: 4),
                  child: Text(_weatherLine(), style: T.tiny.copyWith(color: C.text3)),
                ),
              ]),
            ),
            const SizedBox(height: 8),
            _toggle(prefs, NotifyKind.weatherMorning, extra: [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('weather-morning-time'),
                  icon: const Icon(Icons.schedule_rounded, size: 16),
                  label: Text('At ${_hm(prefs.weatherMorningMin)}'),
                  onPressed: !prefs.allows(NotifyKind.weatherMorning)
                      ? null
                      : () async {
                          final t = await showTimePicker(
                            context: context,
                            initialTime: TimeOfDay(hour: prefs.weatherMorningMin ~/ 60, minute: prefs.weatherMorningMin % 60),
                          );
                          if (t != null) await prefs.setWeatherMorning(t.hour * 60 + t.minute);
                        },
                ),
              ),
            ]),
            _toggle(prefs, NotifyKind.weatherRain),
            // BI26102009: the Read later nudge, off by default, at the hour Sconl picks.
            _section('Reading'),
            _toggle(prefs, NotifyKind.readLaterEvening, extra: [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('read-later-time'),
                  icon: const Icon(Icons.schedule_rounded, size: 16),
                  label: Text('At ${_hm(prefs.readLaterMin)}'),
                  onPressed: !prefs.allows(NotifyKind.readLaterEvening)
                      ? null
                      : () async {
                          final t = await showTimePicker(
                            context: context,
                            initialTime: TimeOfDay(hour: prefs.readLaterMin ~/ 60, minute: prefs.readLaterMin % 60),
                          );
                          if (t != null) await prefs.setReadLaterTime(t.hour * 60 + t.minute);
                        },
                ),
              ),
            ]),
            _section('Agent'),
            _toggle(prefs, NotifyKind.agentAlerts),
            _toggle(prefs, NotifyKind.slateCloses),
            if (player != null) ...[
              _section('Media'),
              Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SwitchListTile(
                    key: const ValueKey('media-start-muted'),
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.volume_off_rounded),
                    title: const Text('Start muted'),
                    subtitle: const Text('Nothing makes a sound until you tap unmute. The sound then eases in over 3 seconds.',
                        style: T.tiny),
                    value: player.startMuted,
                    onChanged: player.setStartMuted,
                  ),
                  const Padding(
                    padding: EdgeInsets.only(left: 56, bottom: 6),
                    child: Text(
                      'Playback keeps going with the screen off. Its controls sit in the notification shade and on the lock '
                      'screen; add the "iSconl media" tile from the quick-settings edit panel for one-tap play and pause.',
                      style: T.tiny,
                    ),
                  ),
                ]),
              ),
            ],
          ],
        );
      },
    );
  }

  static String _hm(int m) => '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

  static String _weatherLine() {
    final w = WeatherService.instance;
    final now = w.now;
    if (now == null) return 'Forecast for ${w.place.name}: not fetched yet.';
    return '${w.place.name}: ${weatherLook(now.code).label}, ${now.temp.round()}° (feels ${now.feels.round()}°)';
  }

  static Widget _section(String label) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 18, 2, 8),
        child: SectionLabel(label),
      );

  static Widget _toggle(NotifyPrefs prefs, NotifyKind k, {List<Widget> extra = const []}) => Padding(
        padding: const EdgeInsets.only(bottom: Sz.cardGap),
        child: Panel(
          padding: const EdgeInsets.symmetric(horizontal: Sz.pad, vertical: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SwitchListTile(
              key: ValueKey('notify-${k.name}'),
              contentPadding: EdgeInsets.zero,
              title: Text(k.label),
              subtitle: Text(k.detail, style: T.tiny),
              value: prefs.allows(k),
              onChanged: (v) => prefs.set(k, v),
            ),
            ...extra,
          ]),
        ),
      );
}

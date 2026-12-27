import 'package:flutter/material.dart';

import '../nav_structure.dart';
import '../../services/notify_prefs.dart';
import 'notification_settings.dart';
import '../../app_scope.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../widgets/common.dart';
import '../widgets/dashboard/dashboard.dart';
import '../shell.dart' show SecondaryScreen;
import '../../data/note_entries.dart';
import '../../features/spark/data/learning_activity.dart';
import '../../features/spark/screens/ispark_dashboard.dart' show StudyActivityView;
import 'slate.dart';
import 'health_view.dart';
import '../../services/health_metrics.dart';
import '../../data/analytics.dart' show Analytics;
import 'slate_decisions.dart';
import 'social.dart';
import '../../features/spark/screens/study_notes_view.dart';
import 'systems_dash_model.dart';

/// BI26121004 (Sconl, 10 Dec: "the dashboard to be more deliberate with actual helpful stats"): the four figures he
/// acts on today. Null means not known yet, shown as the empty state rather than a guessed zero.
class TodayFigures {
  const TodayFigures({this.streak, this.notesPending, this.decisions, this.wabbaDue, this.sleepMin, this.sleepAvgMin,
      this.sleepTrend = const []});
  final int? streak;
  /// BI26121006: last night's sleep and the 7-night average, minutes, from Health Connect via the day gauges.
  final int? sleepMin;
  final int? sleepAvgMin;
  final List<double> sleepTrend;
  final int? notesPending;
  final int? decisions;
  final int? wabbaDue;
}

/// Counts from the snapshots and the phone's own notes, so every figure works offline from the last sync.
Future<TodayFigures> computeTodayFigures(AppServices services) async {
  final now = DateTime.now();
  int? streak, pending, decisions, wabba;
  try {
    final sessions = await LearningActivity.of(services).sessionsSince(now.subtract(const Duration(days: 400)));
    streak = LearningStats.compute(sessions: sessions, now: now).currentStreak;
  } catch (_) {}
  try {
    var n = 0;
    for (final row in await services.db.allLessonNotes()) {
      n += parseNoteEntries(fmt.s(row['text'])).where((e) => !e.isDistilled && !e.locked).length;
    }
    pending = n;
  } catch (_) {}
  final dec = services.store.slateDecisions.value;
  if (dec != null) {
    decisions = fmt.lm(fmt.m(dec)['groups']).fold<int>(0, (a, g) => a + fmt.lm(g['rows']).length);
  }
  final circle = services.store.circle.value;
  if (circle != null) {
    wabba = fmt.lm(fmt.m(circle)['people']).where((p) {
      final g = '${fmt.s(p['GROUP'])} ${fmt.s(p['CIRCLE'])} ${fmt.s(p['ORG'])}'.toLowerCase();
      if (!g.contains('wabba')) return false;
      final d = SocialView.dueInOf(p, now);
      return d != null && d <= 0;
    }).length;
  }
  int? sleep, sleepAvg;
  var sleepTrend = const <double>[];
  try {
    // A fresh read books new gauges when Health Connect is connected; the gauges alone work offline and on the
    // second phone.
    await HealthMetrics.instance.read();
    final g = await sleepFromGauges(Analytics.instance, now: now);
    sleep = g.lastNight;
    sleepAvg = g.avg7;
    sleepTrend = g.trend;
  } catch (_) {}
  return TodayFigures(
      streak: streak,
      notesPending: pending,
      decisions: decisions,
      wabbaDue: wabba,
      sleepMin: sleep,
      sleepAvgMin: sleepAvg,
      sleepTrend: sleepTrend);
}

/// BI26100131: the Systems landing as a dashboard. Engines marked down show
/// red and open Ops; the slate split opens the Slate view's Register tab. Figures with no source
/// yet (backup age, storage, closed today) say so instead of guessing.
class SystemsDashboard extends StatelessWidget {
  const SystemsDashboard({
    super.key,
    required this.dash,
    required this.outboxPending,
    required this.installedVersion,
    required this.updateState,
    required this.updateBusy,
    this.onOpenSub,
    this.onOpenSlate,
    this.latestVersion,
    this.updateAvailable = false,
    this.today = const TodayFigures(),
  });
  final SystemsDash dash;
  final TodayFigures today;
  final int outboxPending;
  final String installedVersion;

  /// The updater's own sentence, including its precise reason when no build is offered.
  final String? updateState;
  final bool updateBusy;
  final void Function(int sub)? onOpenSub;

  /// Opens the Slate view's Register tab; the default pushes it as a secondary screen.
  final VoidCallback? onOpenSlate;
  /// The newest build the agent offers, once the quiet check has run.
  final String? latestVersion;
  final bool updateAvailable;

  static const _typeColors = {
    'plan': C.violet,
    'build': C.green,
    'work': C.cyan,
    'light': C.amber,
    'content': C.callQuote,
    'hands': C.red,
  };

  @override
  Widget build(BuildContext context) {
    final syncTone = ageTone(dash.syncAge);
    void push(String title, Widget child) => Navigator.push(
        context, MaterialPageRoute<void>(builder: (_) => SecondaryScreen(title: title, child: child)));
    String? n(int? v) => v?.toString();
    return DashboardGrid(page: 'systems', items: [
      // BI26121004: Today first, each figure opens the place where he acts on it.
      DashItem(StatTile(
        key: const ValueKey('today-streak'),
        label: 'Study streak',
        value: n(today.streak),
        unit: 'd',
        caption: 'days in a row with reading',
        onTap: () => push('Study activity', StudyActivityView(data: AppScope.of(context).store.learning.value)),
      )),
      DashItem(StatTile(
        key: const ValueKey('today-notes'),
        label: 'Notes to distil',
        value: n(today.notesPending),
        caption: 'study notes not yet acted on',
        onTap: () => push('Study notes', const StudyNotesView()),
      )),
      DashItem(StatTile(
        key: const ValueKey('today-decisions'),
        label: 'Waiting on you',
        value: n(today.decisions),
        caption: 'slate decisions and hands steps',
        onTap: () => push('Decisions & Risks', const DecisionsView()),
      )),
      // BI26121006: sleep from the watch, through Health Connect.
      DashItem(StatTile(
        key: const ValueKey('today-sleep'),
        label: 'Sleep',
        value: sleepLabel(today.sleepMin),
        trend: today.sleepTrend,
        caption: today.sleepAvgMin == null
            ? 'connect the watch through Health Connect'
            : 'last night · 7-night avg ${sleepLabel(today.sleepAvgMin)}',
        onTap: () => push('Health', const HealthView()),
      )),
      DashItem(StatTile(
        key: const ValueKey('today-wabba'),
        label: 'wabba follow-ups',
        value: n(today.wabbaDue),
        caption: 'people due a touch now',
        onTap: () => push('Buffer', const SocialView()),
      )),
      DashItem(
        DashTile(
          label: 'Fleet health',
          onTap: onOpenSub == null ? null : () => onOpenSub!(navPlaceOf('opsec')!.$2),
          child: dash.engines.isEmpty
              ? const DashEmpty(text: 'No engine status yet')
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${dash.healthy} of ${dash.engines.length} healthy',
                      style: T.title.copyWith(color: dash.healthy == dash.engines.length ? C.green : C.red, fontFeatures: kTabular)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 10, runSpacing: 4, children: [
                    for (final e in dash.engines)
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        StatusDot(e.up ? C.green : C.red, size: 8),
                        const SizedBox(width: 4),
                        Text(e.name, style: T.tiny.copyWith(color: e.up ? C.text3 : C.red)),
                      ]),
                  ]),
                ]),
        ),
        span: 2,
      ),
      DashItem(DashTile(
        label: 'Last sync',
        child: dash.syncAge == null
            ? const DashEmpty()
            : Text('${ageText(dash.syncAge!)} ago', style: T.title.copyWith(color: syncTone, fontFeatures: kTabular)),
      )),
      DashItem(StatTile(label: 'Outbox pending', value: '$outboxPending', delta: null)),
      const DashItem(StatTile(label: 'Vault backup', value: null)),
      const DashItem(StatTile(label: 'Storage', value: null)),
      DashItem(
        DashTile(
          label: 'Slate rows, live',
          onTap: onOpenSlate ?? () {
            SlateView.remembered = SlateTab.grid;
            Navigator.push(
              context,
              MaterialPageRoute<void>(
                  builder: (_) => const SecondaryScreen(title: 'QSlate', child: SlateView())),
            );
          },
          child: BarStrip(segments: [
            for (final t in SystemsDash.types) BarSegment(t, (dash.byType[t] ?? 0).toDouble(), _typeColors[t]!),
          ]),
        ),
        span: 2,
      ),
      // BI26112929: every notification switch, one tap from Systems as well as from the Alerts gear.
      DashItem(
        DashTile(
          key: const ValueKey('systems-notifications'),
          label: 'Notifications',
          onTap: () => openNotificationSettings(context),
          child: ListenableBuilder(
            listenable: NotifyPrefs.instance,
            builder: (context, _) => Text('${NotifyPrefs.instance.onCount} of ${NotifyKind.values.length} on',
                style: T.title.copyWith(fontFeatures: kTabular)),
          ),
        ),
        span: 2,
      ),
      DashItem(
        DashTile(
          label: 'App',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(installedVersion.isEmpty ? 'version unknown' : 'v$installedVersion', style: T.title.copyWith(fontFeatures: kTabular)),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                updateBusy && latestVersion == null
                    ? 'Checking for a newer build...'
                    : latestVersion == null
                        ? (updateState ?? '')
                        : updateAvailable
                            ? 'v$latestVersion available: install it from Settings › Check for update'
                            : 'Up to date',
                style: updateAvailable ? T.tiny.copyWith(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w600) : T.tiny,
              ),
            ),
          ]),
        ),
        span: 2,
      ),
    ]);
  }
}

/// Reads the ops status and backlog snapshots (hydrating them on first show)
/// and builds the dashboard from them, so SettingsView only adds one widget.
class SystemsDashboardHost extends StatefulWidget {
  const SystemsDashboardHost({super.key, this.onOpenSub});
  final void Function(int sub)? onOpenSub;

  @override
  State<SystemsDashboardHost> createState() => _SystemsDashboardHostState();
}

class _SystemsDashboardHostState extends State<SystemsDashboardHost> {
  TodayFigures _today = const TodayFigures();
  bool _computing = false;

  Future<void> _refreshToday() async {
    if (_computing || !mounted) return;
    _computing = true;
    try {
      final t = await computeTodayFigures(AppScope.of(context));
      if (mounted) setState(() => _today = t);
    } finally {
      _computing = false;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final st = AppScope.of(context).store;
      for (final s in [st.slateDecisions, st.circle]) {
        s.hydrate().then((_) {
          if (mounted) s.refresh().whenComplete(_refreshToday);
        });
      }
      _refreshToday();
      // The App tile is state-aware on its own: a quiet look for a newer build,
      // shown as text. Installing stays in Settings (runUpdateFlow).
      AppScope.of(context).updater.refreshAvailability();
      final store = AppScope.of(context).store;
      for (final s in [store.opsStatus, store.backlog]) {
        s.hydrate().then((_) {
          if (mounted) s.refresh();
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final store = services.store;
    return ListenableBuilder(
      listenable: Listenable.merge([store.opsStatus, store.backlog, services.outbox, services.updater]),
      builder: (context, _) {
        final dash = SystemsDash.from(
          opsStatus: fmt.m(store.opsStatus.value),
          backlog: fmt.m(store.backlog.value),
          fetchTimes: [for (final s in store.snapshots) s.fetchedAt],
          now: DateTime.now(),
        );
        final u = services.updater;
        return SystemsDashboard(
          dash: dash,
          outboxPending: services.outbox.pending,
          installedVersion: u.installedVersion,
          updateState: u.state,
          updateBusy: u.busy,
          onOpenSub: widget.onOpenSub,
          latestVersion: u.latestVersion,
          updateAvailable: u.updateAvailable,
          today: _today,
        );
      },
    );
  }
}

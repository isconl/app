/// BI26121226 (Sconl, 12 Dec 2026): "In my wabba engagement view ... I need a snapshot of the numbers of the people I
/// have reached out to, ones who've responded, the responses categorized, conversations tracked, those who accept a
/// call, those who actually click my campaign link to become candidates and eventually those who move to onboarding".
///
/// One funnel per engagement. The outreach log (PI26121210) will serve it from hub as
/// `GET /api/engagement/funnel?engagement=<key>`:
///   {"engagement":"wabba","stages":{"reached":120,"responded":31,...},"responses":{"interested":12,...},
///    "days":[{"date":"2026-12-12","reached":20,"responded":4},...]}
/// Until that route answers, the funnel is counted from circle: the people tagged with the engagement, each stage a
/// tag on the person (`responded`, `conversation`, `call`, `clicked`, `candidate`, `onboarding`) and a response
/// category as `resp:<category>`. Either way it is cached on the phone, so the view works offline.
library;

import '../util/fmt.dart' as fmt;

/// The stages in order, each with the words the view shows.
const funnelStages = <(String, String)>[
  ('reached', 'Reached out'),
  ('responded', 'Responded'),
  ('conversation', 'In conversation'),
  ('call', 'Accepted a call'),
  ('clicked', 'Clicked the link'),
  ('candidate', 'Candidates'),
  ('onboarding', 'Onboarding'),
];

class FunnelDay {
  const FunnelDay(this.date, this.reached, this.responded);
  final DateTime date;
  final int reached, responded;
}

class EngagementFunnel {
  const EngagementFunnel({required this.engagement, required this.stages, this.responses = const {}, this.days = const [], this.fromServer = false});
  final String engagement;
  final Map<String, int> stages;
  final Map<String, int> responses;
  final List<FunnelDay> days;

  /// False when counted from circle tags because the outreach log is not served yet.
  final bool fromServer;

  int of(String stage) => stages[stage] ?? 0;

  /// Share of the step before, as a whole percent; null for the first stage or when the step before is empty.
  int? conversion(int i) {
    if (i <= 0) return null;
    final before = of(funnelStages[i - 1].$1);
    if (before == 0) return null;
    return (of(funnelStages[i].$1) * 100 / before).round();
  }

  /// Responded over reached, as a whole percent.
  int? get responseRate => of('reached') == 0 ? null : (of('responded') * 100 / of('reached')).round();

  bool get empty => stages.values.every((v) => v == 0);
}

EngagementFunnel parseFunnel(String engagement, Object? raw) {
  final m = fmt.m(raw);
  final st = fmt.m(m['stages']);
  final rs = fmt.m(m['responses']);
  return EngagementFunnel(
    engagement: engagement,
    fromServer: true,
    stages: {for (final (k, _) in funnelStages) k: fmt.i(st[k])},
    responses: {for (final e in rs.entries) e.key: fmt.i(e.value)},
    days: [
      for (final d in fmt.lm(m['days']))
        if (DateTime.tryParse(fmt.s(d['date'])) != null) FunnelDay(DateTime.parse(fmt.s(d['date'])), fmt.i(d['reached']), fmt.i(d['responded'])),
    ],
  );
}

Set<String> _tags(Map<String, dynamic> p) =>
    {for (final t in '${p['TAGS'] ?? ''},${p['GROUP'] ?? ''}'.toLowerCase().split(',')) if (t.trim().isNotEmpty) t.trim()};

/// The funnel counted from circle: everyone tagged [engagement] was reached; each later stage counts the people
/// carrying it or any stage after it (someone onboarding has also responded).
EngagementFunnel funnelFromCircle(String engagement, List<Map<String, dynamic>> people) {
  final key = engagement.toLowerCase();
  final stages = {for (final (k, _) in funnelStages) k: 0};
  final responses = <String, int>{};
  for (final p in people) {
    final tags = _tags(p);
    if (!tags.contains(key)) continue;
    var furthest = 0;
    for (var i = 1; i < funnelStages.length; i++) {
      if (tags.contains(funnelStages[i].$1)) furthest = i;
    }
    for (var i = 0; i <= furthest; i++) {
      stages[funnelStages[i].$1] = stages[funnelStages[i].$1]! + 1;
    }
    for (final t in tags) {
      if (t.startsWith('resp:') && t.length > 5) responses[t.substring(5)] = (responses[t.substring(5)] ?? 0) + 1;
    }
  }
  final sorted = responses.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  return EngagementFunnel(engagement: engagement, stages: stages, responses: {for (final e in sorted) e.key: e.value});
}

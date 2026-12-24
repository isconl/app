/// BI26122355 (Sconl, 23 Dec 2026: "I need a better more fleshed out interface, controls, system, analytics for all
/// engagements, architect and build all views up in detail"). The numbers behind an engagement's workspace and the
/// Docket overview, worked out from what the phone already holds: circle's people, slate's rows, the career registry,
/// tide's overview and the timer. Pure, so they are tested, and right offline from the last sync.
library;

import '../util/fmt.dart' as fmt;

/// Where a tap on something that needs him goes.
enum EngagementTab { overview, outreach, work, people, files, record }

/// How long since he was in touch with the people on an engagement.
class ContactCover {
  const ContactCover({this.week = 0, this.month = 0, this.older = 0, this.never = 0});
  final int week, month, older, never;
  int get total => week + month + older + never;

  /// The share reached in the last thirty days, as a whole percent; null with nobody on it.
  int? get warm => total == 0 ? null : ((week + month) * 100 / total).round();

  static ContactCover from(Iterable<DateTime?> last, DateTime now) {
    var w = 0, m = 0, o = 0, n = 0;
    for (final d in last) {
      if (d == null) {
        n++;
        continue;
      }
      final days = now.difference(d).inDays;
      if (days <= 7) {
        w++;
      } else if (days <= 30) {
        m++;
      } else {
        o++;
      }
    }
    return ContactCover(week: w, month: m, older: o, never: n);
  }
}

/// Fees and payments across the months on record, one currency at a time (the registry keeps one per engagement).
class EngagementMoney {
  const EngagementMoney({this.billed = 0, this.paid = 0, this.owed = 0, this.currency = 'KES', this.unpaid = const []});
  final double billed, paid, owed;
  final String currency;

  /// The months with a balance, in the order the registry lists them.
  final List<String> unpaid;
  bool get known => billed > 0 || paid > 0;
  double get share => billed <= 0 ? 0 : (paid / billed).clamp(0, 1).toDouble();

  static EngagementMoney from(List<Map<String, dynamic>> rows) {
    var billed = 0.0, paid = 0.0, owed = 0.0;
    var cur = 'KES';
    final unpaid = <String>[];
    for (final r in rows) {
      final f = fmt.d(r['fee']), p = fmt.d(r['paid']);
      billed += f;
      paid += p;
      if (f > p) {
        owed += f - p;
        unpaid.add(fmt.s(r['month']));
      }
      if (fmt.s(r['currency']).isNotEmpty) cur = fmt.s(r['currency']);
    }
    return EngagementMoney(billed: billed, paid: paid, owed: owed, currency: cur, unpaid: unpaid);
  }
}

/// Slate's open rows by where they stand, in the words `rowState` gives them.
class WorkCount {
  const WorkCount({this.mine = 0, this.moving = 0, this.ready = 0, this.blocked = 0});
  final int mine, moving, ready, blocked;
  int get total => mine + moving + ready + blocked;

  static WorkCount from(Iterable<String> states) {
    var a = 0, b = 0, c = 0, d = 0;
    for (final s in states) {
      switch (s) {
        case 'waits on you':
          a++;
        case 'in progress':
          b++;
        case 'blocked':
          d++;
        default:
          c++;
      }
    }
    return WorkCount(mine: a, moving: b, ready: c, blocked: d);
  }
}

/// tide's outreach for the engagement its workspace belongs to.
class OutreachStats {
  const OutreachStats({
    this.sent = 0, this.sentBefore = 0, this.replies = 0, this.talks = 0, this.deals = 0, this.overdue = 0, this.followups = 0,
    this.weekSent = 0, this.weekCap = 0, this.steps = const [], this.keys = const [], this.sentDaily = const [], this.repliesDaily = const [], this.needsMe = const [],
  });
  final int sent, sentBefore, replies, talks, deals, overdue, followups, weekSent, weekCap;

  /// (step, people who reached it), from everyone sourced to joined.
  final List<(String, int)> steps;
  final List<String> keys;
  final List<double> sentDaily, repliesDaily;
  final List<Map<String, dynamic>> needsMe;

  int? get replyRate => sent == 0 ? null : (replies * 100 / sent).round();

  /// The share that moved on from the step before; null at the start or when that step is empty.
  int? conversion(int i) => i <= 0 || steps[i - 1].$2 == 0 ? null : (steps[i].$2 * 100 / steps[i - 1].$2).round();

  /// The step that loses the most people, by share, among steps enough people reached to mean something.
  int? get narrowest {
    int? at;
    for (var i = 2; i < steps.length; i++) {
      final c = conversion(i);
      if (c == null || steps[i - 1].$2 < 5) continue;
      if (at == null || c < conversion(at)!) at = i;
    }
    return at;
  }

  /// Null when tide has not answered on this phone.
  static OutreachStats? from(Object? overview) {
    final d = fmt.m(overview);
    if (d['kpi'] is! Map) return null;
    final k = fmt.m(d['kpi']), total = fmt.m(d['total']), daily = fmt.m(d['daily']);
    return OutreachStats(
      sent: fmt.i(k['sent']), sentBefore: fmt.i(k['sent_before']), replies: fmt.i(k['replies']), talks: fmt.i(k['talks']),
      deals: fmt.i(k['open_deals']), overdue: fmt.i(k['overdue']), followups: fmt.i(k['followups']),
      weekSent: fmt.i(k['mine_week']), weekCap: fmt.i(k['cap']),
      steps: [for (final s in fmt.l(d['steps'])) ('$s', fmt.i(total['$s']))],
      keys: [for (final x in fmt.l(d['keys'])) '$x'],
      sentDaily: [for (final v in fmt.l(daily['sent'])) fmt.d(v)],
      repliesDaily: [for (final v in fmt.l(daily['replies'])) fmt.d(v)],
      needsMe: fmt.lm(d['needs_me']),
    );
  }
}

/// One thing on an engagement that needs him.
class Attention {
  const Attention(this.text, this.why, this.tab, {this.urgent = false});
  final String text, why;
  final EngagementTab tab;
  final bool urgent;
}

/// What needs him on an engagement, most urgent first: money late, decisions waiting, people going cold.
List<Attention> attentionFor({required EngagementMoney money, required WorkCount work, required int overduePeople, required ContactCover cover, OutreachStats? outreach}) {
  String n(int c, String one, String many) => '$c ${c == 1 ? one : many}';
  final replies = outreach?.needsMe.where((x) => fmt.s(x['kind']) == 'reply').length ?? 0;
  return [
    if (replies > 0) Attention('Answer ${n(replies, 'person', 'people')} who wrote', 'They wrote last.', EngagementTab.outreach, urgent: true),
    if (money.owed > 0) Attention('Ask for what is owed', money.unpaid.isEmpty ? 'A balance is open.' : 'Open: ${money.unpaid.join(', ')}.', EngagementTab.record, urgent: true),
    if (work.mine > 0) Attention('${n(work.mine, 'row waits', 'rows wait')} on you', 'Work stops there until you answer.', EngagementTab.work, urgent: true),
    if ((outreach?.overdue ?? 0) > 0) Attention('${n(outreach!.overdue, 'next step is', 'next steps are')} late', 'Promised to people in the pipeline.', EngagementTab.outreach),
    if (overduePeople > 0) Attention('Get back to ${n(overduePeople, 'person', 'people')}', 'Past the rhythm you keep with them.', EngagementTab.people),
    if (cover.total >= 3 && (cover.warm ?? 100) < 40) Attention('Most of this circle has gone quiet', '${cover.warm}% heard from you in 30 days.', EngagementTab.people),
  ];
}

/// The engagement in a few lines, ready to paste into a message: numbers only, no names and no amounts.
String engagementBrief(String name, {required WorkCount work, required ContactCover cover, OutreachStats? outreach, String hours = '', required DateTime now}) {
  final o = outreach;
  return [
    '$name, ${fmt.fullDate(now)}',
    'Work: ${work.total} open, ${work.moving} in progress, ${work.mine} waiting on me, ${work.blocked} blocked.',
    if (o != null) 'Outreach, 30 days: ${o.sent} sent, ${o.replies} replies${o.replyRate == null ? '' : ' (${o.replyRate}%)'}, ${o.talks} calls and meetings, ${o.deals} open deals.',
    if (cover.total > 0) 'People: ${cover.total}, ${cover.week + cover.month} in touch in the last 30 days.',
    if (hours.isNotEmpty) 'Hours logged, 7 days: $hours.',
  ].join('\n');
}

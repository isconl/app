/// BI26122353 (Sconl, 23 Dec 2026: "I want today's revenue actions updated, and always kept adaptive even offline", and
/// "the home checkpoint has been out of date for a long time... ensure it never slips"). The rules behind the two Home
/// cards, with no I/O and no widgets, so they are tested by the clock.
///
/// Who decides what: the engines stay the source. tide says who needs him (`needs_me`), pulse which income is late,
/// slate which growth rows are open, and hub composes the checkpoint. This file only does what a phone must do when the
/// clock has moved and the engines have not answered: put the cached facts in order for the present minute, and say
/// when the server's checkpoint was written for a part of the day that is over.
library;

import 'package:slate_ui/slate_ui.dart' show RowSummary;

import '../util/current_block.dart';
import '../util/fmt.dart' as fmt;
import 'revenue_actions.dart' show pickRevenueRows, revenueRowLimit;

enum RevenueKind { person, followups, income, row }

/// One thing to do today that brings money closer.
class RevenueAction {
  const RevenueAction({required this.key, required this.kind, required this.title, required this.line, required this.rank, this.personId = '', this.row, this.late = false});

  /// Stable across refreshes (`tide:<person>`, `income:<stream>`, a slate row id).
  final String key;
  final RevenueKind kind;
  final String title;

  /// Why it is here, in a few words.
  final String line;
  final int rank;
  final String personId;
  final RowSummary? row;
  final bool late;
}

int? _daysTo(String date, DateTime now) {
  final d = DateTime.tryParse(date);
  if (d == null) return null;
  final n = nairobiClock(now);
  return DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(n.year, n.month, n.day)).inDays;
}

String _when(int? days) => switch (days) {
      null => '',
      0 => 'today',
      -1 => 'since yesterday',
      < 0 => '${-days} days late',
      1 => 'tomorrow',
      _ => 'in $days days',
    };

/// Today's revenue actions, most urgent first: a reply that is waiting, a message ready to send, income that is late, a
/// step on a deal, follow-ups, then the open growth and practice rows. Dates are read against [now], so a step that was
/// due tomorrow at the last sync reads as late on the day it becomes late, with no connection.
List<RevenueAction> revenueActions({Object? tide, Object? finance, List<RowSummary> rows = const [], required DateTime now, int limit = revenueRowLimit}) {
  final out = <RevenueAction>[];
  final followups = <Map<String, dynamic>>[];
  for (final m in fmt.lm(fmt.m(tide)['needs_me'])) {
    final kind = fmt.s(m['kind']);
    if (kind == 'followup') {
      followups.add(m);
      continue;
    }
    final name = [fmt.s(m['first']), fmt.s(m['last'])].where((x) => x.isNotEmpty).join(' ');
    final days = _daysTo(fmt.s(m['date']), now);
    final dated = const {'late', 'due', 'owed'}.contains(kind);
    final late = dated && (days ?? 0) < 0;
    final id = fmt.s(m['contact']);
    out.add(RevenueAction(
      key: 'tide:${id.isEmpty ? fmt.s(m['what']) : id}:$kind',
      kind: RevenueKind.person,
      personId: id,
      title: name.isEmpty ? fmt.s(m['what']) : '$name: ${_lowerFirst(fmt.s(m['what']))}',
      line: [fmt.s(m['company']), if (dated) _when(days) else if (kind == 'reply' && days != null) (days == 0 ? 'wrote today' : 'waiting ${-days} d')].where((x) => x.isNotEmpty).join(' · '),
      rank: switch (kind) { 'reply' => 0, 'send' => 1, 'approve' => 3, 'owed' || 'late' || 'due' => late ? 4 : 5, _ => 6 },
      late: late,
    ));
  }
  if (followups.isNotEmpty) {
    final n = followups.length;
    final first = [fmt.s(followups.first['first']), fmt.s(followups.first['last'])].where((x) => x.isNotEmpty).join(' ');
    out.add(RevenueAction(
      key: 'tide:followups',
      kind: n == 1 ? RevenueKind.person : RevenueKind.followups,
      personId: n == 1 ? fmt.s(followups.first['contact']) : '',
      title: n == 1 && first.isNotEmpty ? 'Follow up with $first' : 'Follow up $n people',
      line: 'no reply yet',
      rank: 6,
    ));
  }
  final today = nairobiClock(now).day;
  for (final s in fmt.lm(fmt.m(fmt.m(finance)['incomes'])['streams'])) {
    // The server's flag, or the due day passing since the last sync. A stream already received is never asked for.
    final active = const {'', 'active'}.contains(fmt.s(s['STATUS']).toLowerCase());
    final monthly = fmt.s(s['RECURS']).toLowerCase() == 'monthly';
    final due = s['dueDay'] == null ? null : fmt.i(s['dueDay']);
    final passed = active && monthly && s['begun'] == true && due != null && today > due;
    if (fmt.d(s['received']) > 0 || !(s['overdue'] == true || passed) || fmt.s(s['NAME']).isEmpty) continue;
    out.add(RevenueAction(
      key: 'income:${fmt.s(s['ID']).isEmpty ? fmt.s(s['NAME']) : fmt.s(s['ID'])}',
      kind: RevenueKind.income,
      title: 'Ask for ${fmt.s(s['NAME'])}',
      line: due == null ? 'expected this month, not in yet' : 'expected by day $due, not in yet',
      rank: 2,
      late: true,
    ));
  }
  for (final (i, r) in pickRevenueRows(rows, limit: limit).indexed) {
    out.add(RevenueAction(
      key: r.id,
      kind: RevenueKind.row,
      row: r,
      title: r.title,
      line: [r.project, if ((r.subset ?? '').isNotEmpty) r.subset!].join(' · '),
      rank: 10 + i,
    ));
  }
  final order = {for (final (i, a) in out.indexed) a: i};
  out.sort((a, b) => a.rank != b.rank ? a.rank.compareTo(b.rank) : order[a]!.compareTo(order[b]!));
  return out.take(limit).toList();
}

String _lowerFirst(String s) => s.isEmpty ? s : s[0].toLowerCase() + s.substring(1);

// ---- the checkpoint ----------------------------------------------------------------------------------------------

/// hub's `config/checkpoint.json`, the part a phone needs to name the hour by itself.
const _blockWords = {
  'home': 'HOME', 'flex': 'FLEX', 'visionary': 'LEADERSHIP', 'creator': 'FOCUS', 'innovator': 'FOCUS', 'creative': 'FOCUS',
  'leadership': 'LEADERSHIP', 'learning': 'STUDY', 'connection': 'PEOPLE', 'meeting': 'MEETING',
};

class CheckpointView {
  const CheckpointView({required this.label, required this.heading, this.subhead = '', this.status = '', this.route = '', this.fromPhone = false});
  final String label, heading, subhead, status, route;

  /// Composed here because the server's copy was written for a part of the day that is over.
  final bool fromPhone;
}

Map<String, dynamic>? _blockAt(Map<String, dynamic> day, DateTime at) {
  final id = currentBlockId(day, at);
  if (id == null) return null;
  for (final b in fmt.lm(day['blocks'])) {
    if (fmt.s(b['id']) == id) return b;
  }
  return null;
}

/// Is the server's checkpoint still about now? Yes on the same Nairobi day while the block it was written in is still
/// running; with no usable plan, for two hours.
bool checkpointIsCurrent(Map<String, dynamic> day, DateTime? fetchedAt, DateTime now) {
  if (fetchedAt == null || nairobiDate(fetchedAt) != nairobiDate(now)) return false;
  final then = _blockAt(day, fetchedAt), cur = _blockAt(day, now);
  if (then != null || cur != null) return then != null && cur != null && fmt.s(then['id']) == fmt.s(cur['id']);
  return now.difference(fetchedAt) < const Duration(hours: 2);
}

String checkpointLabel(Map<String, dynamic>? block, DateTime now) {
  final n = nairobiClock(now);
  if (block != null) {
    for (final k in ['kind', 'axis', 'name']) {
      final w = _blockWords[fmt.s(block[k]).toLowerCase()];
      if (w != null) return '$w CHECKPOINT';
    }
  }
  if (n.weekday >= 6) return 'WEEKEND CHECKPOINT';
  return '${n.hour >= 5 && n.hour < 12 ? 'MORNING' : n.hour >= 12 && n.hour < 17 ? 'AFTERNOON' : n.hour >= 17 && n.hour < 22 ? 'EVENING' : 'NIGHT'} CHECKPOINT';
}

String _cut(String s, int words) {
  final w = s.trim().replaceAll(RegExp(r'[.\s]+$'), '').split(RegExp(r'\s+'));
  return w.length <= words ? w.join(' ') : w.take(words).join(' ');
}

/// What the checkpoint says now. The server's words while they are current and name something; otherwise the first item
/// of the block that is running, then the top revenue action, then the close of the day. Null when there is nothing at
/// all to go on (a phone that has never synced).
CheckpointView? resolveCheckpoint({Object? server, DateTime? fetchedAt, Object? day, List<RevenueAction> actions = const [], required DateTime now}) {
  final s = fmt.m(server);
  final d = fmt.m(day);
  final hasServer = fmt.s(s['heading']).isNotEmpty;
  final fromServer = CheckpointView(
    label: fmt.s(s['label']).toUpperCase(),
    heading: fmt.s(s['heading']),
    subhead: fmt.s(s['subhead']),
    status: fmt.s(s['status']),
    route: fmt.s(s['route']),
  );
  final current = checkpointIsCurrent(d, fetchedAt, now);
  // "A clear day ahead" is the server's word for an empty task list; it is wrong while a client is waiting.
  final emptyDay = s.containsKey('taskId') && s['taskId'] == null && fmt.s(s['route']) != 'debrief';
  if (hasServer && current && !(emptyDay && actions.isNotEmpty)) return fromServer;
  if (!hasServer && d.isEmpty && actions.isEmpty) return null;

  final block = dayIsStale(d, now) ? null : _blockAt(d, now);
  final label = checkpointLabel(block, now);
  final items = block == null ? const <Map<String, dynamic>>[] : [...fmt.lm(block['items']), ...fmt.lm(block['tasks'])];
  String of(Map<String, dynamic> m, String k) => fmt.s(m[k]).isNotEmpty ? fmt.s(m[k]) : fmt.s(m[k.toUpperCase()]);
  for (final it in items) {
    final title = of(it, 'title');
    if (title.isEmpty || of(it, 'status').toLowerCase() == 'done') continue;
    final slate = of(it, 'kind') == 'slate';
    return CheckpointView(
      label: label,
      heading: _cut(title, 6),
      subhead: fmt.s(it['why']).isNotEmpty ? fmt.s(it['why']) : 'First in the ${fmt.s(block!['name']).isEmpty ? 'current' : fmt.s(block['name'])} block',
      status: [of(it, 'project').toLowerCase(), if (slate) of(it, 'id')].where((x) => x.isNotEmpty && x != '-').join(' · '),
      route: slate ? 'slate' : 'tasks',
      fromPhone: true,
    );
  }
  if (actions.isNotEmpty) {
    final a = actions.first;
    return CheckpointView(
      label: label,
      heading: _cut(a.title.contains(': ') && a.kind == RevenueKind.person ? 'Answer ${a.title.split(': ').first}' : a.title, 6),
      subhead: a.kind == RevenueKind.person && a.title.contains(': ') ? a.title.substring(a.title.indexOf(': ') + 2) : 'The most useful thing for the business right now',
      status: a.line,
      route: switch (a.kind) { RevenueKind.row => 'slate', RevenueKind.income => 'finance', _ => 'tide' },
      fromPhone: true,
    );
  }
  final hour = nairobiClock(now).hour;
  if (hour >= 18) {
    return CheckpointView(label: label, heading: 'Close the day', subhead: 'Write down what moved today and what waits for tomorrow', status: 'evening debrief', route: 'debrief', fromPhone: true);
  }
  return CheckpointView(label: label, heading: 'Pick one thing', subhead: 'Nothing is placed in this block. Choose what you would be glad to finish.', route: 'tasks', fromPhone: true);
}

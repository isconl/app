/// BD26122351 (Sconl, 23 Dec 2026, note nhpco3u6ibh): "Populate and build out the deck UI as we have tide, everything
/// aesthetic and connected to my one tenant".
///
/// Deck on the phone now reads like tide: the rail is Overview, Boards, Drafts, Sent and Activity, in deck's own colours
/// (sail's brand registry). The Overview opens on what to do next, then what waits on him (drafts nobody has approved,
/// oldest first, and boards with cards staged for a review), then the figures, then the latest sent documents. Activity is
/// every draft touched and every document sent, day by day. Every figure is deck's own, read through hub's relay with
/// its service token for his one tenant (`/api/deck/studio`, `/api/deck/published`); the app only counts and sorts.
library;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../brand.dart';
import '../widgets/common.dart';

/// One thing that happened on deck: a draft touched or a document sent.
class DeckEvent {
  const DeckEvent(this.at, this.title, this.sent, {this.detail = '', this.id = ''});
  final DateTime at;
  final String title;
  final bool sent;
  final String detail;
  final String id;
}

/// Drafts touched and documents sent, newest first. [drafts] are `(id, title, updatedAt)`; [sentDocs] are hub's
/// published documents (`{id,title,space,version,updated}`).
List<DeckEvent> deckEvents(List<(String, String, DateTime?)> drafts, List<Map<String, dynamic>> sentDocs) {
  final out = <DeckEvent>[
    for (final d in drafts)
      if (d.$3 != null) DeckEvent(d.$3!, d.$2, false, id: d.$1, detail: 'draft updated'),
    for (final x in sentDocs)
      if (fmt.parseDate(x['updated']) != null)
        DeckEvent(fmt.parseDate(x['updated'])!, fmt.s(x['title']), true,
            id: fmt.s(x['id']),
            detail: ['sent', fmt.s(x['space']), fmt.s(x['version'])].where((e) => e.isNotEmpty).join(' · ')),
  ];
  out.sort((a, b) => b.at.compareTo(a.at));
  return out;
}

/// The "do next" lines, restating deck's own counts: the oldest unapproved draft, boards with work staged, and a quiet
/// week. At most three.
List<String> deckDoNext({required int drafts, required int staleDrafts, required int boardsWithWork, required int stagedCards, required int sentThisWeek}) {
  final out = <String>[];
  if (staleDrafts > 0) out.add('$staleDrafts ${staleDrafts == 1 ? 'draft has' : 'drafts have'} waited over 3 days for approval');
  if (boardsWithWork > 0) out.add('$stagedCards ${stagedCards == 1 ? 'card is' : 'cards are'} staged on $boardsWithWork ${boardsWithWork == 1 ? 'board' : 'boards'}, ready to compose');
  if (sentThisWeek == 0 && drafts > 0) out.add('Nothing sent this week: approve one of $drafts drafts');
  return out.take(3).toList();
}

void openDeckWeb([String path = '']) =>
    launchUrl(Uri.parse('https://deck.qprow.com/$path'), mode: LaunchMode.inAppBrowserView);

/// The do-next card at the top of the Overview, in deck's colours.
class DeckDoNext extends StatelessWidget {
  const DeckDoNext(this.steps, {super.key});
  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    const b = Brand.deck;
    return Container(
      key: const Key('deck-do-next'),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(colors: [b.tint(0.22), b.tint(0.06)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        border: Border.all(color: b.tint(0.4)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Do next', style: T.tiny.copyWith(color: b.hi, fontWeight: FontWeight.w700, letterSpacing: 0.6)),
        const SizedBox(height: 6),
        for (final s in steps)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(top: 6), child: Container(width: 6, height: 6, decoration: BoxDecoration(color: b.accent, shape: BoxShape.circle))),
              const SizedBox(width: 10),
              Expanded(child: Text(s, style: T.body2.copyWith(color: C.text))),
            ]),
          ),
      ]),
    );
  }
}

/// One row of a deck list: an initial tile in deck's gradient, the title, a line under it, and a trailing figure.
class DeckRow extends StatelessWidget {
  const DeckRow({super.key, required this.title, required this.line, this.trailing = '', this.icon = Icons.edit_document, this.warm = false, this.onTap});
  final String title, line, trailing;
  final IconData icon;

  /// Waiting too long: the trailing figure in amber.
  final bool warm;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    const b = Brand.deck;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), gradient: LinearGradient(colors: [b.tint(0.35), b.tint(0.12)])),
            child: Icon(icon, size: 18, color: b.hi),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.body2.copyWith(color: C.text, fontWeight: FontWeight.w600)),
              if (line.isNotEmpty) Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text3)),
            ]),
          ),
          if (trailing.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text(trailing, style: T.monoSmall.copyWith(color: warm ? C.amber : b.hi)),
          ],
        ]),
      ),
    );
  }
}

/// Activity, day by day: a date heading, then each event under it.
class DeckActivityList extends StatelessWidget {
  const DeckActivityList(this.events, {super.key, this.onOpen});
  final List<DeckEvent> events;
  final void Function(DeckEvent e)? onOpen;

  static String dayLabel(DateTime d, DateTime now) {
    final a = DateTime(d.year, d.month, d.day), t = DateTime(now.year, now.month, now.day);
    final n = t.difference(a).inDays;
    if (n == 0) return 'Today';
    if (n == 1) return 'Yesterday';
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day} ${m[d.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    if (events.isEmpty) {
      return const EmptyState('Nothing yet', 'Drafts you touch and documents you send appear here, day by day.', icon: Icons.timeline_rounded);
    }
    final now = DateTime.now();
    final children = <Widget>[];
    String? last;
    for (final e in events) {
      final l = dayLabel(e.at.toLocal(), now);
      if (l != last) {
        children.add(Padding(padding: EdgeInsets.only(top: last == null ? 0 : 14, bottom: 4), child: Text(l, style: T.tiny.copyWith(color: Brand.deck.hi, fontWeight: FontWeight.w700))));
        last = l;
      }
      children.add(DeckRow(
        key: ValueKey('deck-ev-${e.sent ? 's' : 'd'}-${e.id}'),
        title: e.title,
        line: e.detail,
        icon: e.sent ? Icons.send_rounded : Icons.edit_note_rounded,
        trailing: '${e.at.toLocal().hour.toString().padLeft(2, '0')}:${e.at.toLocal().minute.toString().padLeft(2, '0')}',
        onTap: onOpen == null ? null : () => onOpen!(e),
      ));
    }
    return Column(key: const Key('deck-activity'), crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }
}
